module tmux

import os
import time
import tkpane.cli
import tkpane.persist
import tkpane.proto
import tkpane.server
import tkpane.session

// This package is a thin compatibility layer. It rewrites tmux-shaped command
// lines into the tkpane CLI, and offers a small subset of tmux control mode on
// top of the existing JSON-line control server.

struct Invocation {
mut:
	is_tmux bool
	control bool
	cmd     string
	argv    []string
}

enum ControlAction {
	noop
	send
	detach
}

struct ControlCommand {
	action ControlAction
	text   string
}

fn refresh_interval() time.Duration {
	return 500 * time.millisecond
}

fn is_tmux_argv(args []string) bool {
	if args.len == 0 {
		return false
	}
	if args[0].ends_with('tmux') || args[0].ends_with('tmux.exe') {
		return true
	}
	return args.len > 1 && args[1] == 'tmux'
}

fn map_command(cmd string) string {
	match cmd {
		'new', 'new-session' {
			return 'new-session'
		}
		'a', 'attach', 'attach-session' {
			return 'attach-session'
		}
		'ls', 'list-sessions' {
			return 'list-sessions'
		}
		'capture', 'capture-pane' {
			return 'capture-pane'
		}
		'send', 'send-keys' {
			return 'send-keys'
		}
		'split', 'split-window' {
			return 'split-window'
		}
		'killp', 'kill-pane' {
			return 'kill-pane'
		}
		'rename', 'rename-window' {
			return 'rename-window'
		}
		'selectp', 'select-pane' {
			return 'select-pane'
		}
		'display', 'display-message' {
			return 'display-message'
		}
		'lsp', 'list-panes' {
			return 'list-panes'
		}
		else {}
	}
	return cmd
}

// parse_invocation builds the argument vector that the CLI should see. Leading
// tmux-only flags are dropped; command-specific flags and operands are kept.
fn parse_invocation(args []string) Invocation {
	mut inv := Invocation{ argv: args.clone() }
	inv.is_tmux = is_tmux_argv(args)
	if !inv.is_tmux {
		return inv
	}
	mut rest := args[1..].clone()
	if rest.len > 0 && rest[0] == 'tmux' {
		rest = rest[1..].clone()
	}
	mut i := 0
	for i < rest.len {
		flag := rest[i]
		if flag == '-CC' || flag == '--control' {
			inv.control = true
			i++
			continue
		}
		if flag == '-f' || flag == '-L' || flag == '-S' {
			i += 2
			continue
		}
		if flag == '-q' || flag == '-u' || flag == '-v' {
			i++
			continue
		}
		break
	}
	if i < rest.len {
		if rest[i] == 'control' {
			inv.control = true
			inv.argv = [args[0]]
			return inv
		}
		inv.cmd = map_command(rest[i])
		mut argv := [args[0], inv.cmd]
		argv << rest[i + 1..]
		inv.argv = argv
		return inv
	}
	inv.argv = [args[0]]
	return inv
}

fn format_begin(at_ms i64) string {
	return '%begin ${at_ms} 0'
}

fn format_end(at_ms i64) string {
	return '%end ${at_ms} 0'
}

fn format_output(pane int, line string) string {
	return '%output %${pane} ${line}'
}

fn format_layout_change(window int, layout string) string {
	return '%layout-change @${window} ${layout}'
}

fn format_pane_info(pane int, title string) string {
	return '%pane-info %${pane} title=${title}'
}

// The control server exposes pane counts but not geometry, so the layout
// string is synthesised from the pane count.
fn layout_string(panes int, cols int, rows int) string {
	n := if panes > 0 { panes } else { 1 }
	return '${cols}x${rows},0,0,${n}'
}

fn format_pane_line(index int, title string) string {
	return '${index}: ${title}'
}

fn format_message(panes int) string {
	return 'tkpane: ${panes} panes'
}

fn split_titles(text string) []string {
	mut out := []string{}
	if text.trim_space() == '' {
		return out
	}
	for part in text.split(',') {
		out << part.trim_space()
	}
	return out
}

fn pane_index(args []string) int {
	for i, arg in args {
		if arg == '-t' && i + 1 < args.len {
			n := args[i + 1].int()
			if n >= 0 {
				return n
			}
		}
		if arg.len > 0 && arg[0] >= `0` && arg[0] <= `9` {
			n := arg.int()
			if n >= 0 {
				return n
			}
		}
	}
	return -1
}

// parse_control_line recognises the two stdin commands accepted by control
// mode. Any other line is ignored by the caller.
fn parse_control_line(line string) ControlCommand {
	text := line.trim_space()
	if text == 'detach' {
		return ControlCommand{ action: .detach }
	}
	prefix := 'send-keys '
	if text.starts_with(prefix) {
		payload := text[prefix.len..].trim_space()
		if payload != '' {
			return ControlCommand{ action: .send, text: payload }
		}
	}
	return ControlCommand{ action: .noop }
}

fn server_address() string {
	addr := server.read_address() or { return '' }
	return '127.0.0.1:${addr.port}'
}

fn emit_block(address string, at_ms i64) {
	listed := proto.call(address, proto.Request{ cmd: 'list' }) or { return }
	if !listed.ok {
		return
	}
	titles := split_titles(listed.text)
	mut lines := [format_begin(at_ms)]
	for i, title in titles {
		lines << format_pane_info(i + 1, title)
	}
	lines << format_layout_change(0, layout_string(titles.len, 80, 24))
	for i in 0 .. titles.len {
		captured := proto.call(address, proto.Request{ cmd: 'capture', pane: i }) or { continue }
		if !captured.ok {
			continue
		}
		for line in captured.text.split('\n') {
			lines << format_output(i + 1, line)
		}
	}
	lines << format_end(at_ms)
	for line in lines {
		println(line)
	}
}

fn stdin_loop(out chan string) {
	defer {
		out.close()
	}
	for {
		raw := os.get_raw_line()
		if raw.len == 0 {
			return
		}
		out <- raw.trim_space()
	}
}

fn run_control(address string) {
	if address == '' || !server.alive() {
		println('no live server')
		return
	}
	incoming := chan string{cap: 8}
	spawn stdin_loop(incoming)
	mut ticker := time.new_ticker(refresh_interval())
	defer {
		ticker.stop()
	}
	emit_block(address, time.now().unix_milli())
	for {
		mut done := false
		select {
			line := <-incoming {
				if incoming.closed || line == '' {
					done = true
				} else {
					command := parse_control_line(line)
					match command.action {
						.detach {
							done = true
						}
						.send {
							proto.call(address, proto.Request{
								cmd:  'send'
								text: command.text + '\r'
							}) or {}
						}
						.noop {}
					}
				}
			}
			_ := <-ticker.c {
				emit_block(address, time.now().unix_milli())
			}
		}
		if done {
			break
		}
	}
	println('%exit')
}

fn kill_server() {
	if !server.alive() {
		println('no live server')
		return
	}
	resp := proto.call(server_address(), proto.Request{ cmd: 'kill' }) or {
		// The server exits as soon as it acknowledges.
		println('stopped')
		return
	}
	println(resp.text)
}

fn live_panes() {
	resp := proto.call(server_address(), proto.Request{ cmd: 'list' }) or {
		println(err.msg())
		return
	}
	if !resp.ok {
		println(resp.text)
		return
	}
	for i, title in split_titles(resp.text) {
		println(format_pane_line(i, title))
	}
}

fn live_message() {
	resp := proto.call(server_address(), proto.Request{ cmd: 'list' }) or {
		println(err.msg())
		return
	}
	if !resp.ok {
		println(resp.text)
		return
	}
	println(format_message(resp.panes))
}

// rename-window and select-pane need server commands that do not exist yet.
// They work on saved sessions; a live server can only be queried.
fn handle_extended(cmd string, args []string) {
	if server.alive() {
		match cmd {
			'list-panes' {
				live_panes()
			}
			'display-message' {
				live_message()
			}
			else {
				println('${cmd}: live server does not support this command')
			}
		}
		return
	}
	saved := persist.load() or {
		println('no sessions')
		return
	}
	mut sess := session.restore(saved)
	match cmd {
		'rename-window' {
			name := if args.len > 0 { args[args.len - 1] } else { '' }
			if name == '' || name.starts_with('-') {
				println('usage: tmux rename-window <name>')
				return
			}
			sess.panes[sess.active].title = name
			persist.save(&sess) or {
				println(err.msg())
				return
			}
			println('renamed pane')
		}
		'select-pane' {
			idx := pane_index(args)
			if idx < 0 || idx >= sess.panes.len {
				println('no such pane')
				return
			}
			sess.active = idx
			persist.save(&sess) or {
				println(err.msg())
				return
			}
			println('selected pane')
		}
		'list-panes' {
			for i, pane in sess.panes {
				println(format_pane_line(i, pane.title))
			}
		}
		'display-message' {
			println(format_message(sess.panes.len))
		}
		else {}
	}
}

// handle returns true for any tmux-shaped invocation, including ones the CLI
// would otherwise leave to the interactive UI.
pub fn handle() bool {
	mut inv := parse_invocation(os.args)
	if !inv.is_tmux {
		return false
	}
	if inv.control {
		run_control(server_address())
		return true
	}
	if inv.cmd == '' {
		inv.cmd = 'attach-session'
		inv.argv = [inv.argv[0], inv.cmd]
	}
	match inv.cmd {
		'kill-server' {
			kill_server()
		}
		'rename-window', 'select-pane', 'display-message', 'list-panes' {
			handle_extended(inv.cmd, inv.argv[2..])
		}
		else {
			saved_args := os.args.clone()
			os.args = inv.argv
			cli.handle()
			os.args = saved_args
		}
	}
	return true
}
