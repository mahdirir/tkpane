module app

import termkit
import os
import tkpane.config

fn test_new_app_has_one_pane() {
	model := new_app(40, 10)
	assert model.session.panes.len == 1
	assert model.view().contains('pane 1')
	assert model.view().contains('ready')
}

fn test_app_split_and_close_via_keys() {
	mut model := new_app(40, 10)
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
	model.session.panes[0].screen.feed('hello world')
	assert model.view().contains('hello world')
}

fn test_app_view_shows_second_pane_content() {
	mut model := new_app(40, 10)
	model.update(termkit.KeyMsg{ key: 'b', modifiers: .ctrl })
	model.session.panes[1].screen.feed('hello pane two')
	assert model.view().contains('hello pane two')
}

fn test_app_window_size_updates_layout() {
	mut model := new_app(40, 10)
	model.update(termkit.WindowSizeMsg{ width: 30, height: 8 })
	assert model.width == 30
	assert model.height == 8
	assert model.session.panes[0].cols == 30
	assert model.session.panes[0].rows == 7
}

fn test_poll_does_not_crash_without_pty() {
	mut model := new_app(40, 10)
	model.update(PollMsg{ at: 0 })
	assert model.session.panes.len == 1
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
	mut model := new_app(40, 10)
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
	model.update(termkit.KeyMsg{ key: 't', modifiers: .ctrl })
	assert model.session.panes.len == 2
}

fn test_register_custom_action() {
	mut model := new_app(40, 10)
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
	model.bind_key('ctrl+g', 'reload')
	model.update(termkit.KeyMsg{ key: 'g', modifiers: .ctrl })
	assert model.status == 'config reloaded'
	assert model.cfg.behavior.status_format == 'reloaded:{status}'
	assert model.session.panes[0].screen.max_history == 12
}

fn test_search_finds_scrollback() {
	mut model := new_app(40, 10)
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
	model.update(termkit.KeyMsg{ key: 'z', modifiers: .ctrl })
	assert model.zoomed
	assert model.session.panes[0].cols == 40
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
	model.update(termkit.KeyMsg{ key: 'a', modifiers: .ctrl })
	assert model.prefix_active
	model.update(termkit.KeyMsg{ key: 's', utf8: 's' })
	assert !model.prefix_active
	assert model.session.panes.len == 2
}

fn test_mouse_wheel_scrolls() {
	mut model := new_app(40, 10)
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
	assert model.session.panes[0].command == '/bin/sh'
	model.update(termkit.KeyMsg{ key: 'b', modifiers: .ctrl })
	assert model.session.panes[1].command == '/bin/sh'
}
