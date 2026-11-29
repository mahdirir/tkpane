module main

import termkit

fn test_new_app_has_one_pane() {
	app := new_app(40, 10)
	assert app.session.panes.len == 1
	assert app.view().contains('pane 1')
	assert app.view().contains('ready')
}

fn test_app_split_and_close_via_keys() {
	mut app := new_app(40, 10)
	app.update(termkit.KeyMsg{ key: 'b', modifiers: .ctrl })
	assert app.session.panes.len == 2
	app.update(termkit.KeyMsg{ key: 'n', modifiers: .ctrl })
	// Splitting selects the new pane, so next focus wraps back to the first.
	assert app.session.active == 0
	app.update(termkit.KeyMsg{ key: 'c', modifiers: .ctrl })
	assert app.session.panes.len == 1
}

fn test_app_rename() {
	mut app := new_app(40, 10)
	app.update(termkit.KeyMsg{ key: 'r', modifiers: .ctrl })
	assert app.renaming
	app.update(termkit.KeyMsg{ key: 's', utf8: 's' })
	app.update(termkit.KeyMsg{ key: 'h', utf8: 'h' })
	app.update(termkit.KeyMsg{ key: termkit.key_enter })
	assert !app.renaming
	assert app.session.panes[0].title == 'sh'
	assert app.view().contains('sh')
}

fn test_app_view_shows_screen_content() {
	mut app := new_app(40, 10)
	app.session.panes[0].screen.feed('hello world')
	assert app.view().contains('hello world')
}

fn test_app_view_shows_second_pane_content() {
	mut app := new_app(40, 10)
	app.update(termkit.KeyMsg{ key: 'b', modifiers: .ctrl })
	app.session.panes[1].screen.feed('hello pane two')
	assert app.view().contains('hello pane two')
}

fn test_app_window_size_updates_layout() {
	mut app := new_app(40, 10)
	app.update(termkit.WindowSizeMsg{ width: 30, height: 8 })
	assert app.width == 30
	assert app.height == 8
	assert app.session.panes[0].cols == 30
	assert app.session.panes[0].rows == 7
}

fn test_poll_does_not_crash_without_pty() {
	mut app := new_app(40, 10)
	app.update(PollMsg{ at: 0 })
	assert app.session.panes.len == 1
}

fn test_key_bytes_handles_line_burst() {
	msg := termkit.KeyMsg{ key: 'e', utf8: 'echo hi\n' }
	assert key_bytes(msg) == 'echo hi\n'
}

fn test_key_bytes_special_keys() {
	assert key_bytes(termkit.KeyMsg{ key: 'x', utf8: 'x' }) == 'x'
	assert key_bytes(termkit.KeyMsg{ key: termkit.key_enter, utf8: '\r' }) == '\n'
	assert key_bytes(termkit.KeyMsg{ key: termkit.key_up, utf8: '\x1b[A' }) == '\x1b[A'
	assert key_bytes(termkit.KeyMsg{ key: 'q', modifiers: .ctrl, utf8: '\x11' }) == '\x11'
}

fn test_app_accepts_paste_msg() {
	mut app := new_app(40, 10)
	app.update(termkit.PasteMsg{ text: 'hello' })
	assert app.session.panes.len == 1
}

fn test_styled_chars_keeps_colors_per_cell() {
	cells := styled_chars('\x1b[31mab\x1b[0m')
	assert cells.len == 2
	assert cells[0] == '\x1b[31ma'
	assert cells[1] == 'b'
}

fn test_app_scrollback_keys() {
	mut app := new_app(40, 10)
	for _ in 0 .. 12 {
		app.session.panes[0].screen.feed('line\r\n')
	}
	assert app.session.panes[0].screen.history.len > 0
	app.update(termkit.KeyMsg{ key: termkit.key_page_up })
	assert app.session.panes[0].screen.scrolled() > 0
	app.update(termkit.KeyMsg{ key: termkit.key_home })
	assert app.session.panes[0].screen.scrolled() == 0
}

fn test_app_mouse_resizes_split() {
	mut app := new_app(80, 24)
	app.update(termkit.KeyMsg{ key: 'b', modifiers: .ctrl })
	assert app.session.splits.len == 1
	app.update(termkit.MouseMsg{ x: 39, y: 2, button: .left, action: .down })
	assert app.drag_split == 0
	app.update(termkit.MouseMsg{ x: 20, y: 2, button: .left, action: .drag })
	assert app.session.fraction(0) < 0.5
	app.update(termkit.MouseMsg{ action: .up })
	assert app.drag_split == -1
}
