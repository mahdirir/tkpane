module config

import os
import toml

// Keys maps key names to built-in action names. Any of them can be changed in
// config.toml; a binding may also be removed by setting it to an empty string.
pub struct Keys {
pub mut:
	split_vertical   string = 'ctrl+b'
	split_horizontal string = 'ctrl+v'
	focus_next       string = 'ctrl+n'
	focus_prev       string = 'ctrl+p'
	close_pane       string = 'ctrl+c'
	rename           string = 'ctrl+r'
	detach           string = 'ctrl+x'
	quit             string = 'ctrl+q'
	scroll_up        string = 'pgup'
	scroll_down      string = 'pgdown'
	scroll_home      string = 'home'
}

// Theme controls pane borders and the status bar. Values are SGR parameter
// strings, for example "36" or "1;31"; empty means the terminal default.
pub struct Theme {
pub mut:
	focused_border   string = '36'
	unfocused_border string
	status_fg        string
	status_bg        string
}

// Behavior holds runtime tunables.
pub struct Behavior {
pub mut:
	shell            string
	poll_ms          int    = 60
	scrollback_lines int    = 2000
	alt_screen       bool   = true
	mouse            bool   = true
	split_fraction   f32    = 0.5
	status_format    string = '{status}'
}

// Config is the whole configuration document. `bindings` adds or overrides
// key -> action mappings without changing the built-in Keys fields.
pub struct Config {
pub mut:
	keys     Keys
	theme    Theme
	behavior Behavior
	bindings map[string]string
}

// path returns the config file location. TKPANE_CONFIG overrides the default.
pub fn path() string {
	env := os.getenv('TKPANE_CONFIG')
	if env != '' {
		return env
	}
	return os.join_path(os.home_dir(), '.tkpane', 'config.toml')
}

// load reads the config file, falling back to defaults on any problem.
pub fn load() Config {
	p := path()
	if !os.exists(p) {
		return Config{}
	}
	text := os.read_file(p) or { return Config{} }
	cfg := toml.decode[Config](text) or { return Config{} }
	return cfg.validated()
}

// save writes a config document to the active path.
pub fn save(cfg Config) ! {
	p := path()
	dir := os.dir(p)
	if !os.is_dir(dir) {
		os.mkdir_all(dir) or { return err }
	}
	os.write_file(p, toml.encode(cfg)) or { return err }
}

// init_file writes the example config only when none exists.
pub fn init_file() !bool {
	p := path()
	if os.exists(p) {
		return false
	}
	dir := os.dir(p)
	if !os.is_dir(dir) {
		os.mkdir_all(dir) or { return err }
	}
	os.write_file(p, example()) or { return err }
	return true
}

// validated clamps values that would break the runtime.
pub fn (cfg Config) validated() Config {
	mut out := cfg
	if out.behavior.poll_ms < 10 {
		out.behavior.poll_ms = 10
	}
	if out.behavior.scrollback_lines < 0 {
		out.behavior.scrollback_lines = 0
	}
	if out.behavior.split_fraction < 0.05 {
		out.behavior.split_fraction = 0.05
	}
	if out.behavior.split_fraction > 0.95 {
		out.behavior.split_fraction = 0.95
	}
	if out.behavior.status_format == '' {
		out.behavior.status_format = '{status}'
	}
	return out
}

pub fn example() string {
	return [
		'# tkpane configuration'
		'# Copy to ~/.tkpane/config.toml or set TKPANE_CONFIG to another path.'
		''
		'[keys]'
		'split_vertical = "ctrl+b"'
		'split_horizontal = "ctrl+v"'
		'focus_next = "ctrl+n"'
		'focus_prev = "ctrl+p"'
		'close_pane = "ctrl+c"'
		'rename = "ctrl+r"'
		'detach = "ctrl+x"'
		'quit = "ctrl+q"'
		'scroll_up = "pgup"'
		'scroll_down = "pgdown"'
		'scroll_home = "home"'
		''
		'[theme]'
		'focused_border = "36"'
		'unfocused_border = ""'
		'status_fg = ""'
		'status_bg = ""'
		''
		'[behavior]'
		'shell = ""'
		'poll_ms = 60'
		'scrollback_lines = 2000'
		'alt_screen = true'
		'mouse = true'
		'split_fraction = 0.5'
		'status_format = "{status}"'
		''
		'# Extra key -> action bindings. Available actions: split_v, split_h,'
		'# focus_next, focus_prev, close, rename, detach, quit, scroll_up,'
		'# scroll_down, scroll_home.'
		'[bindings]'
		'# "ctrl+t" = "split_v"'
		'',
	].join('\n')
}
