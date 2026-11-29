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
	// Unbound by default; bind it in [keys] or [bindings] to reload the file.
	reload    string
	search    string = 'ctrl+f'
	zoom      string = 'ctrl+z'
	layout    string = 'ctrl+l'
	swap_next string = 'alt+n'
	swap_prev string = 'alt+p'
	// Optional tmux-style prefix: first key enters prefix mode, second key is
	// looked up in [prefix_bindings].
	prefix string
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
	poll_ms          int = 60
	scrollback_lines int = 2000
	// Interpret the scrollback search query as a regex instead of a literal
	// substring. Invalid patterns fall back to a literal search while typing.
	search_regex   bool
	alt_screen     bool   = true
	mouse          bool   = true
	split_fraction f32    = 0.5
	status_format  string = '{status}'
	daemon_port    int    = 7331
}

// Config is the whole configuration document. `bindings` adds or overrides
// key -> action mappings without changing the built-in Keys fields.
pub struct Config {
pub mut:
	keys            Keys
	theme           Theme
	behavior        Behavior
	bindings        map[string]string
	prefix_bindings map[string]string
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

// check returns human-readable problems without changing anything.
pub fn check(cfg Config) []string {
	mut issues := []string{}
	if cfg.behavior.poll_ms < 10 {
		issues << 'behavior.poll_ms must be at least 10'
	}
	if cfg.behavior.scrollback_lines < 0 {
		issues << 'behavior.scrollback_lines cannot be negative'
	}
	if cfg.behavior.split_fraction < 0.05 || cfg.behavior.split_fraction > 0.95 {
		issues << 'behavior.split_fraction must be between 0.05 and 0.95'
	}
	if cfg.behavior.status_format == '' {
		issues << 'behavior.status_format is empty; {status} will be used'
	}
	mut seen := map[string]string{}
	add := fn (mut target map[string]string, key string, action string, mut issues []string) {
		if key == '' || action == '' {
			return
		}
		if existing := target[key] {
			if existing != action {
				issues << 'key ${key} is bound to both ${existing} and ${action}'
			}
		}
		target[key] = action
	}
	add(mut seen, cfg.keys.split_vertical, 'split_v', mut issues)
	add(mut seen, cfg.keys.split_horizontal, 'split_h', mut issues)
	add(mut seen, cfg.keys.focus_next, 'focus_next', mut issues)
	add(mut seen, cfg.keys.focus_prev, 'focus_prev', mut issues)
	add(mut seen, cfg.keys.close_pane, 'close', mut issues)
	add(mut seen, cfg.keys.rename, 'rename', mut issues)
	add(mut seen, cfg.keys.detach, 'detach', mut issues)
	add(mut seen, cfg.keys.quit, 'quit', mut issues)
	add(mut seen, cfg.keys.scroll_up, 'scroll_up', mut issues)
	add(mut seen, cfg.keys.scroll_down, 'scroll_down', mut issues)
	add(mut seen, cfg.keys.scroll_home, 'scroll_home', mut issues)
	add(mut seen, cfg.keys.reload, 'reload', mut issues)
	add(mut seen, cfg.keys.search, 'search', mut issues)
	add(mut seen, cfg.keys.zoom, 'zoom', mut issues)
	add(mut seen, cfg.keys.layout, 'layout', mut issues)
	add(mut seen, cfg.keys.swap_next, 'swap_next', mut issues)
	add(mut seen, cfg.keys.swap_prev, 'swap_prev', mut issues)
	add(mut seen, cfg.keys.prefix, 'prefix', mut issues)
	for key, action in cfg.bindings {
		if action == '' {
			issues << 'binding ${key} has an empty action'
		}
		add(mut seen, key, action, mut issues)
	}
	for key, action in cfg.prefix_bindings {
		if action == '' {
			issues << 'prefix binding ${key} has an empty action'
		}
	}
	if cfg.prefix_bindings.len > 0 && cfg.keys.prefix == '' {
		issues << 'prefix_bindings are set but keys.prefix is empty; chords cannot be entered'
	}
	return issues
}

// describe renders the effective configuration for `config show`.
pub fn describe(cfg Config) string {
	mut lines := [
		'config: ${path()}'
		'shell: ${cfg.behavior.shell}'
		'poll_ms: ${cfg.behavior.poll_ms}'
		'scrollback_lines: ${cfg.behavior.scrollback_lines}'
		'search_regex: ${cfg.behavior.search_regex}'
		'alt_screen: ${cfg.behavior.alt_screen}'
		'mouse: ${cfg.behavior.mouse}'
		'split_fraction: ${cfg.behavior.split_fraction}'
		'status_format: ${cfg.behavior.status_format}'
		'daemon_port: ${cfg.behavior.daemon_port}'
		'focused_border: ${cfg.theme.focused_border}'
		'unfocused_border: ${cfg.theme.unfocused_border}'
		'status_fg: ${cfg.theme.status_fg}'
		'status_bg: ${cfg.theme.status_bg}',
	]
	mut keys := cfg.bindings.clone()
	for key, action in key_actions(cfg) {
		keys[key] = action
	}
	mut names := keys.keys()
	names.sort()
	for name in names {
		if name != '' {
			lines << 'bind ${name} -> ${keys[name]}'
		}
	}
	return lines.join('\n')
}

fn key_actions(cfg Config) map[string]string {
	mut out := map[string]string{}
	out[cfg.keys.split_vertical] = 'split_v'
	out[cfg.keys.split_horizontal] = 'split_h'
	out[cfg.keys.focus_next] = 'focus_next'
	out[cfg.keys.focus_prev] = 'focus_prev'
	out[cfg.keys.close_pane] = 'close'
	out[cfg.keys.rename] = 'rename'
	out[cfg.keys.detach] = 'detach'
	out[cfg.keys.quit] = 'quit'
	out[cfg.keys.scroll_up] = 'scroll_up'
	out[cfg.keys.scroll_down] = 'scroll_down'
	out[cfg.keys.scroll_home] = 'scroll_home'
	if cfg.keys.reload != '' {
		out[cfg.keys.reload] = 'reload'
	}
	out[cfg.keys.search] = 'search'
	out[cfg.keys.zoom] = 'zoom'
	out[cfg.keys.layout] = 'layout'
	out[cfg.keys.swap_next] = 'swap_next'
	out[cfg.keys.swap_prev] = 'swap_prev'
	if cfg.keys.prefix != '' {
		out[cfg.keys.prefix] = 'prefix'
	}
	for key, action in cfg.prefix_bindings {
		out['prefix ${key}'] = action
	}
	return out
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
		'reload = ""'
		'search = "ctrl+f"'
		'zoom = "ctrl+z"'
		'layout = "ctrl+l"'
		'swap_next = "alt+n"'
		'swap_prev = "alt+p"'
		'prefix = ""'
		'# Uncomment to enable tmux-style chords (prefix, then a prefix binding):'
		'# prefix = "ctrl+a"'
		''
		'[theme]'
		'focused_border = "36"'
		'unfocused_border = ""'
		'status_fg = ""'
		'status_bg = ""'
		''
		'[behavior]'
		'shell = ""'
		'# NOTE: poll_ms changes require a restart; termkit timers cannot be cancelled.'
		'poll_ms = 60'
		'scrollback_lines = 2000'
		'# Interpret the scrollback search query as a regex (invalid patterns are literal).'
		'search_regex = false'
		'alt_screen = true'
		'mouse = true'
		'split_fraction = 0.5'
		'status_format = "{status}"'
		'daemon_port = 7331'
		''
		'# Extra key -> action bindings. Available actions: split_v, split_h,'
		'# focus_next, focus_prev, close, rename, detach, quit, scroll_up,'
		'# scroll_down, scroll_home.'
		'[bindings]'
		'# "ctrl+t" = "split_v"'
		''
		'# Optional prefix chords: set keys.prefix above, then press prefix + key.'
		'[prefix_bindings]'
		'# "s" = "split_v"    # e.g. ctrl+a, then s when prefix = "ctrl+a"'
		'# "n" = "focus_next"'
		'',
	].join('\n')
}
