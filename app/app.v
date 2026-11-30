module app

import termkit
import termkit.layout
import time
import regex
import tkpane.config
import tkpane.persist
import tkpane.session

// PollMsg drives non-blocking PTY reads from the frame loop.
pub struct PollMsg {
pub:
	at i64
}

fn poll_msg(at i64) termkit.Msg {
	return PollMsg{ at: at }
}

// ActionFn is an extension point: install one with register_action and bind a
// key to its name, either from config.toml or at runtime.
pub type ActionFn = fn (mut App) ?termkit.Cmd

// App is the MVU model for the multiplexer.
pub struct App {
pub mut:
	session        session.Session
	cfg            config.Config
	bindings       map[string]string
	actions        map[string]ActionFn
	width          int = 80
	height         int = 24
	status         string
	renaming       bool
	rename_buf     string
	drag_split     int = -1
	drag_preset    bool
	cursor_blink   bool = true
	blink_ticks    int
	mouse_forward  bool
	poll_ms        int = 60
	zoomed         bool
	searching      bool
	search_buf     string
	search_matches int
	search_index   int
	prefix_active  bool
}

// new_app creates an model with one pane using the active config file.
pub fn new_app(width int, height int) App {
	return new_app_with_config(width, height, config.load())
}

// new_app_with_config creates an model from an explicit configuration.
pub fn new_app_with_config(width int, height int, cfg config.Config) App {
	settings := cfg.validated()
	mut model := App{
		session: session.new_session(if width > 0 { width } else { 80 }, if height > 2 {
			height - 1
		} else {
			1
		})
		cfg:     settings
		poll_ms: settings.behavior.poll_ms
		width:   if width > 0 { width } else { 80 }
		height:  if height > 0 { height } else { 24 }
	}
	model.bindings = builtin_bindings(settings)
	model.actions = builtin_actions()
	model.session.default_fraction = settings.behavior.split_fraction
	model.apply_pane_defaults()
	model.relayout()
	model.status = 'ready'
	return model
}

// new_app_from_saved attaches a previously detached session.
pub fn new_app_from_saved(width int, height int, cfg config.Config, saved session.SavedSession) App {
	mut model := new_app_with_config(width, height, cfg)
	model.session = session.restore(saved)
	model.apply_pane_defaults()
	model.relayout()
	model.status = 'attached'
	return model
}

fn builtin_bindings(cfg config.Config) map[string]string {
	mut m := map[string]string{}
	if cfg.keys.split_vertical != '' {
		m[cfg.keys.split_vertical] = 'split_v'
	}
	if cfg.keys.split_horizontal != '' {
		m[cfg.keys.split_horizontal] = 'split_h'
	}
	if cfg.keys.focus_next != '' {
		m[cfg.keys.focus_next] = 'focus_next'
	}
	if cfg.keys.focus_prev != '' {
		m[cfg.keys.focus_prev] = 'focus_prev'
	}
	if cfg.keys.close_pane != '' {
		m[cfg.keys.close_pane] = 'close'
	}
	if cfg.keys.rename != '' {
		m[cfg.keys.rename] = 'rename'
	}
	if cfg.keys.detach != '' {
		m[cfg.keys.detach] = 'detach'
	}
	if cfg.keys.quit != '' {
		m[cfg.keys.quit] = 'quit'
	}
	if cfg.keys.scroll_up != '' {
		m[cfg.keys.scroll_up] = 'scroll_up'
	}
	if cfg.keys.scroll_down != '' {
		m[cfg.keys.scroll_down] = 'scroll_down'
	}
	if cfg.keys.scroll_home != '' {
		m[cfg.keys.scroll_home] = 'scroll_home'
	}
	if cfg.keys.reload != '' {
		m[cfg.keys.reload] = 'reload'
	}
	m[cfg.keys.search] = 'search'
	m[cfg.keys.zoom] = 'zoom'
	m[cfg.keys.layout] = 'layout'
	m[cfg.keys.swap_next] = 'swap_next'
	m[cfg.keys.swap_prev] = 'swap_prev'
	if cfg.keys.prefix != '' {
		m[cfg.keys.prefix] = 'prefix'
	}
	for key, action in cfg.bindings {
		m[key] = action
	}
	for key, action in cfg.prefix_bindings {
		m['prefix ${key}'] = action
	}
	return m
}

fn builtin_actions() map[string]ActionFn {
	mut m := map[string]ActionFn{}
	m['split_v'] = split_v_action
	m['split_h'] = split_h_action
	m['focus_next'] = focus_next_action
	m['focus_prev'] = focus_prev_action
	m['close'] = close_action
	m['rename'] = rename_action
	m['detach'] = detach_action
	m['quit'] = quit_action
	m['scroll_up'] = scroll_up_action
	m['scroll_down'] = scroll_down_action
	m['scroll_home'] = scroll_home_action
	m['reload'] = reload_action
	m['search'] = search_action
	m['zoom'] = zoom_action
	m['layout'] = layout_action
	m['swap_next'] = swap_next_action
	m['swap_prev'] = swap_prev_action
	m['prefix'] = prefix_action
	return m
}

fn split_v_action(mut model App) ?termkit.Cmd {
	model.split_current(session.split_vertical)
	return none
}

fn split_h_action(mut model App) ?termkit.Cmd {
	model.split_current(session.split_horizontal)
	return none
}

fn focus_next_action(mut model App) ?termkit.Cmd {
	model.session.focus_next()
	model.status = 'focused ${model.session.active + 1}/${model.session.panes.len}'
	return none
}

fn focus_prev_action(mut model App) ?termkit.Cmd {
	model.session.focus_prev()
	model.status = 'focused ${model.session.active + 1}/${model.session.panes.len}'
	return none
}

fn close_action(mut model App) ?termkit.Cmd {
	model.close_active()
	return none
}

fn rename_action(mut model App) ?termkit.Cmd {
	model.rename_active()
	return none
}

fn detach_action(mut model App) ?termkit.Cmd {
	model.detach()
	return termkit.quit()
}

fn quit_action(model &App) ?termkit.Cmd {
	_ = model
	persist.remove()
	return termkit.quit()
}

fn scroll_up_action(mut model App) ?termkit.Cmd {
	if model.session.panes.len > 0 {
		model.session.panes[model.session.active].screen.scroll_up(5)
		model.status = 'scrollback ${model.session.panes[model.session.active].screen.scrolled()}'
	}
	return none
}

fn scroll_down_action(mut model App) ?termkit.Cmd {
	if model.session.panes.len > 0 {
		model.session.panes[model.session.active].screen.scroll_down(5)
		model.status = 'scrollback ${model.session.panes[model.session.active].screen.scrolled()}'
	}
	return none
}

fn scroll_home_action(mut model App) ?termkit.Cmd {
	if model.session.panes.len > 0 {
		model.session.panes[model.session.active].screen.reset_scroll()
		model.status = 'live'
	}
	return none
}

fn search_action(mut model App) ?termkit.Cmd {
	model.searching = true
	model.search_buf = ''
	model.search_index = 0
	model.search_matches = 0
	model.status = 'search: '
	return none
}

fn zoom_action(mut model App) ?termkit.Cmd {
	model.zoomed = !model.zoomed
	model.relayout()
	model.status = if model.zoomed { 'zoom on' } else { 'zoom off' }
	return none
}

fn layout_action(mut model App) ?termkit.Cmd {
	mode := model.session.next_layout()
	model.relayout()
	model.status = 'layout ${mode}'
	return none
}

fn swap_next_action(mut model App) ?termkit.Cmd {
	model.session.swap_active(1)
	model.status = 'swapped with next'
	return none
}

fn swap_prev_action(mut model App) ?termkit.Cmd {
	model.session.swap_active(-1)
	model.status = 'swapped with previous'
	return none
}

fn prefix_action(mut model App) ?termkit.Cmd {
	model.prefix_active = true
	model.status = 'prefix'
	return none
}

fn reload_action(mut model App) ?termkit.Cmd {
	cfg := config.load()
	model.cfg = cfg
	model.bindings = builtin_bindings(cfg)
	// termkit's every() timers cannot be cancelled or replaced, so the new
	// poll_ms is applied only on the next launch; the running timer keeps its
	// original interval.
	model.poll_ms = cfg.behavior.poll_ms
	model.session.default_fraction = cfg.behavior.split_fraction
	for i in 0 .. model.session.panes.len {
		model.session.panes[i].screen.max_history = cfg.behavior.scrollback_lines
	}
	model.status = 'config reloaded'
	return none
}

// register_action installs a handler under name; bind_key maps a key to it.
pub fn (mut model App) register_action(name string, handler ActionFn) {
	model.actions[name] = handler
}

pub fn (mut model App) bind_key(key string, action string) {
	model.bindings[key] = action
}

pub fn key_name(msg termkit.KeyMsg) string {
	if msg.is_ctrl() && msg.key.len == 1 {
		return 'ctrl+${msg.key}'
	}
	if msg.is_alt() && msg.key.len == 1 {
		return 'alt+${msg.key}'
	}
	return msg.key
}

pub fn format_status(cfg config.Config, status string, pane int, panes int) string {
	mut out := cfg.behavior.status_format
	if out == '' {
		out = '{status}'
	}
	out = out.replace('{status}', status)
	out = out.replace('{pane}', '${pane}')
	out = out.replace('{panes}', '${panes}')
	return out
}

fn (mut model App) split_current(direction int) {
	model.session.split(direction)
	model.apply_pane_defaults()
	model.relayout()
	model.start_pane(model.session.active)
	model.status = 'split'
}

fn (mut model App) apply_pane_defaults() {
	for i in 0 .. model.session.panes.len {
		model.session.panes[i].screen.max_history = model.cfg.behavior.scrollback_lines
		if model.session.panes[i].command == '' {
			model.session.panes[i].command = model.cfg.behavior.shell
		}
	}
}

pub fn (mut model App) start_pane(index int) {
	if index < 0 || index >= model.session.panes.len {
		return
	}
	mut pane := &model.session.panes[index]
	pane.pty.start(pane.command, pane.cols, pane.rows) or {
		model.status = err.msg()
		return
	}
}

fn (mut model App) close_active() {
	if model.session.panes.len <= 1 {
		model.status = 'last pane'
		return
	}
	model.session.panes[model.session.active].pty.close()
	model.session.close()
	model.relayout()
}

fn (mut model App) rename_active() {
	if !model.renaming {
		model.renaming = true
		model.rename_buf = ''
		model.status = 'rename pane: '
		return
	}
	model.renaming = false
	if model.rename_buf != '' {
		model.session.panes[model.session.active].title = model.rename_buf
	}
	model.status = 'renamed'
	model.rename_buf = ''
}

// printable_bytes recovers printable input from a multi-byte key event and
// turns embedded line breaks into Enter. termkit can deliver a whole typed
// line as one KeyMsg whose utf8 mixes text with a trailing newline; in that
// case KeyMsg.text() deliberately returns '', so the bytes must be taken from
// utf8 directly. Escape-bearing events (named keys) are left to the caller.
// Enter differs by backend: ConPTY/cmd.exe needs a carriage return while a
// POSIX pty in cooked mode accepts a newline.
fn enter_bytes() string {
	$if windows {
		return '\r'
	} $else {
		return '\n'
	}
}

fn printable_bytes(raw string) string {
	if raw == '' || raw.contains('\x1b') {
		return ''
	}
	mut out := ''
	for b in raw.bytes() {
		if b == 10 || b == 13 {
			out += enter_bytes()
		} else if b >= 0x20 && b != 0x7f {
			out += b.ascii_str()
		}
	}
	return out
}

fn key_bytes(msg termkit.KeyMsg) string {
	match msg.key {
		termkit.key_enter {
			return enter_bytes()
		}
		termkit.key_tab {
			return '\t'
		}
		termkit.key_backspace {
			return '\x7f'
		}
		termkit.key_up {
			return '\x1b[A'
		}
		termkit.key_down {
			return '\x1b[B'
		}
		termkit.key_right {
			return '\x1b[C'
		}
		termkit.key_left {
			return '\x1b[D'
		}
		else {}
	}
	if msg.is_ctrl() && msg.key.len == 1 && msg.key[0] >= `a` && msg.key[0] <= `z` {
		return u8(msg.key[0] - `a` + 1).ascii_str()
	}
	if msg.is_alt() && msg.key.len == 1 {
		return '\x1b' + msg.key
	}
	text := printable_bytes(msg.utf8)
	if text != '' {
		return text
	}
	return msg.text()
}

// compile_search_regex compiles a scrollback query. The regex module is
// case-insensitive here to match the literal search's long-standing behaviour.
// A malformed pattern returns none so callers can fall back to a literal search
// instead of blocking typing mid-query.
fn compile_search_regex(pattern string) ?regex.RE {
	mut re := regex.regex_opt(pattern) or { return none }
	re.flag |= regex.f_ci
	return re
}

// search_line_matches checks one line against the active query. When use_regex
// is true, compiled holds the query; otherwise pattern is matched literally.
fn search_line_matches(line string, pattern string, compiled regex.RE, use_regex bool) bool {
	if use_regex {
		return compiled.matches_string(line)
	}
	return line.to_lower().contains(pattern.to_lower())
}

fn (mut model App) run_search(reset bool) {
	if model.session.panes.len == 0 {
		return
	}
	mut scr := &model.session.panes[model.session.active].screen
	mut compiled := regex.RE{}
	mut use_regex := false
	if model.cfg.behavior.search_regex && model.search_buf != '' {
		if re := compile_search_regex(model.search_buf) {
			compiled = re
			use_regex = true
		}
	}
	mut matches := []int{}
	if model.search_buf != '' {
		for i, line in scr.plain_lines() {
			if search_line_matches(line, model.search_buf, compiled, use_regex) {
				matches << i
			}
		}
	}
	model.search_matches = matches.len
	if matches.len == 0 {
		model.status = 'search: ${model.search_buf} (0)'
		return
	}
	if reset || model.search_index < 0 || model.search_index >= matches.len {
		model.search_index = 0
	}
	line := matches[model.search_index]
	offset := scr.history_len() - line
	scr.set_view_offset(offset)
	model.status = 'search: ${model.search_buf} (${model.search_index + 1}/${matches.len})'
}

fn (mut model App) search_next() {
	if model.search_matches > 0 {
		model.search_index = (model.search_index + 1) % model.search_matches
	}
	model.run_search(false)
}

fn (mut model App) handle_key(msg termkit.KeyMsg) ?termkit.Cmd {
	// termkit reports both key-down and key-up. Forwarding both would echo
	// every typed character twice, so only press events drive the model.
	if !msg.is_press() {
		return none
	}
	if model.renaming {
		if msg.key == termkit.key_enter {
			model.rename_active()
			return none
		}
		if msg.key == termkit.key_esc {
			model.renaming = false
			model.rename_buf = ''
			model.status = 'rename cancelled'
			return none
		}
		if msg.key == termkit.key_backspace && model.rename_buf.len > 0 {
			model.rename_buf = model.rename_buf[..model.rename_buf.len - 1]
		} else {
			text := msg.text()
			if text != '' {
				model.rename_buf += text
			}
		}
		model.status = 'rename pane: ${model.rename_buf}'
		return none
	}
	if model.searching {
		match msg.key {
			termkit.key_enter {
				model.search_next()
				return none
			}
			termkit.key_esc {
				model.searching = false
				model.status = 'search cancelled'
				return none
			}
			termkit.key_backspace {
				if model.search_buf.len > 0 {
					model.search_buf = model.search_buf[..model.search_buf.len - 1]
				}
			}
			else {
				text := printable_bytes(msg.utf8)
				if text != '' {
					model.search_buf += text
				}
			}
		}
		model.run_search(true)
		return none
	}
	if model.prefix_active {
		model.prefix_active = false
		name := 'prefix ${key_name(msg)}'
		if action := model.bindings[name] {
			if handler := model.actions[action] {
				return handler(mut model)
			}
		}
		model.status = 'prefix: unknown key'
		return none
	}
	name := key_name(msg)
	if action := model.bindings[name] {
		if handler := model.actions[action] {
			return handler(mut model)
		}
	}
	bytes := key_bytes(msg)
	if bytes != '' && model.session.panes.len > 0 {
		model.session.panes[model.session.active].screen.reset_scroll()
		model.session.panes[model.session.active].pty.write(bytes)
	}
	return none
}

// detach saves the session for a later attach and stops every child.
fn (mut model App) detach() {
	persist.save(model.session) or {
		model.status = err.msg()
		return
	}
	for i in 0 .. model.session.panes.len {
		model.session.panes[i].pty.close()
	}
	model.status = 'detached'
}

fn (model App) area() layout.Rect {
	return layout.Rect{ x: 0, y: 0, width: model.width, height: model.height - 1 }
}

// border_at finds the split whose divider is under the pointer.
fn (model App) border_at(x int, y int) int {
	area := model.area()
	for i, dir in model.session.splits {
		r := model.session.split_rect(i, area) or { continue }
		f := model.session.fraction(i)
		if dir == session.split_vertical {
			mut w := int(f * f32(r.width))
			if w < 1 {
				w = 1
			}
			b := r.x + w - 1
			if y >= r.y && y < r.bottom() && x >= b - 1 && x <= b {
				return i
			}
		} else {
			mut h := int(f * f32(r.height))
			if h < 1 {
				h = 1
			}
			b := r.y + h - 1
			if x >= r.x && x < r.right() && y >= b - 1 && y <= b {
				return i
			}
		}
	}
	return -1
}

// preset_divider_at reports whether the pointer is on the divider between the
// main pane and the rest in a preset layout. even_h/even_v have no adjustable
// divider and are intentionally excluded.
fn (model App) preset_divider_at(x int, y int) bool {
	if model.session.panes.len < 2 {
		return false
	}
	mode := model.session.layout_mode
	if mode != session.layout_main_h && mode != session.layout_main_v {
		return false
	}
	area := model.area()
	if mode == session.layout_main_h {
		mut first_h := int(model.session.default_fraction * f32(area.height))
		if first_h < 1 {
			first_h = 1
		}
		b := area.y + first_h - 1
		return x >= area.x && x < area.right() && y >= b - 1 && y <= b
	}
	mut first_w := int(model.session.default_fraction * f32(area.width))
	if first_w < 1 {
		first_w = 1
	}
	b := area.x + first_w - 1
	return y >= area.y && y < area.bottom() && x >= b - 1 && x <= b
}

// drag_preset_divider adjusts the first-pane fraction of a preset layout and
// re-lays out the panes, matching the split-drag path.
fn (mut model App) drag_preset_divider(x int, y int) {
	area := model.area()
	mut f := f32(0.5)
	if model.session.layout_mode == session.layout_main_h && area.height > 0 {
		f = f32(y - area.y + 1) / f32(area.height)
	} else if model.session.layout_mode == session.layout_main_v && area.width > 0 {
		f = f32(x - area.x + 1) / f32(area.width)
	} else {
		return
	}
	if f < 0.05 {
		f = 0.05
	}
	if f > 0.95 {
		f = 0.95
	}
	model.session.default_fraction = f
	model.session.layout(area)
	for i in 0 .. model.session.panes.len {
		model.session.panes[i].pty.resize(model.session.panes[i].cols, model.session.panes[i].rows)
	}
}

fn (model App) pane_at(x int, y int) int {
	area := model.area()
	if model.zoomed {
		return model.session.active
	}
	for i, rect in model.session.rects(area) {
		if i < model.session.panes.len && x >= rect.x && x < rect.right() && y >= rect.y && y < rect.bottom() {
			return i
		}
	}
	return -1
}

fn mouse_button_code(msg termkit.MouseMsg) int {
	mut b := match msg.button {
		.middle {
			1
		}
		.right {
			2
		}
		else {
			0
		}
	}
	if msg.scroll == .up {
		b = 64
	} else if msg.scroll == .down {
		b = 65
	}
	if msg.modifiers.has(.shift) {
		b += 4
	}
	if msg.modifiers.has(.alt) {
		b += 8
	}
	if msg.modifiers.has(.ctrl) {
		b += 16
	}
	return b
}

fn (mut model App) forward_mouse(msg termkit.MouseMsg) bool {
	if model.session.panes.len == 0 {
		return false
	}
	i := model.session.active
	scr := model.session.panes[i].screen
	if !scr.mouse_reporting {
		return false
	}
	area := model.area()
	rect := model.session.rects(area)[i]
	sx := msg.x - rect.x
	sy := msg.y - rect.y
	if sx < 1 || sy < 1 || sx > rect.width || sy > rect.height {
		return false
	}
	final := if msg.action == .up { 'm' } else { 'M' }
	event := '\x1b[<${mouse_button_code(msg)};${sx};${sy}${final}'
	model.session.panes[i].pty.write(event)
	return true
}

fn (mut model App) handle_mouse(msg termkit.MouseMsg) {
	if msg.action == .down {
		idx := model.pane_at(msg.x, msg.y)
		if idx >= 0 && idx != model.session.active {
			model.session.active = idx
			model.status = 'focused ${idx + 1}/${model.session.panes.len}'
		}
	}
	match msg.action {
		.down {
			if model.forward_mouse(msg) {
				model.mouse_forward = true
				return
			}
			if msg.button == .left {
				model.drag_preset = model.preset_divider_at(msg.x, msg.y)
				if model.drag_preset {
					model.drag_split = -1
					model.status = 'resizing layout divider'
				} else {
					model.drag_split = model.border_at(msg.x, msg.y)
					if model.drag_split >= 0 {
						model.status = 'resizing split ${model.drag_split + 1}'
					}
				}
			}
		}
		.drag {
			if model.mouse_forward {
				model.forward_mouse(msg)
				return
			}
			if msg.button != .left {
				return
			}
			if model.drag_preset {
				model.drag_preset_divider(msg.x, msg.y)
				return
			}
			if model.drag_split < 0 {
				return
			}
			area := model.area()
			r := model.session.split_rect(model.drag_split, area) or { return }
			dir := model.session.splits[model.drag_split]
			mut f := f32(0.5)
			if dir == session.split_vertical && r.width > 0 {
				f = f32(msg.x - r.x + 1) / f32(r.width)
			} else if dir == session.split_horizontal && r.height > 0 {
				f = f32(msg.y - r.y + 1) / f32(r.height)
			}
			model.session.set_fraction(model.drag_split, f)
			model.session.layout(area)
			for i in 0 .. model.session.panes.len {
				model.session.panes[i].pty.resize(model.session.panes[i].cols, model.session.panes[i].rows)
			}
		}
		.up {
			if model.mouse_forward {
				model.forward_mouse(msg)
				model.mouse_forward = false
				return
			}
			if model.drag_split >= 0 || model.drag_preset {
				model.status = 'resized'
			}
			model.drag_split = -1
			model.drag_preset = false
		}
		.scroll {
			if model.forward_mouse(msg) {
				return
			}
			if model.session.panes.len == 0 {
				return
			}
			mut scr := &model.session.panes[model.session.active].screen
			if msg.scroll == .up {
				scr.scroll_up(3)
			} else if msg.scroll == .down {
				scr.scroll_down(3)
			}
		}
		else {}
	}
}

fn (mut model App) poll() {
	for i in 0 .. model.session.panes.len {
		mut pane := &model.session.panes[i]
		data := pane.pty.read_available()
		if data != '' {
			pane.screen.feed(data)
			if pane.screen.title != '' && pane.title != pane.screen.title {
				pane.title = pane.screen.title
			}
		}
		if !pane.pty.alive() && model.status != 'pane ${i + 1} exited' {
			model.status = 'pane ${i + 1} exited'
		}
	}
	// A roughly 500 ms blink driven by the existing poll timer; this also
	// makes the cursor blink in attach clients because the server renders it.
	mut interval := 500 / model.poll_ms
	if interval < 1 {
		interval = 1
	}
	model.blink_ticks++
	if model.blink_ticks >= interval {
		model.blink_ticks = 0
		model.cursor_blink = !model.cursor_blink
	}
}

fn (mut model App) relayout() {
	area := model.area()
	if model.zoomed && model.session.panes.len > 0 {
		i := if model.session.active >= 0 && model.session.active < model.session.panes.len {
			model.session.active
		} else {
			0
		}
		mut pane := &model.session.panes[i]
		cols := if area.width > 3 { area.width - 3 } else { 1 }
		rows := if area.height > 2 { area.height - 2 } else { 1 }
		pane.cols = cols
		pane.rows = rows
		pane.screen.resize(cols, rows)
		pane.pty.resize(pane.cols, pane.rows)
		return
	}
	model.session.layout(area)
	for i in 0 .. model.session.panes.len {
		model.session.panes[i].pty.resize(model.session.panes[i].cols, model.session.panes[i].rows)
	}
}

// poll_now drains all PTYs once; used by the control server.
pub fn (mut model App) poll_now() {
	model.poll()
}

// send_to writes bytes to a pane without going through the key handler.
pub fn (mut model App) send_to(pane int, text string) {
	if pane >= 0 && pane < model.session.panes.len {
		model.session.panes[pane].screen.reset_scroll()
		model.session.panes[pane].pty.write(text)
	}
}

// resize_to updates the whole window and all PTYs.
pub fn (mut model App) resize_to(cols int, rows int) {
	if cols > 0 && rows > 0 {
		model.width = cols
		model.height = rows
		model.relayout()
	}
}

pub fn (mut model App) split_pane(direction int) {
	model.split_current(direction)
}

pub fn (mut model App) close_pane() {
	model.close_active()
}

// init starts every restored pane and a polling timer.
pub fn (mut model App) init() termkit.Cmd {
	model.relayout()
	for i in 0 .. model.session.panes.len {
		model.start_pane(i)
	}
	queued := persist.pending_input()
	if queued != '' && model.session.panes.len > 0 {
		model.session.panes[model.session.active].pty.write(queued)
		persist.clear_pending_input()
	}
	return termkit.every(1, time.Duration(model.poll_ms) * time.millisecond, poll_msg)
}

// update handles one message.
pub fn (mut model App) update(msg termkit.Msg) (termkit.Model, termkit.Cmd) {
	match msg {
		PollMsg {
			model.poll()
		}
		termkit.WindowSizeMsg {
			model.width = msg.width
			model.height = msg.height
			model.relayout()
		}
		termkit.MouseMsg {
			model.handle_mouse(msg)
		}
		termkit.KeyMsg {
			if cmd := model.handle_key(msg) {
				return model, cmd
			}
		}
		termkit.PasteMsg {
			if model.session.panes.len > 0 {
				model.session.panes[model.session.active].screen.reset_scroll()
				model.session.panes[model.session.active].pty.write(msg.text)
			}
		}
		else {}
	}
	return model, termkit.no_cmd
}

fn put_cell(mut grid [][]string, x int, y int, text string) {
	if y >= 0 && y < grid.len && x >= 0 && x < grid[y].len {
		grid[y][x] = text
	}
}

// styled_chars splits a rendered line into one-cell strings, keeping any SGR
// prefix with its glyph. Emitting single cells avoids wide multi-character
// clusters, which the renderer cannot place reliably in right-hand panes.
fn styled_chars(line string) []string {
	mut out := []string{}
	mut pending := ''
	mut i := 0
	for i < line.len {
		if line[i] == 27 {
			start := i
			i++
			if i < line.len && line[i] == `[` {
				i++
				for i < line.len {
					c := line[i]
					i++
					if c >= 0x40 && c <= 0x7e {
						break
					}
				}
			} else if i < line.len && line[i] == `]` {
				i++
				for i < line.len {
					if line[i] == 7 {
						i++
						break
					}
					if line[i] == 27 && i + 1 < line.len && line[i + 1] == `\\` {
						i += 2
						break
					}
					i++
				}
			} else if i < line.len {
				i++
			}
			pending += line[start..i]
			continue
		}
		b := line[i]
		mut n := if b < 0x80 {
			1
		} else if b < 0xe0 {
			2
		} else if b < 0xf0 {
			3
		} else {
			4
		}
		if i + n > line.len {
			n = 1
		}
		out << pending + line[i..i + n]
		pending = ''
		i += n
	}
	return out
}

// glyph_width measures the printable part of a styled cell so wide CJK and
// emoji glyphs occupy two columns in the rendered grid.
fn glyph_width(text string) int {
	mut out := ''
	mut i := 0
	for i < text.len {
		if text[i] == 27 {
			i++
			if i < text.len && text[i] == `[` {
				i++
				for i < text.len {
					c := text[i]
					i++
					if c >= 0x40 && c <= 0x7e {
						break
					}
				}
			} else if i < text.len && text[i] == `]` {
				i++
				for i < text.len {
					if text[i] == 7 {
						i++
						break
					}
					i++
				}
			} else if i < text.len {
				i++
			}
			continue
		}
		b := text[i]
		mut n := if b < 0x80 {
			1
		} else if b < 0xe0 {
			2
		} else if b < 0xf0 {
			3
		} else {
			4
		}
		if i + n > text.len {
			n = 1
		}
		out += text[i..i + n]
		i += n
	}
	w := utf8_str_visible_length(out)
	return if w < 1 { 1 } else { w }
}

fn (model App) draw_pane(mut grid [][]string, rect layout.Rect, index int) {
	if rect.width < 3 || rect.height < 3 {
		return
	}
	style := if index == model.session.active {
		model.cfg.theme.focused_border
	} else {
		model.cfg.theme.unfocused_border
	}
	color := if style == '' { '' } else { '\x1b[${style}m' }
	reset := if color == '' { '' } else { '\x1b[0m' }
	put_cell(mut grid, rect.x, rect.y, color + '┌' + reset)
	put_cell(mut grid, rect.right() - 1, rect.y, color + '┐' + reset)
	put_cell(mut grid, rect.x, rect.bottom() - 1, color + '└' + reset)
	put_cell(mut grid, rect.right() - 1, rect.bottom() - 1, color + '┘' + reset)
	for x in rect.x + 1 .. rect.right() - 1 {
		put_cell(mut grid, x, rect.y, color + '─' + reset)
		put_cell(mut grid, x, rect.bottom() - 1, color + '─' + reset)
	}
	for y in rect.y + 1 .. rect.bottom() - 1 {
		put_cell(mut grid, rect.x, y, color + '│' + reset)
		put_cell(mut grid, rect.right() - 1, y, color + '│' + reset)
	}
	mut title := model.session.panes[index].title
	if title.len > rect.width - 4 {
		title = title[..rect.width - 4]
	}
	put_cell(mut grid, rect.x + 1, rect.y, color + title + reset)
	lines := model.session.panes[index].screen.render().split('\n')
	for y, line in lines {
		if y >= rect.height - 2 {
			break
		}
		mut x := rect.x + 1
		content_limit := rect.right() - 2
		for cell in styled_chars(line) {
			w := glyph_width(cell)
			if x >= content_limit || x + w > content_limit {
				break
			}
			put_cell(mut grid, x, rect.y + 1 + y, cell)
			x += w
		}
	}
	// Scrollbar on the right edge: the thumb sits at the bottom when live and
	// moves upward as scrollback is revealed.
	scr := model.session.panes[index].screen
	bar_x := rect.right() - 2
	bar_h := rect.height - 2
	if bar_x > rect.x + 1 && bar_h > 1 {
		total := scr.history_len() + scr.rows
		top := scr.history_len() - scr.scrolled()
		mut thumb := if total > 0 { top * (bar_h - 1) / total } else { bar_h - 1 }
		if thumb < 0 {
			thumb = 0
		}
		if thumb >= bar_h {
			thumb = bar_h - 1
		}
		mark := if scr.scrolled() > 0 { '\x1b[33m█\x1b[0m' } else { '█' }
		for y in 0 .. bar_h {
			put_cell(mut grid, bar_x, rect.y + 1 + y, if y == thumb { mark } else { '│' })
		}
	}
	// The focused pane shows a block cursor so it is clear where input lands.
	if index == model.session.active && scr.cursor_visible && model.cursor_blink && scr.scrolled() == 0 {
		cx := scr.cx
		cy := scr.cy
		if cx >= 0 && cx < rect.width - 3 && cy >= 0 && cy < rect.height - 2 {
			gx := rect.x + 1 + cx
			gy := rect.y + 1 + cy
			if gy >= 0 && gy < grid.len && gx >= 0 && gx < grid[gy].len {
				mut under := grid[gy][gx]
				if under == '' {
					under = ' '
				}
				grid[gy][gx] = '\x1b[7m' + under + '\x1b[27m'
			}
		}
	}
}

// view renders the panes and status bar.
pub fn (model App) view() string {
	w := if model.width > 0 { model.width } else { 80 }
	h := if model.height > 1 { model.height - 1 } else { 1 }
	mut grid := [][]string{len: h, init: []string{len: w, init: ' '}}
	area := layout.Rect{ x: 0, y: 0, width: w, height: h }
	if model.zoomed && model.session.panes.len > 0 {
		i := if model.session.active >= 0 && model.session.active < model.session.panes.len {
			model.session.active
		} else {
			0
		}
		model.draw_pane(mut grid, area, i)
	} else {
		for i, rect in model.session.rects(area) {
			if i < model.session.panes.len {
				model.draw_pane(mut grid, rect, i)
			}
		}
	}
	mut lines := []string{len: h, init: ''}
	for y, row in grid {
		lines[y] = row.join('')
	}
	mut scroll_note := ''
	for i, pane in model.session.panes {
		offset := pane.screen.scrolled()
		if offset > 0 {
			scroll_note = ' scroll ${i + 1}:${offset}'
			break
		}
	}
	mut status := format_status(model.cfg, model.status, model.session.active + 1, model.session.panes.len) + scroll_note
	if status.len > w {
		status = status[..w]
	}
	mut params := []string{}
	if model.cfg.theme.status_fg != '' {
		params << model.cfg.theme.status_fg
	}
	if model.cfg.theme.status_bg != '' {
		params << model.cfg.theme.status_bg
	}
	mut status_style := ''
	if params.len > 0 {
		status_style = '\x1b[${params.join(';')}m'
	}
	reset := if status_style == '' { '' } else { '\x1b[0m' }
	lines << status_style + status + ' '.repeat(if w > status.len { w - status.len } else { 0 }) + reset
	return lines.join('\n')
}
