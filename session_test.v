module main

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
	assert s.active == 2
	s.focus_next()
	assert s.active == 0
	s.focus_prev()
	assert s.active == 2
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

fn test_key_action() {
	assert key_action(termkit.KeyMsg{ key: 'b', modifiers: .ctrl }) == 'split_v'
	assert key_action(termkit.KeyMsg{ key: 'v', modifiers: .ctrl }) == 'split_h'
	assert key_action(termkit.KeyMsg{ key: 'n', modifiers: .ctrl }) == 'focus_next'
	assert key_action(termkit.KeyMsg{ key: 'p', modifiers: .ctrl }) == 'focus_prev'
	assert key_action(termkit.KeyMsg{ key: 'c', modifiers: .ctrl }) == 'close'
	assert key_action(termkit.KeyMsg{ key: 'q', modifiers: .ctrl }) == 'quit'
	assert key_action(termkit.KeyMsg{ key: 'b' }) == ''
}
