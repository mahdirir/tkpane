module main

import termkit

// Cell is one visible character on a pane's screen.
pub struct Cell {
pub mut:
	ch    string = ' '
	fg    string
	bg    string
	attrs u8
}

// Screen is the visible state of a pane. It is independent of the terminal so
// it can be fed and inspected in tests without a PTY.
pub struct Screen {
pub mut:
	cols  int
	rows  int
	cx    int
	cy    int
	fg    string
	bg    string
	attrs u8
mut:
	cells     []Cell
	saved_cx  int
	saved_cy  int
	state     u8
	params    string
	utf8_need int
	utf8_buf  []u8
}

// new_screen creates a blank screen of the given size.
pub fn new_screen(cols int, rows int) Screen {
	mut s := Screen{}
	s.resize(cols, rows)
	return s
}

// resize changes the screen size, keeping cells that still fit.
pub fn (mut s Screen) resize(cols int, rows int) {
	if cols <= 0 || rows <= 0 {
		return
	}
	mut cells := []Cell{len: cols * rows, init: Cell{}}
	for y in 0 .. if rows < s.rows { rows } else { s.rows } {
		for x in 0 .. if cols < s.cols { cols } else { s.cols } {
			cells[y * cols + x] = s.cells[y * s.cols + x]
		}
	}
	s.cols = cols
	s.rows = rows
	s.cells = cells
	if s.cx >= cols {
		s.cx = cols - 1
	}
	if s.cy >= rows {
		s.cy = rows - 1
	}
}

// put writes one character at the cursor, wrapping at the right edge.
pub fn (mut s Screen) put(text string) {
	if text == '' || s.cells.len == 0 || s.cx < 0 || s.cy < 0 || s.cx >= s.cols || s.cy >= s.rows {
		return
	}
	idx := s.cy * s.cols + s.cx
	s.cells[idx].ch = text
	s.cells[idx].fg = s.fg
	s.cells[idx].bg = s.bg
	s.cells[idx].attrs = s.attrs
	s.cx++
	if s.cx >= s.cols {
		s.cx = 0
		s.line_feed()
	}
}

// carriage_return moves the cursor to column zero.
pub fn (mut s Screen) carriage_return() {
	s.cx = 0
}

// line_feed moves down one line, scrolling when at the bottom.
pub fn (mut s Screen) line_feed() {
	if s.cy + 1 < s.rows {
		s.cy++
		return
	}
	for x in 0 .. s.cols {
		s.cells[x] = Cell{}
	}
	for y in 1 .. s.rows {
		for x in 0 .. s.cols {
			s.cells[(y - 1) * s.cols + x] = s.cells[y * s.cols + x]
			s.cells[y * s.cols + x] = Cell{}
		}
	}
}

// backspace moves one column left without erasing.
pub fn (mut s Screen) backspace() {
	if s.cx > 0 {
		s.cx--
	}
}

// tab moves to the next eight-column stop.
pub fn (mut s Screen) tab() {
	s.cx = ((s.cx / 8) + 1) * 8
	if s.cx >= s.cols {
		s.cx = s.cols - 1
	}
}

// move_cursor applies a relative CSI movement, clamped to the screen.
pub fn (mut s Screen) move_cursor(dx int, dy int) {
	s.cx = if s.cx + dx < 0 {
		0
	} else if s.cx + dx >= s.cols {
		s.cols - 1
	} else {
		s.cx + dx
	}
	s.cy = if s.cy + dy < 0 {
		0
	} else if s.cy + dy >= s.rows {
		s.rows - 1
	} else {
		s.cy + dy
	}
}

// set_cursor moves to a one-based CSI row and column.
pub fn (mut s Screen) set_cursor(row int, col int) {
	r := if row < 1 { 1 } else { row }
	c := if col < 1 { 1 } else { col }
	s.cy = if r - 1 >= s.rows { s.rows - 1 } else { r - 1 }
	s.cx = if c - 1 >= s.cols { s.cols - 1 } else { c - 1 }
}

fn (mut s Screen) erase_range(from int, to int) {
	for x in from .. to {
		s.cells[x] = Cell{}
	}
}

// erase_display implements CSI J modes 0 (cursor to end), 1 (start to cursor)
// and 2 (everything).
pub fn (mut s Screen) erase_display(mode int) {
	match mode {
		0 {
			s.erase_range(s.cy * s.cols + s.cx, s.cells.len)
		}
		1 {
			s.erase_range(0, s.cy * s.cols + s.cx + 1)
		}
		2, 3 {
			s.erase_range(0, s.cells.len)
		}
		else {}
	}
}

// erase_line implements CSI K modes 0, 1 and 2.
pub fn (mut s Screen) erase_line(mode int) {
	start := s.cy * s.cols
	match mode {
		0 {
			s.erase_range(start + s.cx, start + s.cols)
		}
		1 {
			s.erase_range(start, start + s.cx + 1)
		}
		2 {
			s.erase_range(start, start + s.cols)
		}
		else {}
	}
}

// render returns the screen as ANSI text. Consecutive cells with the same
// style share one SGR switch so the output stays small.
pub fn (s Screen) render() string {
	mut lines := []string{len: s.rows, init: ''}
	mut current_fg := ''
	mut current_bg := ''
	mut current_attrs := u8(0)
	for y in 0 .. s.rows {
		mut line := '\x1b[0m'
		current_fg = ''
		current_bg = ''
		current_attrs = 0
		for x in 0 .. s.cols {
			c := s.cells[y * s.cols + x]
			if c.fg != current_fg || c.bg != current_bg || c.attrs != current_attrs {
				line += '\x1b[0m'
				if c.fg != '' {
					line += '\x1b[${c.fg}m'
				}
				if c.bg != '' {
					line += '\x1b[${c.bg}m'
				}
				if c.attrs & termkit.attr_bold != 0 {
					line += '\x1b[1m'
				}
				if c.attrs & termkit.attr_italic != 0 {
					line += '\x1b[3m'
				}
				if c.attrs & termkit.attr_underline != 0 {
					line += '\x1b[4m'
				}
				if c.attrs & termkit.attr_reverse != 0 {
					line += '\x1b[7m'
				}
				current_fg = c.fg
				current_bg = c.bg
				current_attrs = c.attrs
			}
			line += c.ch
		}
		lines[y] = line
	}
	return lines.join('\n')
}
