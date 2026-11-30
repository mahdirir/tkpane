module session

import termkit
import termkit.layout
import tkpane.screen
import tkpane.tty

pub const split_horizontal = 0
pub const split_vertical = 1

pub const layout_tree = 0
pub const layout_even_h = 1
pub const layout_even_v = 2
pub const layout_main_h = 3
pub const layout_main_v = 4

// Pane is one terminal pane with its own screen and child command.
pub struct Pane {
pub mut:
	id      int
	title   string = 'pane'
	command string
	screen  screen.Screen
	pty     tty.Pty
	cols    int
	rows    int
}

// Session holds the panes, their split directions and the selected pane.
// Each split divides the rectangle at the same index in the derived layout,
// so the pane list and the rectangle list always stay in step.
pub struct Session {
pub mut:
	panes            []Pane
	active           int
	splits           []int
	fractions        []f32
	next_id          int = 1
	default_fraction f32 = 0.5
	layout_mode      int
}

// new_session creates a session with one pane.
pub fn new_session(cols int, rows int) Session {
	mut s := Session{}
	s.panes << Pane{
		id:     1
		title:  'pane 1'
		screen: screen.new_screen(cols, rows)
		cols:   cols
		rows:   rows
	}
	s.next_id = 2
	return s
}

fn fraction_at(s &Session, index int) f32 {
	if index < 0 || index >= s.fractions.len {
		return 0.5
	}
	f := s.fractions[index]
	if f < 0.05 {
		return 0.05
	}
	if f > 0.95 {
		return 0.95
	}
	return f
}

fn divide_first(mut out []layout.Rect, dir int, f f32) {
	if out.len == 0 {
		return
	}
	r := out[0]
	mut first := layout.Rect{}
	mut second := layout.Rect{}
	if dir == split_vertical {
		mut w := int(f * f32(r.width))
		if w < 1 {
			w = 1
		}
		if w >= r.width {
			w = r.width - 1
		}
		first = layout.Rect{ x: r.x, y: r.y, width: w, height: r.height }
		second = layout.Rect{ x: r.x + w, y: r.y, width: r.width - w, height: r.height }
	} else {
		mut h := int(f * f32(r.height))
		if h < 1 {
			h = 1
		}
		if h >= r.height {
			h = r.height - 1
		}
		first = layout.Rect{ x: r.x, y: r.y, width: r.width, height: h }
		second = layout.Rect{ x: r.x, y: r.y + h, width: r.width, height: r.height - h }
	}
	out[0] = first
	out.insert(1, second)
}

// split divides the focused pane and selects the new pane. The focused pane
// is moved to the first rectangle so the new split applies exactly to it.
pub fn (mut s Session) split(direction int) bool {
	if direction != split_horizontal && direction != split_vertical {
		return false
	}
	if s.panes.len == 0 {
		return false
	}
	if s.active > 0 {
		tmp := s.panes[0]
		s.panes[0] = s.panes[s.active]
		s.panes[s.active] = tmp
		s.active = 0
	}
	id := s.next_id
	s.next_id++
	s.splits << direction
	fraction := if s.default_fraction > 0 { s.default_fraction } else { f32(0.5) }
	s.fractions << fraction
	s.panes.insert(1, Pane{
		id:     id
		title:  'pane ${id}'
		screen: screen.new_screen(1, 1)
	})
	s.active = 1
	return true
}

// close removes the selected pane and the split that created it. The base
// pane cannot be removed; closing it removes its neighbour instead.
pub fn (mut s Session) close() bool {
	if s.panes.len <= 1 {
		return false
	}
	i := if s.active > 0 { s.active } else { 1 }
	s.panes.delete(i)
	if s.splits.len > 0 {
		idx := s.splits.len - i
		if idx >= 0 && idx < s.splits.len {
			s.splits.delete(idx)
			s.fractions.delete(idx)
		} else {
			last := s.splits.len - 1
			s.splits.delete(last)
			s.fractions.delete(last)
		}
	}
	if s.active >= s.panes.len {
		s.active = s.panes.len - 1
	}
	return true
}

// focus_next selects the next pane, wrapping around.
pub fn (mut s Session) focus_next() {
	if s.panes.len > 1 {
		s.active = (s.active + 1) % s.panes.len
	}
}

// focus_prev selects the previous pane, wrapping around.
pub fn (mut s Session) focus_prev() {
	if s.panes.len > 1 {
		s.active = (s.active + s.panes.len - 1) % s.panes.len
	}
}

// set_fraction changes how the given split divides its rectangle.
pub fn (mut s Session) set_fraction(index int, value f32) bool {
	if index < 0 || index >= s.fractions.len {
		return false
	}
	s.fractions[index] = value
	if s.fractions[index] < 0.05 {
		s.fractions[index] = 0.05
	}
	if s.fractions[index] > 0.95 {
		s.fractions[index] = 0.95
	}
	return true
}

// split_rect returns the rectangle that split index divides.
pub fn (s Session) split_rect(index int, area layout.Rect) ?layout.Rect {
	if index < 0 || index >= s.splits.len {
		return none
	}
	mut out := [area]
	for i, dir in s.splits {
		if i == index {
			return out[0]
		}
		divide_first(mut out, dir, fraction_at(s, i))
	}
	return none
}

// rects computes one rectangle per pane for the given area.
pub fn (s Session) rects(area layout.Rect) []layout.Rect {
	n := s.panes.len
	if n <= 0 {
		return []layout.Rect{}
	}
	match s.layout_mode {
		layout_even_h {
			mut out := []layout.Rect{len: n, init: layout.Rect{}}
			mut y := area.y
			for i in 0 .. n {
				h := if i == n - 1 { area.bottom() - y } else { area.height / n }
				out[i] = layout.Rect{ x: area.x, y: y, width: area.width, height: h }
				y += h
			}
			return out
		}
		layout_even_v {
			mut out := []layout.Rect{len: n, init: layout.Rect{}}
			mut x := area.x
			for i in 0 .. n {
				w := if i == n - 1 { area.right() - x } else { area.width / n }
				out[i] = layout.Rect{ x: x, y: area.y, width: w, height: area.height }
				x += w
			}
			return out
		}
		layout_main_h {
			mut out := []layout.Rect{len: n, init: layout.Rect{}}
			mut first_h := int(s.default_fraction * f32(area.height))
			if first_h < 1 {
				first_h = 1
			}
			out[0] = layout.Rect{ x: area.x, y: area.y, width: area.width, height: first_h }
			if n > 1 {
				rest_y := area.y + first_h
				rest_h := area.bottom() - rest_y
				w := area.width / (n - 1)
				for i in 1 .. n {
					x := area.x + (i - 1) * w
					width := if i == n - 1 { area.right() - x } else { w }
					out[i] = layout.Rect{ x: x, y: rest_y, width: width, height: rest_h }
				}
			}
			return out
		}
		layout_main_v {
			mut out := []layout.Rect{len: n, init: layout.Rect{}}
			mut first_w := int(s.default_fraction * f32(area.width))
			if first_w < 1 {
				first_w = 1
			}
			out[0] = layout.Rect{ x: area.x, y: area.y, width: first_w, height: area.height }
			if n > 1 {
				rest_x := area.x + first_w
				rest_w := area.right() - rest_x
				h := area.height / (n - 1)
				for i in 1 .. n {
					y := area.y + (i - 1) * h
					height := if i == n - 1 { area.bottom() - y } else { h }
					out[i] = layout.Rect{ x: rest_x, y: y, width: rest_w, height: height }
				}
			}
			return out
		}
		else {}
	}
	mut out := [area]
	for i, dir in s.splits {
		divide_first(mut out, dir, fraction_at(s, i))
	}
	return out
}

pub fn (mut s Session) next_layout() int {
	s.layout_mode = (s.layout_mode + 1) % 5
	return s.layout_mode
}

pub fn (mut s Session) swap_active(delta int) {
	if s.panes.len < 2 {
		return
	}
	target := (s.active + delta + s.panes.len) % s.panes.len
	tmp := s.panes[s.active]
	s.panes[s.active] = s.panes[target]
	s.panes[target] = tmp
	s.active = target
}

// layout resizes each pane's screen to match its rectangle.
pub fn (mut s Session) layout(area layout.Rect) {
	rects := s.rects(area)
	for i, r in rects {
		if i >= s.panes.len {
			break
		}
		// The renderer uses the first/last rows for the border and the last
		// column for the scrollbar, so the screen must match the interior.
		mut cols := r.width - 3
		mut rows := r.height - 2
		if cols < 1 {
			cols = 1
		}
		if rows < 1 {
			rows = 1
		}
		s.panes[i].cols = cols
		s.panes[i].rows = rows
		s.panes[i].screen.resize(cols, rows)
	}
}

// active_pane returns the selected pane by index.
pub fn (s &Session) active_pane() &Pane {
	if s.panes.len == 0 {
		return unsafe { &Pane{} }
	}
	i := if s.active >= 0 && s.active < s.panes.len { s.active } else { 0 }
	return &s.panes[i]
}

// key_action maps a termkit key to an app action name.
// fraction returns the current split ratio, clamped to a usable range.
pub fn (s Session) fraction(index int) f32 {
	return fraction_at(s, index)
}

pub fn key_action(msg termkit.KeyMsg) string {
	if msg.is_ctrl() {
		match msg.key {
			'b' {
				return 'split_v'
			}
			'v' {
				return 'split_h'
			}
			'n' {
				return 'focus_next'
			}
			'p' {
				return 'focus_prev'
			}
			'c' {
				return 'close'
			}
			'q' {
				return 'quit'
			}
			'r' {
				return 'rename'
			}
			'x' {
				return 'detach'
			}
			else {}
		}
	}
	return ''
}

// SavedPane is the on-disk form of one pane. Live child processes cannot be
// serialized, so attaching restores screens and layout with fresh shells.
pub struct SavedPane {
pub mut:
	id      int
	title   string
	command string
	screen  screen.SavedScreen
}

// SavedSession is the on-disk form of a detached session.
pub struct SavedSession {
pub mut:
	panes       []SavedPane
	splits      []int
	fractions   []f32
	active      int
	layout_mode int
}

// snapshot captures everything that can be restored across a detach.
pub fn snapshot(s &Session) SavedSession {
	mut out := SavedSession{
		splits:      s.splits.clone()
		fractions:   s.fractions.clone()
		active:      s.active
		layout_mode: s.layout_mode
	}
	for pane in s.panes {
		out.panes << SavedPane{
			id:      pane.id
			title:   pane.title
			command: pane.command
			screen:  pane.screen.dump()
		}
	}
	return out
}

// restore rebuilds a session from a snapshot.
pub fn restore(d SavedSession) Session {
	mut s := Session{}
	mut largest_id := 0
	for saved in d.panes {
		s.panes << Pane{
			id:      saved.id
			title:   saved.title
			command: saved.command
			screen:  screen.restore_screen(saved.screen)
		}
		if saved.id > largest_id {
			largest_id = saved.id
		}
	}
	s.splits = d.splits.clone()
	s.fractions = d.fractions.clone()
	s.active = if d.active >= 0 && d.active < s.panes.len { d.active } else { 0 }
	s.layout_mode = d.layout_mode
	s.next_id = largest_id + 1
	if s.next_id < 2 {
		s.next_id = 2
	}
	return s
}
