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
