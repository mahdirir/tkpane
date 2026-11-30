module app

import termkit
import os
import tkpane.config
import tkpane.session

// close_app_ptys stops every ConPTY child so tests do not leave processes
// holding the test runner's output pipe open after the test binary exits.
fn close_app_ptys(mut model App) {
	for i in 0 .. model.session.panes.len {
		model.session.panes[i].pty.close()
	}
}

fn test_new_app_has_one_pane() {
	mut model := new_app(40, 10)
	defer {
		close_app_ptys(mut model)
	}
	assert model.session.panes.len == 1
	assert model.view().contains('pane 1')
	assert model.view().contains('ready')
}

fn test_app_split_and_close_via_keys() {
	mut model := new_app(40, 10)
	defer {
		close_app_ptys(mut model)
	}
	model.update(termkit.KeyMsg{ key: 'b', modifiers: .ctrl })
	assert model.session.panes.len == 2
	model.update(termkit.KeyMsg{ key: 'n', modifiers: .ctrl })
	// Splitting selects the new pane, so next focus wraps back to the first.
	assert model.session.active == 0
	model.update(termkit.KeyMsg{ key: 'c', modifiers: .ctrl })
	assert model.session.panes.len == 1
}

fn test_app_rename() {
	mut model := new_app(40, 10)
	defer {
		close_app_ptys(mut model)
	}
	model.update(termkit.KeyMsg{ key: 'r', modifiers: .ctrl })
	assert model.renaming
	model.update(termkit.KeyMsg{ key: 's', utf8: 's' })
	model.update(termkit.KeyMsg{ key: 'h', utf8: 'h' })
	model.update(termkit.KeyMsg{ key: termkit.key_enter })
	assert !model.renaming
	assert model.session.panes[0].title == 'sh'
	assert model.view().contains('sh')
}

fn test_app_view_shows_screen_content() {
	mut model := new_app(40, 10)
	defer {
		close_app_ptys(mut model)
	}
	model.session.panes[0].screen.feed('hello world')
	assert model.view().contains('hello world')
}

fn test_focused_pane_draws_cursor() {
	mut model := new_app(40, 10)
	model.session.panes[0].screen.feed('abc')
	assert model.view().contains('\x1b[7m')
	model.session.panes[0].screen.cursor_visible = false
	assert !model.view().contains('\x1b[7m')
}

fn test_view_shows_scrollbar_and_position() {
	mut model := new_app(40, 10)
	for _ in 0 .. 12 {
		model.session.panes[0].screen.feed('line\r\n')
	}
	assert model.view().contains('█')
	model.session.panes[0].screen.scroll_up(3)
	view := model.view()
	assert view.contains('█')
	assert view.contains('scroll 1:3')
}

fn test_cursor_blinks_via_poll() {
	mut model := new_app(40, 10)
	model.poll_ms = 500
	model.poll()
	assert !model.cursor_blink
	model.poll()
	assert model.cursor_blink
}

fn test_app_view_shows_second_pane_content() {
	mut model := new_app(40, 10)
	defer {
		close_app_ptys(mut model)
	}
	model.update(termkit.KeyMsg{ key: 'b', modifiers: .ctrl })
	model.session.panes[1].screen.feed('hello pane two')
	assert model.view().contains('hello pane two')
}

fn test_app_window_size_updates_layout() {
	mut model := new_app(40, 10)
	defer {
		close_app_ptys(mut model)
	}
	model.update(termkit.WindowSizeMsg{ width: 30, height: 8 })
	assert model.width == 30
	assert model.height == 8
	assert model.session.panes[0].cols == 27
	assert model.session.panes[0].rows == 5
}

fn test_poll_does_not_crash_without_pty() {
	mut model := new_app(40, 10)
	defer {
		close_app_ptys(mut model)
	}
	model.update(PollMsg{ at: 0 })
	assert model.session.panes.len == 1
}

fn test_release_keys_are_ignored() {
	mut model := new_app(40, 10)
	model.update(termkit.KeyMsg{ key: 'b', modifiers: .ctrl, kind: .release })
	assert model.session.panes.len == 1
	model.update(termkit.KeyMsg{ key: 'n', modifiers: .ctrl, kind: .release })
	assert model.session.active == 0
}

fn test_key_bytes_handles_line_burst() {
	msg := termkit.KeyMsg{ key: 'e', utf8: 'echo hi\n' }
	assert key_bytes(msg) == 'echo hi' + enter_bytes()
}

fn test_key_bytes_special_keys() {
	assert key_bytes(termkit.KeyMsg{ key: 'x', utf8: 'x' }) == 'x'
	assert key_bytes(termkit.KeyMsg{ key: termkit.key_enter, utf8: '\r' }) == enter_bytes()
	assert key_bytes(termkit.KeyMsg{ key: termkit.key_up, utf8: '\x1b[A' }) == '\x1b[A'
	assert key_bytes(termkit.KeyMsg{ key: 'q', modifiers: .ctrl, utf8: '\x11' }) == '\x11'
}

fn test_app_accepts_paste_msg() {
	mut model := new_app(40, 10)
	defer {
		close_app_ptys(mut model)
	}
	model.update(termkit.PasteMsg{ text: 'hello' })
	assert model.session.panes.len == 1
}

fn test_styled_chars_keeps_colors_per_cell() {
	cells := styled_chars('\x1b[31mab\x1b[0m')
	assert cells.len == 2
	assert cells[0] == '\x1b[31ma'
	assert cells[1] == 'b'
}

fn test_app_scrollback_keys() {
	mut model := new_app(40, 10)
	defer {
		close_app_ptys(mut model)
	}
	for _ in 0 .. 12 {
		model.session.panes[0].screen.feed('line\r\n')
	}
	assert model.session.panes[0].screen.history_len() > 0
	model.update(termkit.KeyMsg{ key: termkit.key_page_up })
	assert model.session.panes[0].screen.scrolled() > 0
	model.update(termkit.KeyMsg{ key: termkit.key_home })
	assert model.session.panes[0].screen.scrolled() == 0
}

fn test_app_mouse_resizes_split() {
	mut model := new_app(80, 24)
	defer {
		close_app_ptys(mut model)
	}
	model.update(termkit.KeyMsg{ key: 'b', modifiers: .ctrl })
	assert model.session.splits.len == 1
	model.update(termkit.MouseMsg{ x: 39, y: 2, button: .left, action: .down })
	assert model.drag_split == 0
	model.update(termkit.MouseMsg{ x: 20, y: 2, button: .left, action: .drag })
	assert model.session.fraction(0) < 0.5
	model.update(termkit.MouseMsg{ action: .up })
	assert model.drag_split == -1
}

fn test_config_binding_splits_pane() {
	mut cfg := config.Config{}
	cfg.bindings = {
		'ctrl+t': 'split_v'
	}
	mut model := new_app_with_config(40, 10, cfg)
	defer {
		close_app_ptys(mut model)
	}
	model.update(termkit.KeyMsg{ key: 't', modifiers: .ctrl })
	assert model.session.panes.len == 2
}

fn test_register_custom_action() {
	mut model := new_app(40, 10)
	defer {
		close_app_ptys(mut model)
	}
	model.register_action('custom', fn (mut target App) ?termkit.Cmd {
		target.status = 'custom action'
		return none
	})
	model.bind_key('ctrl+g', 'custom')
	model.update(termkit.KeyMsg{ key: 'g', modifiers: .ctrl })
	assert model.status == 'custom action'
}

fn test_status_format_uses_config() {
	mut cfg := config.Config{}
	cfg.behavior.status_format = '[{pane}/{panes}] {status}'
	assert format_status(cfg, 'ready', 1, 2) == '[1/2] ready'
}

fn test_reload_action_reads_config() {
	old := os.getenv('TKPANE_CONFIG')
	target := os.join_path(os.vtmp_dir(), 'tkpane-reload-test.toml')
	os.write_file(target, '[behavior]\nstatus_format = "reloaded:{status}"\nscrollback_lines = 12\n') or {
		assert false, err.msg()
		return
	}
	defer {
		if old == '' {
			os.unsetenv('TKPANE_CONFIG')
		} else {
			os.setenv('TKPANE_CONFIG', old, true)
		}
	}
	os.setenv('TKPANE_CONFIG', target, true)
	mut model := new_app(40, 10)
	defer {
		close_app_ptys(mut model)
	}
	model.bind_key('ctrl+g', 'reload')
	model.update(termkit.KeyMsg{ key: 'g', modifiers: .ctrl })
	assert model.status == 'config reloaded'
	assert model.cfg.behavior.status_format == 'reloaded:{status}'
	assert model.session.panes[0].screen.max_history == 12
}

fn test_search_finds_scrollback() {
	mut model := new_app(40, 10)
	defer {
		close_app_ptys(mut model)
	}
	for _ in 0 .. 12 {
		model.session.panes[0].screen.feed('needle line\r\n')
	}
	model.update(termkit.KeyMsg{ key: 'f', modifiers: .ctrl })
	assert model.searching
	for c in 'needle' {
		model.update(termkit.KeyMsg{ key: c.ascii_str(), utf8: c.ascii_str() })
	}
	assert model.search_matches > 0
	assert model.status.contains('needle')
	model.update(termkit.KeyMsg{ key: termkit.key_esc })
	assert !model.searching
}

fn test_zoom_and_layout_actions() {
	mut model := new_app(40, 10)
	defer {
		close_app_ptys(mut model)
	}
	model.update(termkit.KeyMsg{ key: 'z', modifiers: .ctrl })
	assert model.zoomed
	assert model.session.panes[0].cols == 37
	model.update(termkit.KeyMsg{ key: 'z', modifiers: .ctrl })
	assert !model.zoomed
	model.update(termkit.KeyMsg{ key: 'l', modifiers: .ctrl })
	assert model.session.layout_mode == 1
}

fn test_prefix_chord() {
	mut cfg := config.Config{}
	cfg.keys.prefix = 'ctrl+a'
	cfg.prefix_bindings = {
		's': 'split_v'
	}
	mut model := new_app_with_config(40, 10, cfg)
	defer {
		close_app_ptys(mut model)
	}
	model.update(termkit.KeyMsg{ key: 'a', modifiers: .ctrl })
	assert model.prefix_active
	model.update(termkit.KeyMsg{ key: 's', utf8: 's' })
	assert !model.prefix_active
	assert model.session.panes.len == 2
}

fn test_click_focuses_pane() {
	mut model := new_app(80, 24)
	defer {
		close_app_ptys(mut model)
	}
	model.update(termkit.KeyMsg{ key: 'b', modifiers: .ctrl })
	assert model.session.active == 1
	model.update(termkit.MouseMsg{ x: 5, y: 5, button: .left, action: .down })
	assert model.session.active == 0
}

fn test_mouse_forwarding_when_app_enables_it() {
	mut model := new_app(80, 24)
	defer {
		close_app_ptys(mut model)
	}
	model.session.panes[0].screen.mouse_reporting = true
	model.update(termkit.MouseMsg{ x: 5, y: 5, button: .left, action: .down })
	assert model.mouse_forward
	model.update(termkit.MouseMsg{ x: 6, y: 5, button: .left, action: .up })
	assert !model.mouse_forward
}

fn test_mouse_wheel_scrolls() {
	mut model := new_app(40, 10)
	defer {
		close_app_ptys(mut model)
	}
	for _ in 0 .. 12 {
		model.session.panes[0].screen.feed('line\r\n')
	}
	model.update(termkit.MouseMsg{ action: .scroll, scroll: .up })
	assert model.session.panes[0].screen.scrolled() > 0
	model.update(termkit.MouseMsg{ action: .scroll, scroll: .down })
	assert model.session.panes[0].screen.scrolled() == 0
}

fn test_shell_from_config() {
	mut cfg := config.Config{}
	cfg.behavior.shell = '/bin/sh'
	mut model := new_app_with_config(40, 10, cfg)
	defer {
		close_app_ptys(mut model)
	}
	assert model.session.panes[0].command == '/bin/sh'
	model.update(termkit.KeyMsg{ key: 'b', modifiers: .ctrl })
	assert model.session.panes[1].command == '/bin/sh'
}

fn test_regex_search_matches_scrollback() {
	mut cfg := config.Config{}
	cfg.behavior.search_regex = true
	mut model := new_app_with_config(40, 10, cfg)
	defer {
		close_app_ptys(mut model)
	}
	model.session.panes[0].screen.feed('needle 42\r\n')
	model.session.panes[0].screen.feed('needle xx\r\n')
	model.update(termkit.KeyMsg{ key: 'f', modifiers: .ctrl })
	for c in 'needle [0-9]+' {
		model.update(termkit.KeyMsg{ key: c.ascii_str(), utf8: c.ascii_str() })
	}
	assert model.search_matches == 1
	assert model.status.contains('needle [0-9]+')
	model.update(termkit.KeyMsg{ key: termkit.key_esc })
}

fn test_regex_search_invalid_pattern_falls_back_to_literal() {
	mut cfg := config.Config{}
	cfg.behavior.search_regex = true
	mut model := new_app_with_config(40, 10, cfg)
	defer {
		close_app_ptys(mut model)
	}
	model.session.panes[0].screen.feed('literal [ bracket\r\n')
	model.update(termkit.KeyMsg{ key: 'f', modifiers: .ctrl })
	model.update(termkit.KeyMsg{ key: '[', utf8: '[' })
	assert model.search_matches > 0
	assert model.status.contains('(1/1)')
}

fn test_search_is_literal_when_regex_disabled() {
	mut model := new_app(40, 10)
	defer {
		close_app_ptys(mut model)
	}
	model.session.panes[0].screen.feed('a.c\r\n')
	model.session.panes[0].screen.feed('abc\r\n')
	model.update(termkit.KeyMsg{ key: 'f', modifiers: .ctrl })
	for c in 'a.c' {
		model.update(termkit.KeyMsg{ key: c.ascii_str(), utf8: c.ascii_str() })
	}
	assert model.search_matches == 1
}

fn test_search_line_matches_helpers() {
	pattern := 'needle [0-9]+'
	re := compile_search_regex(pattern) or {
		assert false
		return
	}
	assert search_line_matches('needle 42', pattern, re, true)
	assert !search_line_matches('needle xx', pattern, re, true)
	assert search_line_matches('a.c', 'a.c', re, false)
	assert !search_line_matches('abc', 'a.c', re, false)
}

fn test_mouse_resizes_preset_main_v() {
	mut model := new_app(80, 24)
	defer {
		close_app_ptys(mut model)
	}
	model.update(termkit.KeyMsg{ key: 'b', modifiers: .ctrl })
	model.session.layout_mode = session.layout_main_v
	model.relayout()
	assert model.session.panes[0].cols == 37
	model.update(termkit.MouseMsg{ x: 39, y: 2, button: .left, action: .down })
	assert model.drag_preset
	assert model.drag_split == -1
	model.update(termkit.MouseMsg{ x: 20, y: 2, button: .left, action: .drag })
	assert model.session.default_fraction < 0.5
	assert model.session.panes[0].cols < 37
	model.update(termkit.MouseMsg{ action: .up })
	assert !model.drag_preset
	assert model.status == 'resized'
}

fn test_mouse_resizes_preset_main_h() {
	mut model := new_app(80, 24)
	defer {
		close_app_ptys(mut model)
	}
	model.update(termkit.KeyMsg{ key: 'b', modifiers: .ctrl })
	model.session.layout_mode = session.layout_main_h
	model.relayout()
	assert model.session.panes[0].rows == 9
	model.update(termkit.MouseMsg{ x: 3, y: 10, button: .left, action: .down })
	assert model.drag_preset
	model.update(termkit.MouseMsg{ x: 3, y: 4, button: .left, action: .drag })
	assert model.session.default_fraction < 0.5
	assert model.session.panes[0].rows < 9
	model.update(termkit.MouseMsg{ action: .up })
	assert !model.drag_preset
}

fn test_even_layouts_have_no_preset_divider() {
	mut model := new_app(80, 24)
	defer {
		close_app_ptys(mut model)
	}
	model.update(termkit.KeyMsg{ key: 'b', modifiers: .ctrl })
	for mode in [session.layout_even_h, session.layout_even_v] {
		model.session.layout_mode = mode
		model.relayout()
		model.update(termkit.MouseMsg{ x: 20, y: 11, button: .left, action: .down })
		assert !model.drag_preset
		assert model.drag_split == -1
		model.update(termkit.MouseMsg{ x: 10, y: 4, button: .left, action: .drag })
		assert model.session.default_fraction == 0.5
		model.update(termkit.MouseMsg{ action: .up })
	}
}

fn test_prefix_bindings_resolve_from_config() {
	mut cfg := config.Config{}
	cfg.keys.prefix = 'ctrl+a'
	cfg.prefix_bindings = {
		's': 'split_v'
		'n': 'focus_next'
	}
	mut model := new_app_with_config(40, 10, cfg)
	defer {
		close_app_ptys(mut model)
	}
	model.update(termkit.KeyMsg{ key: 'a', modifiers: .ctrl })
	assert model.prefix_active
	model.update(termkit.KeyMsg{ key: 's', utf8: 's' })
	assert !model.prefix_active
	assert model.session.panes.len == 2
	model.update(termkit.KeyMsg{ key: 'a', modifiers: .ctrl })
	model.update(termkit.KeyMsg{ key: 'n', utf8: 'n' })
	assert model.session.active == 0
}
