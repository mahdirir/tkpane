module screen

import termkit
import encoding.base64

// feed consumes a chunk of terminal output, including partial escape
// sequences and partial UTF-8 characters split across chunks.
pub fn (mut s Screen) feed(data string) {
	for ch in data.bytes() {
		s.feed_byte(ch)
	}
}

fn (mut s Screen) finish_osc() {
	body := s.osc_buf
	s.osc_buf = ''
	if body.starts_with('52;c;') {
		s.clipboard = base64.decode_str(body[5..])
		return
	}
	if body.len < 2 || body[1] != `;` {
		return
	}
	code := body[..1]
	if code == '0' || code == '1' || code == '2' {
		s.title = body[2..]
	}
}

fn (mut s Screen) feed_byte(ch u8) {
	if s.state == 1 {
		match ch {
			`[` {
				s.state = 2
				s.params = ''
			}
			`]` {
				s.state = 3
				s.osc_buf = ''
			}
			`7` {
				s.save_cursor()
				s.state = 0
			}
			`8` {
				s.restore_cursor()
				s.state = 0
			}
			`M` {
				s.reverse_index()
				s.state = 0
			}
			else {
				s.state = 0
			}
		}
		return
	}
	if s.state == 2 {
		if ch >= 0x40 && ch <= 0x7e {
			s.dispatch_csi(ch)
			s.state = 0
		} else {
			s.params += ch.ascii_str()
		}
		return
	}
	if s.state == 3 {
		if ch == 7 {
			s.finish_osc()
			s.state = 0
		} else if ch == 0x1b {
			s.state = 4
		} else {
			s.osc_buf += ch.ascii_str()
		}
		return
	}
	if s.state == 4 {
		if ch == `\\` {
			s.finish_osc()
			s.state = 0
		} else {
			s.osc_buf += '\x1b' + ch.ascii_str()
			s.state = 3
		}
		return
	}
	if ch == 0x1b {
		s.utf8_need = 0
		s.utf8_buf = []u8{}
		s.state = 1
		return
	}
	if ch == 0x0d {
		s.carriage_return()
		return
	}
	if ch == 0x0a {
		s.line_feed()
		return
	}
	if ch == 0x08 {
		s.backspace()
		return
	}
	if ch == 0x09 {
		s.tab()
		return
	}
	if ch < 0x20 || ch == 0x7f {
		return
	}
	if s.utf8_need > 0 {
		s.utf8_buf << ch
		if s.utf8_buf.len >= s.utf8_need {
			s.put(s.utf8_buf.bytestr())
			s.utf8_buf = []u8{}
			s.utf8_need = 0
		}
		return
	}
	if ch < 0x80 {
		s.put(ch.ascii_str())
		return
	}
	if ch >= 0xc2 && ch <= 0xdf {
		s.utf8_need = 2
	} else if ch >= 0xe0 && ch <= 0xef {
		s.utf8_need = 3
	} else if ch >= 0xf0 && ch <= 0xf4 {
		s.utf8_need = 4
	} else {
		return
	}
	s.utf8_buf = [ch]
}

fn csi_ints(raw string) []int {
	mut out := []int{}
	for part in raw.split(';') {
		out << if part == '' { 0 } else { part.int() }
	}
	return out
}

fn step(n int) int {
	return if n < 1 { 1 } else { n }
}

fn (mut s Screen) dispatch_csi(final u8) {
	private := s.params.starts_with('?')
	raw := if private || s.params.starts_with('>') { s.params[1..] } else { s.params }
	nums := csi_ints(raw)
	first := if nums.len > 0 { nums[0] } else { 0 }
	match final {
		`A` {
			s.move_cursor(0, -step(first))
		}
		`B`, `e` {
			s.move_cursor(0, step(first))
		}
		`C`, `a` {
			s.move_cursor(step(first), 0)
		}
		`D` {
			s.move_cursor(-step(first), 0)
		}
		`E` {
			s.move_cursor(0, step(first))
			s.carriage_return()
		}
		`F` {
			s.move_cursor(0, -step(first))
			s.carriage_return()
		}
		`G` {
			s.set_column(first)
		}
		`H`, `f` {
			row := if nums.len > 0 { nums[0] } else { 1 }
			col := if nums.len > 1 { nums[1] } else { 1 }
			s.set_cursor(row, col)
		}
		`I` {
			s.cx += step(first) * 8
			if s.cx >= s.cols {
				s.cx = s.cols - 1
			}
		}
		`J` {
			s.erase_display(first)
		}
		`K` {
			s.erase_line(first)
		}
		`L` {
			s.insert_lines(first)
		}
		`M` {
			s.delete_lines(first)
		}
		`P` {
			s.delete_chars(first)
		}
		`S` {
			s.scroll_up_lines(first)
		}
		`T` {
			s.scroll_down_lines(first)
		}
		`X` {
			s.erase_chars(first)
		}
		`@` {
			s.insert_chars(first)
		}
		`d` {
			s.set_row(first)
		}
		`h`, `l` {
			if private {
				s.set_private_mode(first, final == `h`)
			}
		}
		`m` {
			s.set_sgr(raw, nums)
		}
		`q` {
			s.cursor_style = cursor_style_name(first)
		}
		`r` {
			if !private {
				if nums.len > 1 {
					s.set_scroll_region(first, nums[1])
				} else {
					s.set_scroll_region(0, 0)
				}
			}
		}
		`s` {
			s.save_cursor()
		}
		`u` {
			s.restore_cursor()
		}
		else {}
	}
}

fn cursor_style_name(style int) string {
	return match style {
		0, 1 { 'block' }
		2 { 'underline' }
		3, 4 { 'bar' }
		else { '' }
	}
}

fn (mut s Screen) set_private_mode(mode int, enabled bool) {
	match mode {
		6 {
			s.origin_mode = enabled
		}
		7 {
			s.autowrap = enabled
		}
		12 {
			s.attrs = if enabled { s.attrs | attr_blink } else { s.attrs & ~attr_blink }
		}
		25 {
			s.cursor_visible = enabled
		}
		1000, 1002, 1003 {
			s.mouse_reporting = enabled
		}
		1006, 1015 {
			s.mouse_sgr = enabled
		}
		2004 {
			s.bracketed_paste = enabled
		}
		else {}
	}
}

fn (mut s Screen) set_sgr(raw string, nums []int) {
	_ = raw
	mut i := 0
	for i < nums.len {
		n := nums[i]
		match n {
			0 {
				s.fg = ''
				s.bg = ''
				s.attrs = 0
			}
			1 {
				s.attrs |= termkit.attr_bold
			}
			2 {
				s.attrs |= attr_faint
			}
			3 {
				s.attrs |= termkit.attr_italic
			}
			4 {
				s.attrs |= termkit.attr_underline
			}
			5, 6 {
				s.attrs |= attr_blink
			}
			7 {
				s.attrs |= termkit.attr_reverse
			}
			8 {
				s.attrs |= attr_hidden
			}
			9 {
				s.attrs |= attr_strike
			}
			21 {
				s.attrs |= attr_strike
			}
			22 {
				s.attrs &= u8(255 - termkit.attr_bold - attr_faint)
			}
			23 {
				s.attrs &= u8(255 - termkit.attr_italic)
			}
			24 {
				s.attrs &= u8(255 - termkit.attr_underline)
			}
			25 {
				s.attrs &= u8(255 - attr_blink)
			}
			27 {
				s.attrs &= u8(255 - termkit.attr_reverse)
			}
			28 {
				s.attrs &= u8(255 - attr_hidden)
			}
			29 {
				s.attrs &= u8(255 - attr_strike)
			}
			30...37 {
				s.fg = '${n}'
			}
			39 {
				s.fg = ''
			}
			40...47 {
				s.bg = '${n}'
			}
			49 {
				s.bg = ''
			}
			90...97 {
				s.fg = '${n - 60}'
			}
			100...107 {
				s.bg = '${n - 60}'
			}
			38, 48 {
				if i + 2 < nums.len && nums[i + 1] == 5 {
					param := '${n};5;${nums[i + 2]}'
					if n == 38 {
						s.fg = param
					} else {
						s.bg = param
					}
					i += 2
				} else if i + 4 < nums.len && nums[i + 1] == 2 {
					param := '${n};2;${nums[i + 2]};${nums[i + 3]};${nums[i + 4]}'
					if n == 38 {
						s.fg = param
					} else {
						s.bg = param
					}
					i += 4
				}
			}
			else {}
		}
		i++
	}
}
