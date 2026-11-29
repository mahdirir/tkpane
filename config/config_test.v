module config

import os
import toml

fn test_defaults() {
	cfg := Config{}
	assert cfg.keys.quit == 'ctrl+q'
	assert cfg.keys.split_vertical == 'ctrl+b'
	assert cfg.theme.focused_border == '36'
	assert cfg.behavior.poll_ms == 60
	assert cfg.behavior.scrollback_lines == 2000
	assert cfg.behavior.mouse
	assert !cfg.behavior.search_regex
	assert cfg.keys.prefix == ''
}

fn test_decode_custom_config() {
	lines := [
		'[keys]'
		'quit = "ctrl+k"'
		'split_vertical = "ctrl+s"'
		'[theme]'
		'focused_border = "31"'
		'status_fg = "32"'
		'[behavior]'
		'poll_ms = 25'
		'scrollback_lines = 100'
		'mouse = false'
		'split_fraction = 0.3'
		'status_format = "[{pane}] {status}"'
		'[bindings]'
		'"ctrl+t" = "split_v"',
	]
	text := lines.join('\n') + '\n'
	cfg := toml.decode[Config](text) or {
		assert false, err.msg()
		return
	}
	assert cfg.keys.quit == 'ctrl+k'
	assert cfg.keys.split_vertical == 'ctrl+s'
	assert cfg.theme.focused_border == '31'
	assert cfg.behavior.poll_ms == 25
	assert cfg.behavior.scrollback_lines == 100
	assert !cfg.behavior.mouse
	assert cfg.bindings['ctrl+t'] == 'split_v'
}

fn test_validation_clamps_values() {
	mut cfg := Config{}
	cfg.behavior.poll_ms = 1
	cfg.behavior.split_fraction = 4
	cfg.behavior.status_format = ''
	out := cfg.validated()
	assert out.behavior.poll_ms == 10
	assert out.behavior.split_fraction == 0.95
	assert out.behavior.status_format == '{status}'
}

fn test_check_detects_conflicts() {
	mut cfg := Config{}
	cfg.keys.quit = 'ctrl+q'
	cfg.bindings = {
		'ctrl+q': 'split_v'
	}
	issues := check(cfg)
	assert issues.len == 1
	assert issues[0].contains('ctrl+q')
}

fn test_check_accepts_defaults() {
	assert check(Config{}).len == 0
}

fn test_describe_lists_bindings() {
	mut cfg := Config{}
	cfg.bindings = {
		'ctrl+t': 'split_v'
	}
	text := describe(cfg)
	assert text.contains('bind ctrl+q -> quit')
	assert text.contains('bind ctrl+t -> split_v')
	assert text.contains('poll_ms: 60')
}

fn test_path_override() {
	old := os.getenv('TKPANE_CONFIG')
	defer {
		if old == '' {
			os.unsetenv('TKPANE_CONFIG')
		} else {
			os.setenv('TKPANE_CONFIG', old, true)
		}
	}
	os.setenv('TKPANE_CONFIG', '/tmp/tkpane-config-test.toml', true)
	assert path() == '/tmp/tkpane-config-test.toml'
}

fn test_init_file_writes_example() {
	old := os.getenv('TKPANE_CONFIG')
	target := os.join_path(os.vtmp_dir(), 'tkpane-config-example.toml')
	if os.exists(target) {
		os.rm(target) or {}
	}
	defer {
		if old == '' {
			os.unsetenv('TKPANE_CONFIG')
		} else {
			os.setenv('TKPANE_CONFIG', old, true)
		}
	}
	os.setenv('TKPANE_CONFIG', target, true)
	created := init_file() or { false }
	assert created
	assert os.exists(target)
	text := os.read_file(target) or { '' }
	assert text.contains('[keys]') && text.contains('[behavior]')
}

fn test_decode_search_regex() {
	lines := [
		'[behavior]'
		'poll_ms = 30'
		'search_regex = true',
	]
	cfg := toml.decode[Config](lines.join('\n') + '\n') or {
		assert false, err.msg()
		return
	}
	assert cfg.behavior.search_regex
	assert cfg.behavior.poll_ms == 30
}

fn test_example_documents_regex_and_prefix() {
	text := example()
	assert text.contains('search_regex = false')
	assert text.contains('prefix = ""')
	assert text.contains('# prefix = "ctrl+a"')
	assert text.contains('# "s" = "split_v"')
	assert text.contains('termkit timers cannot be cancelled')
}

fn test_describe_reports_search_regex() {
	mut cfg := Config{}
	cfg.behavior.search_regex = true
	text := describe(cfg)
	assert text.contains('search_regex: true')
}

fn test_check_validates_prefix_bindings() {
	mut cfg := Config{}
	cfg.keys.prefix = 'ctrl+a'
	cfg.prefix_bindings = {
		's': ''
	}
	issues := check(cfg)
	assert issues.len == 1
	assert issues[0].contains('prefix binding s')

	mut no_prefix := Config{}
	no_prefix.prefix_bindings = {
		's': 'split_v'
	}
	issues2 := check(no_prefix)
	assert issues2.len == 1
	assert issues2[0].contains('keys.prefix is empty')
}
