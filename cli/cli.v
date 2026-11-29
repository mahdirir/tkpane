module cli

import os
import tkpane.client
import tkpane.config
import tkpane.persist
import tkpane.proto
import tkpane.screen
import tkpane.server
import tkpane.session

// tmux-shaped CLI. Commands talk to a live control server when one is running,
// and fall back to the saved session file otherwise.

fn usage() {
	println('usage: tkpane [new-session | attach-session | list-sessions |')
	println('              capture-pane [-p] [pane] | split-window [-h|-v] [pane] |')
	println('              kill-pane [pane] | send-keys <text> | server |')
	println('              config [init|path|show|check]]')
}

fn address() string {
	addr := server.read_address() or { return '' }
	return '127.0.0.1:${addr.port}'
}

fn live() bool {
	return server.alive()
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

// handle returns true when the command line was handled without starting the
// local interactive UI.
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
			if live() {
				resp := proto.call(address(), proto.Request{ cmd: 'kill' }) or {
					// The server exits immediately after acknowledging.
					println('stopped')
					return true
				}
				println(resp.text)
				return true
			}
			persist.remove()
			persist.clear_pending_input()
			mut fresh := session.new_session(80, 24)
			persist.save(fresh) or {
				println(err.msg())
				return true
			}
			println('new session')
		}
		'server' {
			cfg := config.load()
			saved := persist.load()
			server.serve(cfg, saved) or {
				println(err.msg())
				return true
			}
		}
		'attach-session', 'attach', 'a' {
			if live() {
				client.run(address())
				return true
			}
			// No live server: the interactive path loads the saved session.
			return false
		}
		'list-sessions', 'ls' {
			if live() {
				resp := proto.call(address(), proto.Request{ cmd: 'list' }) or {
					println(err.msg())
					return true
				}
				println('tkpane: ${resp.panes} panes (attached): ${resp.text}')
			} else if saved := persist.load() {
				println('tkpane: ${saved.panes.len} panes (detached)')
			} else {
				println('no sessions')
			}
		}
		'capture-pane', 'capture' {
			index := pane_index(args[1..])
			if live() {
				resp := proto.call(address(), proto.Request{ cmd: 'capture', pane: index }) or {
					println(err.msg())
					return true
				}
				print(if '-p' in args { strip_ansi(resp.text) } else { resp.text })
				return true
			}
			saved := persist.load() or {
				println('no sessions')
				return true
			}
			idx := if index >= 0 && index < saved.panes.len { index } else { saved.active }
			scr := screen.restore_screen(saved.panes[idx].screen)
			text := scr.render()
			print(if '-p' in args { strip_ansi(text) } else { text })
		}
		'split-window' {
			if live() {
				cmd_name := if '-h' in args[1..] { 'split_h' } else { 'split_v' }
				resp := proto.call(address(), proto.Request{ cmd: cmd_name }) or {
					println(err.msg())
					return true
				}
				println('split: ${resp.panes} panes')
				return true
			}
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
			if live() {
				resp := proto.call(address(), proto.Request{ cmd: 'close', pane: pane_index(args[1..]) }) or {
					println(err.msg())
					return true
				}
				println('panes: ${resp.panes}')
				return true
			}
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
				'check' {
					issues := config.check(config.load())
					if issues.len == 0 {
						println('config OK')
					} else {
						for issue in issues {
							println('issue: ${issue}')
						}
					}
				}
				else {
					println(config.describe(config.load()))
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
			if live() {
				resp := proto.call(address(), proto.Request{ cmd: 'send', text: text + '\r' }) or {
					println(err.msg())
					return true
				}
				println(if resp.ok { 'sent' } else { resp.text })
			} else {
				persist.queue_input(text + '\r')
				println('queued')
			}
		}
		else {
			println('unknown command: ${cmd}')
			usage()
		}
	}
	return true
}
