module cli

import os
import tkpane.config
import tkpane.persist
import tkpane.screen
import tkpane.session

// This is a small tmux-shaped CLI over the detached session file. It covers
// the session/pane commands that can work without a live daemon; commands
// that need a running server are reported as unsupported instead of faking
// success.

fn usage() {
	println('usage: tkpane [new-session | attach-session | list-sessions |')
	println('              capture-pane [-p] [pane] | split-window [-h|-v] [pane] |')
	println('              kill-pane [pane] | send-keys <text> |')
	println('              config [init|path|show]]')
}

fn strip_ansi(text string) string {
	mut out := ''
	mut i := 0
	for i < text.len {
		if text[i] != 27 {
			out += text[i].ascii_str()
			i++
			continue
		}
		i++
		if i >= text.len {
			break
		}
		if text[i] == `[` {
			i++
			for i < text.len {
				c := text[i]
				i++
				if c >= 0x40 && c <= 0x7e {
					break
				}
			}
		} else if text[i] == `]` {
			i++
			for i < text.len {
				if text[i] == 7 {
					i++
					break
				}
				if text[i] == 27 && i + 1 < text.len && text[i + 1] == `\\` {
					i += 2
					break
				}
				i++
			}
		} else {
			i++
		}
	}
	return out
}

fn pane_index(args []string) int {
	for arg in args {
		if arg.len == 0 || arg[0] < `0` || arg[0] > `9` {
			continue
		}
		n := arg.int()
		if n >= 0 {
			return n
		}
	}
	return -1
}

// handle_cli returns true when the command line was handled without starting
// the interactive UI.
pub fn handle() bool {
	args := os.args[1..]
	if args.len == 0 {
		return false
	}
	cmd := args[0]
	match cmd {
		'help', '-h', '--help' {
			usage()
		}
		'new-session' {
			persist.remove()
			persist.clear_pending_input()
			mut fresh := session.new_session(80, 24)
			persist.save(fresh) or {
				println(err.msg())
				return true
			}
			println('new session')
		}
		'attach-session', 'attach', 'a' {
			// The interactive path loads the saved session automatically.
			return false
		}
		'list-sessions', 'ls' {
			if saved := persist.load() {
				println('tkpane: ${saved.panes.len} panes (detached)')
			} else {
				println('no sessions')
			}
		}
		'capture-pane', 'capture' {
			saved := persist.load() or {
				println('no sessions')
				return true
			}
			mut index := pane_index(args[1..])
			if index < 0 || index >= saved.panes.len {
				index = saved.active
			}
			scr := screen.restore_screen(saved.panes[index].screen)
			text := scr.render()
			if '-p' in args {
				print(strip_ansi(text))
			} else {
				print(text)
			}
		}
		'split-window' {
			saved_session := persist.load() or {
				println('no sessions')
				return true
			}
			mut sess := session.restore(saved_session)
			mut direction := session.split_vertical
			if '-h' in args[1..] {
				direction = session.split_horizontal
			}
			index := pane_index(args[1..])
			if index >= 0 && index < sess.panes.len {
				sess.active = index
			}
			sess.split(direction)
			persist.save(sess) or {
				println(err.msg())
				return true
			}
			println('split: ${sess.panes.len} panes')
		}
		'kill-pane' {
			mut sess := session.restore(persist.load() or {
				println('no sessions')
				return true
			})
			index := pane_index(args[1..])
			if index >= 0 && index < sess.panes.len {
				sess.active = index
			}
			if sess.close() {
				persist.save(sess) or {
					println(err.msg())
					return true
				}
				println('killed pane')
			} else {
				println('last pane')
			}
		}
		'config' {
			sub := if args.len > 1 { args[1] } else { 'show' }
			match sub {
				'init' {
					created := config.init_file() or {
						println(err.msg())
						return true
					}
					println(if created { 'wrote ${config.path()}' } else { 'config already exists' })
				}
				'path' {
					println(config.path())
				}
				else {
					cfg := config.load()
					println('config: ${config.path()}')
					println('shell: ${cfg.behavior.shell}')
					println('poll_ms: ${cfg.behavior.poll_ms}')
					println('scrollback_lines: ${cfg.behavior.scrollback_lines}')
					println('bindings: ${cfg.bindings.len}')
				}
			}
		}
		'send-keys' {
			if args.len < 2 {
				usage()
				return true
			}
			mut text := ''
			for arg in args[1..] {
				if text != '' {
					text += ' '
				}
				text += arg
			}
			persist.queue_input(text + '\r')
			println('queued')
		}
		else {
			println('unknown command: ${cmd}')
			usage()
		}
	}
	return true
}
