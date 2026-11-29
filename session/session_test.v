module session

import termkit
import termkit.layout

fn test_new_session_has_one_pane() {
	s := new_session(20, 5)
	assert s.panes.len == 1
	assert s.active == 0
	assert s.panes[0].id == 1
}

fn test_split_adds_pane_and_selects_it() {
	mut s := new_session(20, 5)
	assert s.split(split_vertical)
	assert s.panes.len == 2
	assert s.active == 1
	assert s.splits == [split_vertical]
	assert !s.split(9)
}

fn test_focus_cycles() {
	mut s := new_session(20, 5)
	s.split(split_vertical)
	s.split(split_horizontal)
	assert s.active == 1
	s.focus_next()
	assert s.active == 2
	s.focus_prev()
	assert s.active == 1
}

fn test_close_removes_pane_and_split() {
	mut s := new_session(20, 5)
	s.split(split_vertical)
	assert s.close()
	assert s.panes.len == 1
	assert !s.close()
	s.split(split_vertical)
	s.split(split_horizontal)
	assert s.close()
	assert s.panes.len == 2
	assert s.splits.len == 1
}

fn test_rects_and_layout() {
	mut s := new_session(20, 5)
	s.split(split_vertical)
	s.split(split_horizontal)
	rects := s.rects(layout.Rect{ x: 0, y: 0, width: 40, height: 12 })
	assert rects.len == 3
	assert rects[0].width == 20 && rects[0].height == 6
	assert rects[1].width == 20 && rects[1].height == 6
	assert rects[2].width == 20 && rects[2].height == 12
	s.layout(layout.Rect{ x: 0, y: 0, width: 40, height: 12 })
	mut total := 0
	for pane in s.panes {
		assert pane.cols > 0 && pane.rows > 0
		total += pane.cols * pane.rows
	}
	assert total == 40 * 12
}

fn test_active_pane_is_selected() {
	mut s := new_session(20, 5)
	s.split(split_vertical)
	assert s.active_pane().id == 2
	s.focus_prev()
	assert s.active_pane().id == 1
}

fn test_split_focused_pane() {
	mut s := new_session(40, 10)
	s.split(split_vertical)
	s.split(split_horizontal)
	assert s.active == 1
	assert s.split(split_vertical)
	assert s.panes.len == 4
	assert s.active == 1
	rects := s.rects(layout.Rect{ x: 0, y: 0, width: 40, height: 12 })
	assert rects.len == 4
}

fn test_split_fraction_changes_layout() {
	mut s := new_session(20, 5)
	s.split(split_vertical)
	assert s.set_fraction(0, 0.25)
	assert s.fraction(0) == 0.25
	assert s.rects(layout.Rect{ x: 0, y: 0, width: 40, height: 12 })[0].width == 10
	assert s.set_fraction(0, 4.0)
	assert s.fraction(0) == 0.95
}

fn test_layout_modes_cover_area() {
	mut s := new_session(40, 10)
	s.split(split_vertical)
	s.split(split_horizontal)
	area := layout.Rect{ x: 0, y: 0, width: 40, height: 12 }
	for mode in 0 .. 5 {
		s.layout_mode = mode
		rects := s.rects(area)
		assert rects.len == 3
		mut total := 0
		for r in rects {
			total += r.width * r.height
		}
		assert total == 40 * 12
	}
}

fn test_swap_active_switches_panes() {
	mut s := new_session(20, 5)
	s.split(split_vertical)
	first := s.active_pane().id
	s.swap_active(1)
	assert s.panes[0].id == first
	s.swap_active(-1)
	assert s.panes[1].id == first
}

fn test_session_snapshot_roundtrip() {
	mut s := new_session(20, 5)
	s.split(split_vertical)
	s.panes[1].title = 'shell'
	s.set_fraction(0, 0.3)
	mut restored := restore(snapshot(s))
	assert restored.panes.len == 2
	assert restored.panes[1].title == 'shell'
	assert restored.fraction(0) == 0.3
	assert restored.splits == s.splits
}

fn test_key_action() {
	assert key_action(termkit.KeyMsg{ key: 'b', modifiers: .ctrl }) == 'split_v'
	assert key_action(termkit.KeyMsg{ key: 'v', modifiers: .ctrl }) == 'split_h'
	assert key_action(termkit.KeyMsg{ key: 'n', modifiers: .ctrl }) == 'focus_next'
	assert key_action(termkit.KeyMsg{ key: 'p', modifiers: .ctrl }) == 'focus_prev'
	assert key_action(termkit.KeyMsg{ key: 'c', modifiers: .ctrl }) == 'close'
	assert key_action(termkit.KeyMsg{ key: 'q', modifiers: .ctrl }) == 'quit'
	assert key_action(termkit.KeyMsg{ key: 'b' }) == ''
}
