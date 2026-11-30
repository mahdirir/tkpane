module screen

import termkit

pub const default_history = 2000

pub const attr_faint = u8(16)
pub const attr_blink = u8(32)
pub const attr_hidden = u8(64)
pub const attr_strike = u8(128)

// Cell is one visible character on a pane's screen.
pub struct Cell {
pub mut:
	ch    string = ' '
	fg    string
	bg    string
	attrs u8
	// span is the number of cells the glyph occupies: 1 normal, 2 wide,
	// 0 continuation of the wide glyph immediately to its left.
	span u8 = 1
}

// SavedScreen is the serializable form of a Screen, used by detach/attach.
pub struct SavedScreen {
pub mut:
	cols            int
	rows            int
	cx              int
	cy              int
	fg              string
	bg              string
	attrs           u8
	title           string
	cursor_visible  bool
	autowrap        bool
	origin_mode     bool
	bracketed_paste bool
	mouse_reporting bool
	mouse_sgr       bool
	cursor_style    string
	cells           []Cell
	history         [][]Cell
}

// Screen is the visible state of a pane. It is independent of the terminal so
// it can be fed and inspected in tests without a PTY.
pub struct Screen {
pub mut:
	cols            int
	rows            int
	cx              int
	cy              int
	fg              string
	bg              string
	attrs           u8
	title           string
	cursor_visible  bool = true
	autowrap        bool = true
	origin_mode     bool
	bracketed_paste bool
	mouse_reporting bool
	mouse_sgr       bool
	cursor_style    string
	clipboard       string
	max_history     int = default_history
mut:
	cells         []Cell
	saved_cx      int
	saved_cy      int
	state         u8
	params        string
	utf8_need     int
	utf8_buf      []u8
	osc_buf       string
	history       [][]Cell
	view_offset   int
	scroll_top    int
	scroll_bottom int = -1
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
	if s.scroll_bottom >= rows || s.scroll_top >= rows {
		s.scroll_top = 0
		s.scroll_bottom = -1
	}
	s.view_offset = 0
}

fn (s Screen) row_copy(y int) []Cell {
	mut row := []Cell{len: s.cols, init: Cell{}}
	if y < 0 || y >= s.rows || s.cells.len == 0 {
		return row
	}
	for x in 0 .. s.cols {
		row[x] = s.cells[y * s.cols + x]
	}
	return row
}

fn (mut s Screen) push_history(row []Cell) {
	if s.cols <= 0 || row.len == 0 {
		return
	}
	s.history << row.clone()
	limit := if s.max_history > 0 { s.max_history } else { default_history }
	if s.history.len > limit {
		s.history.delete(0)
	}
	if s.view_offset > 0 {
		s.view_offset++
	}
}

// cells_at returns one row of what is currently displayed. A positive view
// offset shows scrollback instead of the live screen.
fn (s Screen) cells_at(y int) []Cell {
	if y < 0 || y >= s.rows {
		return []Cell{len: s.cols, init: Cell{}}
	}
	if s.view_offset <= 0 || s.history.len == 0 {
		return s.row_copy(y)
	}
	start := s.history.len - s.view_offset + y
	if start < 0 {
		return []Cell{len: s.cols, init: Cell{}}
	}
	if start < s.history.len {
		row := s.history[start]
		if row.len >= s.cols {
			return row[..s.cols]
		}
		mut padded := row.clone()
		for _ in row.len .. s.cols {
			padded << Cell{}
		}
		return padded
	}
	idx := (start - s.history.len) * s.cols
	if idx < 0 || idx + s.cols > s.cells.len {
		return []Cell{len: s.cols, init: Cell{}}
	}
	return s.cells[idx..idx + s.cols]
}

// history_len reports how many lines are retained in scrollback.
pub fn (s Screen) history_len() int {
	return s.history.len
}

// scroll_up moves the viewing window back into scrollback.
pub fn (mut s Screen) scroll_up(n int) {
	limit := s.history.len
	s.view_offset += if n < 1 { 1 } else { n }
	if s.view_offset > limit {
		s.view_offset = limit
	}
}

// scroll_down moves the viewing window toward the live screen.
pub fn (mut s Screen) scroll_down(n int) {
	s.view_offset -= if n < 1 { 1 } else { n }
	if s.view_offset < 0 {
		s.view_offset = 0
	}
}

// scrolled reports how many lines back the view is.
pub fn (s Screen) scrolled() int {
	return s.view_offset
}

// set_view_offset moves the viewing window to a specific scrollback offset.
pub fn (mut s Screen) set_view_offset(value int) {
	s.view_offset = if value < 0 { 0 } else { value }
	if s.view_offset > s.history.len {
		s.view_offset = s.history.len
	}
}

// reset_scroll returns the view to the live screen.
pub fn (mut s Screen) reset_scroll() {
	s.view_offset = 0
}

// plain_lines returns history followed by the live rows without SGR codes.
pub fn (s Screen) plain_lines() []string {
	mut lines := []string{len: s.history.len + s.rows, init: ''}
	for i, row in s.history {
		mut text := ''
		for c in row {
			if c.span != 0 {
				text += c.ch
			}
		}
		lines[i] = text
	}
	for y in 0 .. s.rows {
		mut text := ''
		for c in s.cells_at(y) {
			if c.span != 0 {
				text += c.ch
			}
		}
		lines[s.history.len + y] = text
	}
	return lines
}

// dump returns a serializable snapshot of the screen.
pub fn (s Screen) dump() SavedScreen {
	return SavedScreen{
		cols:            s.cols
		rows:            s.rows
		cx:              s.cx
		cy:              s.cy
		fg:              s.fg
		bg:              s.bg
		attrs:           s.attrs
		title:           s.title
		cursor_visible:  s.cursor_visible
		autowrap:        s.autowrap
		origin_mode:     s.origin_mode
		bracketed_paste: s.bracketed_paste
		mouse_reporting: s.mouse_reporting
		mouse_sgr:       s.mouse_sgr
		cursor_style:    s.cursor_style
		cells:           s.cells.clone()
		history:         s.history.clone()
	}
}

// restore_screen rebuilds a screen from a snapshot.
pub fn restore_screen(d SavedScreen) Screen {
	mut s := new_screen(d.cols, d.rows)
	s.cx = d.cx
	s.cy = d.cy
	s.fg = d.fg
	s.bg = d.bg
	s.attrs = d.attrs
	s.title = d.title
	s.cursor_visible = d.cursor_visible
	s.autowrap = d.autowrap
	s.origin_mode = d.origin_mode
	s.bracketed_paste = d.bracketed_paste
	s.mouse_reporting = d.mouse_reporting
	s.mouse_sgr = d.mouse_sgr
	s.cursor_style = d.cursor_style
	if d.cells.len == d.cols * d.rows {
		s.cells = d.cells.clone()
	}
	s.history = d.history.clone()
	return s
}

// put writes one character at the cursor, wrapping at the right edge.
pub fn (mut s Screen) put(text string) {
	if text == '' || s.cells.len == 0 || s.cx < 0 || s.cy < 0 || s.cx >= s.cols || s.cy >= s.rows {
		return
	}
	mut width := utf8_str_visible_length(text)
	if width < 1 {
		width = 1
	}
	if width > 2 {
		width = 1
	}
	if s.cx + width > s.cols {
		s.cx = 0
		s.line_feed()
		if s.cy >= s.rows {
			return
		}
	}
	idx := s.cy * s.cols + s.cx
	s.cells[idx].ch = text
	s.cells[idx].fg = s.fg
	s.cells[idx].bg = s.bg
	s.cells[idx].attrs = s.attrs
	s.cells[idx].span = u8(width)
	for x in s.cx + 1 .. s.cx + width {
		if x < s.cols {
			s.cells[s.cy * s.cols + x] = Cell{
				fg:    s.fg
				bg:    s.bg
				attrs: s.attrs
				span:  u8(0)
			}
		}
	}
	s.cx += width
	if s.cx >= s.cols && s.autowrap {
		s.cx = 0
		s.line_feed()
	} else if s.cx >= s.cols {
		s.cx = s.cols - 1
	}
}

// carriage_return moves the cursor to column zero.
pub fn (mut s Screen) carriage_return() {
	s.cx = 0
}

fn (s Screen) scroll_bounds() (int, int) {
	bottom := if s.scroll_bottom >= 0 && s.scroll_bottom < s.rows {
		s.scroll_bottom
	} else {
		s.rows - 1
	}
	top := if s.scroll_top >= 0 && s.scroll_top <= bottom {
		s.scroll_top
	} else {
		0
	}
	return top, bottom
}

// scroll_region_up shifts a region up one line and keeps the old top line in
// scrollback.
pub fn (mut s Screen) scroll_region_up() {
	if s.rows <= 0 || s.cols <= 0 {
		return
	}
	top, bottom := s.scroll_bounds()
	s.push_history(s.row_copy(top))
	for y in top .. bottom {
		for x in 0 .. s.cols {
			s.cells[y * s.cols + x] = s.cells[(y + 1) * s.cols + x]
		}
	}
	for x in 0 .. s.cols {
		s.cells[bottom * s.cols + x] = Cell{}
	}
}

// scroll_region_down shifts a region down one line.
pub fn (mut s Screen) scroll_region_down() {
	if s.rows <= 0 || s.cols <= 0 {
		return
	}
	top, bottom := s.scroll_bounds()
	for i in 0 .. bottom - top {
		y := bottom - 1 - i
		for x in 0 .. s.cols {
			s.cells[(y + 1) * s.cols + x] = s.cells[y * s.cols + x]
		}
	}
	for x in 0 .. s.cols {
		s.cells[top * s.cols + x] = Cell{}
	}
}

// line_feed moves down one line, scrolling when at the bottom of the region.
pub fn (mut s Screen) line_feed() {
	_, bottom := s.scroll_bounds()
	if s.cy < bottom {
		s.cy++
		return
	}
	s.scroll_region_up()
}

// reverse_index moves up one line, scrolling down at the top of the region.
pub fn (mut s Screen) reverse_index() {
	top, _ := s.scroll_bounds()
	if s.cy > top {
		s.cy--
		return
	}
	s.scroll_region_down()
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
	mut r := if row < 1 { 1 } else { row }
	c := if col < 1 { 1 } else { col }
	if s.origin_mode {
		top, bottom := s.scroll_bounds()
		r += top
		if r - 1 > bottom {
			r = bottom + 1
		}
	}
	s.cy = if r - 1 >= s.rows { s.rows - 1 } else { r - 1 }
	s.cx = if c - 1 >= s.cols { s.cols - 1 } else { c - 1 }
}

// set_column implements CSI G (one-based).
pub fn (mut s Screen) set_column(col int) {
	c := if col < 1 { 1 } else { col }
	s.cx = if c - 1 >= s.cols { s.cols - 1 } else { c - 1 }
}

// set_row implements CSI d (one-based).
pub fn (mut s Screen) set_row(row int) {
	r := if row < 1 { 1 } else { row }
	s.cy = if r - 1 >= s.rows { s.rows - 1 } else { r - 1 }
}

// save_cursor stores the cursor for CSI s and ESC 7.
pub fn (mut s Screen) save_cursor() {
	s.saved_cx = s.cx
	s.saved_cy = s.cy
}

// restore_cursor restores the cursor for CSI u and ESC 8.
pub fn (mut s Screen) restore_cursor() {
	s.cx = s.saved_cx
	s.cy = s.saved_cy
	if s.cx >= s.cols {
		s.cx = s.cols - 1
	}
	if s.cy >= s.rows {
		s.cy = s.rows - 1
	}
}

// set_scroll_region implements CSI r; an empty parameter resets it.
pub fn (mut s Screen) set_scroll_region(top int, bottom int) {
	if top < 1 || bottom < top || bottom > s.rows {
		s.scroll_top = 0
		s.scroll_bottom = -1
		return
	}
	s.scroll_top = top - 1
	s.scroll_bottom = bottom - 1
	s.cy = s.scroll_top
	s.cx = 0
}

pub fn (mut s Screen) scroll_up_lines(n int) {
	count := if n < 1 { 1 } else { n }
	for _ in 0 .. count {
		s.scroll_region_up()
	}
}

pub fn (mut s Screen) scroll_down_lines(n int) {
	count := if n < 1 { 1 } else { n }
	for _ in 0 .. count {
		s.scroll_region_down()
	}
}

pub fn (mut s Screen) insert_lines(n int) {
	count := if n < 1 { 1 } else { n }
	top, bottom := s.scroll_bounds()
	if s.cy < top || s.cy > bottom {
		return
	}
	for _ in 0 .. count {
		for i in 0 .. bottom - s.cy {
			y := bottom - 1 - i
			for x in 0 .. s.cols {
				s.cells[(y + 1) * s.cols + x] = s.cells[y * s.cols + x]
			}
		}
		for x in 0 .. s.cols {
			s.cells[s.cy * s.cols + x] = Cell{}
		}
	}
}

pub fn (mut s Screen) delete_lines(n int) {
	count := if n < 1 { 1 } else { n }
	top, bottom := s.scroll_bounds()
	if s.cy < top || s.cy > bottom {
		return
	}
	for _ in 0 .. count {
		for y in s.cy .. bottom {
			for x in 0 .. s.cols {
				s.cells[y * s.cols + x] = if y + 1 <= bottom {
					s.cells[(y + 1) * s.cols + x]
				} else {
					Cell{}
				}
			}
		}
	}
}

pub fn (mut s Screen) insert_chars(n int) {
	count := if n < 1 { 1 } else { n }
	if s.cx < 0 || s.cx >= s.cols {
		return
	}
	row := s.cy * s.cols
	for _ in 0 .. count {
		for i in 0 .. s.cols - 1 - s.cx {
			x := s.cols - 1 - i
			s.cells[row + x] = s.cells[row + x - 1]
		}
		s.cells[row + s.cx] = Cell{}
	}
}

pub fn (mut s Screen) delete_chars(n int) {
	count := if n < 1 { 1 } else { n }
	if s.cx < 0 || s.cx >= s.cols {
		return
	}
	row := s.cy * s.cols
	for _ in 0 .. count {
		for x in s.cx .. s.cols {
			s.cells[row + x] = if x + 1 < s.cols { s.cells[row + x + 1] } else { Cell{} }
		}
	}
}

fn (mut s Screen) erase_range(from int, to int) {
	for x in from .. to {
		if x >= 0 && x < s.cells.len {
			s.cells[x] = Cell{}
		}
	}
}

pub fn (mut s Screen) erase_chars(n int) {
	count := if n < 1 { 1 } else { n }
	start := s.cy * s.cols + s.cx
	s.erase_range(start, if start + count <= s.cells.len { start + count } else { s.cells.len })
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
		row := s.cells_at(y)
		for x in 0 .. s.cols {
			c := row[x]
			if c.span == 0 {
				continue
			}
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
				if c.attrs & attr_faint != 0 {
					line += '\x1b[2m'
				}
				if c.attrs & termkit.attr_italic != 0 {
					line += '\x1b[3m'
				}
				if c.attrs & termkit.attr_underline != 0 {
					line += '\x1b[4m'
				}
				if c.attrs & attr_blink != 0 {
					line += '\x1b[5m'
				}
				if c.attrs & termkit.attr_reverse != 0 {
					line += '\x1b[7m'
				}
				if c.attrs & attr_hidden != 0 {
					line += '\x1b[8m'
				}
				if c.attrs & attr_strike != 0 {
					line += '\x1b[9m'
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
