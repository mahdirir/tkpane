module main

import termkit
import termkit.layout

pub const split_horizontal = 0
pub const split_vertical = 1

// Pane is one terminal pane with its own screen and child command.
pub struct Pane {
pub mut:
	id      int
	title   string = 'pane'
	command string = 'sh'
	screen  Screen
	pty     Pty
	cols    int
	rows    int
}

// Session holds the panes, their split directions and the selected pane.
// Splitting always divides the first rectangle, which keeps the layout
// deterministic and easy to reproduce in tests.
pub struct Session {
pub mut:
	panes   []Pane
	active  int
	splits  []int
	next_id int = 1
}

// new_session creates a session with one pane.
pub fn new_session(cols int, rows int) Session {
	mut s := Session{}
	s.panes << Pane{
		id:     1
		title:  'pane 1'
		screen: new_screen(cols, rows)
		cols:   cols
		rows:   rows
	}
	s.next_id = 2
	return s
}

// split adds a pane and divides the first rectangle along direction.
pub fn (mut s Session) split(direction int) bool {
	if direction != split_horizontal && direction != split_vertical {
		return false
	}
	id := s.next_id
	s.next_id++
	s.splits << direction
	s.panes << Pane{
		id:     id
		title:  'pane ${id}'
		screen: new_screen(1, 1)
	}
	s.active = s.panes.len - 1
	return true
}

// close removes the selected pane. The last pane cannot be closed.
pub fn (mut s Session) close() bool {
	if s.panes.len <= 1 {
		return false
	}
	s.panes.delete(s.active)
	if s.active < s.splits.len {
		s.splits.delete(s.active)
	} else if s.splits.len > 0 {
		s.splits.delete(s.splits.len - 1)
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

// rects computes one rectangle per pane for the given area.
pub fn (s Session) rects(area layout.Rect) []layout.Rect {
	mut out := [area]
	for dir in s.splits {
		if out.len == 0 {
			break
		}
		r := out[0]
		mut first := layout.Rect{}
		mut second := layout.Rect{}
		if dir == split_vertical {
			w := r.width / 2
			first = layout.Rect{ x: r.x, y: r.y, width: w, height: r.height }
			second = layout.Rect{ x: r.x + w, y: r.y, width: r.width - w, height: r.height }
		} else {
			h := r.height / 2
			first = layout.Rect{ x: r.x, y: r.y, width: r.width, height: h }
			second = layout.Rect{ x: r.x, y: r.y + h, width: r.width, height: r.height - h }
		}
		out[0] = first
		out.insert(1, second)
	}
	return out
}

// layout resizes each pane's screen to match its rectangle.
pub fn (mut s Session) layout(area layout.Rect) {
	rects := s.rects(area)
	for i, r in rects {
		if i >= s.panes.len {
			break
		}
		s.panes[i].cols = r.width
		s.panes[i].rows = r.height
		if r.width > 0 && r.height > 0 {
			s.panes[i].screen.resize(r.width, r.height)
		}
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
			else {}
		}
	}
	return ''
}
