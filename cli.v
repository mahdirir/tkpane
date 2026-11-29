module main

import os

// This is a small tmux-shaped CLI over the detached session file. It covers
// the session/pane commands that can work without a live daemon; commands
// that need a running server are reported as unsupported instead of faking
// success.

fn usage() {
	println('usage: tkpane [new-session | attach-session | list-sessions |')
	println('              capture-pane [-p] [pane] | split-window [-h|-v] [pane] |')
	println('              kill-pane [pane] | send-keys <text>]')
}

fn queue_path() string {
	return os.join_path(os.home_dir(), '.tkpane', 'input.queue')
}

fn queue_input(text string) {
	path := queue_path()
	dir := os.dir(path)
	if !os.is_dir(dir) {
		os.mkdir_all(dir) or { return }
	}
	existing := os.read_file(path) or { '' }
	os.write_file(path, existing + text) or {}
}

// pending_input returns keys queued by `send-keys` for the next attach.
pub fn pending_input() string {
	return os.read_file(queue_path()) or { '' }
}

pub fn clear_pending_input() {
	path := queue_path()
	if os.exists(path) {
		os.rm(path) or {}
	}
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
pub fn handle_cli() bool {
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
			remove_session()
			clear_pending_input()
			mut fresh := new_session(80, 24)
			save_session(fresh) or {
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
			if saved := load_session() {
				println('tkpane: ${saved.panes.len} panes (detached)')
			} else {
				println('no sessions')
			}
		}
		'capture-pane', 'capture' {
			saved := load_session() or {
				println('no sessions')
				return true
			}
			mut index := pane_index(args[1..])
			if index < 0 || index >= saved.panes.len {
				index = saved.active
			}
			screen := restore_screen(saved.panes[index].screen)
			text := screen.render()
			if '-p' in args {
				print(strip_ansi(text))
			} else {
				print(text)
			}
		}
		'split-window' {
			saved_session := load_session() or {
				println('no sessions')
				return true
			}
			mut session := restore_session(saved_session)
			mut direction := split_vertical
			if '-h' in args[1..] {
				direction = split_horizontal
			}
			index := pane_index(args[1..])
			if index >= 0 && index < session.panes.len {
				session.active = index
			}
			session.split(direction)
			save_session(session) or {
				println(err.msg())
				return true
			}
			println('split: ${session.panes.len} panes')
		}
		'kill-pane' {
			mut session := restore_session(load_session() or {
				println('no sessions')
				return true
			})
			index := pane_index(args[1..])
			if index >= 0 && index < session.panes.len {
				session.active = index
			}
			if session.close() {
				save_session(session) or {
					println(err.msg())
					return true
				}
				println('killed pane')
			} else {
				println('last pane')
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
			queue_input(text + '\r')
			println('queued')
		}
		else {
			println('unknown command: ${cmd}')
			usage()
		}
	}
	return true
}
