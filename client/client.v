module client

import termkit
import time
import tkpane.proto

pub struct PollMsg {
pub:
	at i64
}

fn poll_msg(at i64) termkit.Msg {
	return PollMsg{ at: at }
}

// Remote is a termkit model that mirrors a live server session.
pub struct Remote {
pub mut:
	address   string
	text      string
	status    string
	cols      int = 80
	rows      int = 24
	clients   int
	client_id string
}

pub fn new_remote(address string) Remote {
	return Remote{ address: address }
}

// new_remote_with_id lets a package use a stable identity across remotes.
pub fn new_remote_with_id(address string, id string) Remote {
	return Remote{ address: address, client_id: id }
}

// client_count reports the last count returned by the daemon.
pub fn (m Remote) client_count() int {
	return m.clients
}

fn call(m Remote, req proto.Request) proto.Response {
	mut prepared := req
	if prepared.client_id == '' {
		prepared.client_id = m.client_id
	}
	return proto.call(m.address, prepared) or { proto.Response{ ok: false, text: err.msg() } }
}

pub fn (mut m Remote) init() termkit.Cmd {
	m.refresh()
	return termkit.every(1, 100 * time.millisecond, poll_msg)
}

pub fn (mut m Remote) update(msg termkit.Msg) (termkit.Model, termkit.Cmd) {
	match msg {
		PollMsg {
			m.refresh()
		}
		termkit.KeyMsg {
			// termkit reports key-down and key-up; only press events are real input.
			if !msg.is_press() {
				return m, termkit.no_cmd
			}
			if msg.is_ctrl() && msg.key == 'q' {
				return m, termkit.quit()
			}
			bytes := key_bytes(msg)
			if bytes != '' {
				resp := call(m, proto.Request{ cmd: 'send', text: bytes })
				if !resp.ok {
					m.status = resp.text
				}
			}
			m.refresh()
		}
		termkit.WindowSizeMsg {
			if msg.width > 0 && msg.height > 0 {
				m.cols = msg.width
				m.rows = msg.height
				call(m, proto.Request{ cmd: 'resize', cols: m.cols, rows: m.rows - 1 })
				m.refresh()
			}
		}
		else {}
	}
	return m, termkit.no_cmd
}

pub fn (m Remote) view() string {
	return m.text
}

fn (mut m Remote) refresh() {
	resp := call(m, proto.Request{ cmd: 'view' })
	m.clients = resp.clients
	if resp.ok {
		m.text = fit(resp.text, m.cols, m.rows)
		if resp.notice == 'input' && resp.notice_text != '' {
			m.status = 'other client typed: ${resp.notice_text}'
		} else {
			m.status = ''
		}
	} else {
		m.status = resp.text
		m.text = fit('attach failed: ${m.status}\n', m.cols, m.rows)
	}
}

fn visible_len(s string) int {
	mut out := ''
	mut i := 0
	for i < s.len {
		if s[i] == 27 {
			i++
			if i < s.len && s[i] == `[` {
				i++
				for i < s.len {
					c := s[i]
					i++
					if c >= 0x40 && c <= 0x7e {
						break
					}
				}
			} else if i < s.len && s[i] == `]` {
				i++
				for i < s.len {
					if s[i] == 7 {
						i++
						break
					}
					i++
				}
			} else if i < s.len {
				i++
			}
			continue
		}
		b := s[i]
		mut n := if b < 0x80 {
			1
		} else if b < 0xe0 {
			2
		} else if b < 0xf0 {
			3
		} else {
			4
		}
		if i + n > s.len {
			n = 1
		}
		out += s[i..i + n]
		i += n
	}
	return utf8_str_visible_length(out)
}

fn fit(text string, cols int, rows int) string {
	lines := text.split('\n')
	mut out := []string{len: rows, init: ''}
	for i in 0 .. rows {
		line := if i < lines.len { lines[i] } else { '' }
		n := visible_len(line)
		pad := if cols > n { cols - n } else { 0 }
		out[i] = line + ' '.repeat(pad)
	}
	return out.join('\n')
}

fn enter_bytes() string {
	$if windows {
		return '\r'
	} $else {
		return '\n'
	}
}

fn printable_bytes(raw string) string {
	if raw == '' || raw.contains('\x1b') {
		return ''
	}
	mut out := ''
	for b in raw.bytes() {
		if b == 10 || b == 13 {
			out += enter_bytes()
		} else if b >= 0x20 && b != 0x7f {
			out += b.ascii_str()
		}
	}
	return out
}

fn key_bytes(msg termkit.KeyMsg) string {
	match msg.key {
		termkit.key_enter {
			return enter_bytes()
		}
		termkit.key_tab {
			return '\t'
		}
		termkit.key_backspace {
			return '\x7f'
		}
		termkit.key_up {
			return '\x1b[A'
		}
		termkit.key_down {
			return '\x1b[B'
		}
		termkit.key_right {
			return '\x1b[C'
		}
		termkit.key_left {
			return '\x1b[D'
		}
		else {}
	}
	if msg.is_ctrl() && msg.key.len == 1 && msg.key[0] >= `a` && msg.key[0] <= `z` {
		return u8(msg.key[0] - `a` + 1).ascii_str()
	}
	if msg.is_alt() && msg.key.len == 1 {
		return '\x1b' + msg.key
	}
	text := printable_bytes(msg.utf8)
	if text != '' {
		return text
	}
	return msg.text()
}

pub fn run(address string) {
	mut model := new_remote(address)
	mut program := termkit.new_program(&model, termkit.ProgramOpts{ alt_screen: true })
	program.run() or { panic(err) }
}
