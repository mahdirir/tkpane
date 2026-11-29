module main

import termkit
import termkit.layout
import time

// PollMsg drives non-blocking PTY reads from the frame loop.
pub struct PollMsg {
pub:
	at i64
}

fn poll_msg(at i64) termkit.Msg {
	return PollMsg{ at: at }
}

// App is the MVU model for the multiplexer.
pub struct App {
pub mut:
	session    Session
	width      int = 80
	height     int = 24
	status     string
	renaming   bool
	rename_buf string
	drag_split int = -1
}

// new_app creates an app with one pane.
pub fn new_app(width int, height int) App {
	mut app := App{
		session: new_session(if width > 0 { width } else { 80 }, if height > 2 {
			height - 1
		} else {
			1
		})
		width:   if width > 0 { width } else { 80 }
		height:  if height > 0 { height } else { 24 }
	}
	app.relayout()
	app.status = 'ready'
	return app
}

fn (mut app App) start_pane(index int) {
	if index < 0 || index >= app.session.panes.len {
		return
	}
	mut pane := &app.session.panes[index]
	pane.pty.start(pane.command, pane.cols, pane.rows) or {
		app.status = err.msg()
		return
	}
}

fn (mut app App) close_active() {
	if app.session.panes.len <= 1 {
		app.status = 'last pane'
		return
	}
	app.session.panes[app.session.active].pty.close()
	app.session.close()
	app.relayout()
}

fn (mut app App) rename_active() {
	if !app.renaming {
		app.renaming = true
		app.rename_buf = ''
		app.status = 'rename pane: '
		return
	}
	app.renaming = false
	if app.rename_buf != '' {
		app.session.panes[app.session.active].title = app.rename_buf
	}
	app.status = 'renamed'
	app.rename_buf = ''
}

// printable_bytes recovers printable input from a multi-byte key event and
// turns embedded line breaks into Enter. termkit can deliver a whole typed
// line as one KeyMsg whose utf8 mixes text with a trailing newline; in that
// case KeyMsg.text() deliberately returns '', so the bytes must be taken from
// utf8 directly. Escape-bearing events (named keys) are left to the caller.
fn printable_bytes(raw string) string {
	if raw == '' || raw.contains('\x1b') {
		return ''
	}
	mut out := ''
	for b in raw.bytes() {
		if b == 10 || b == 13 {
			out += '\n'
		} else if b >= 0x20 && b != 0x7f {
			out += b.ascii_str()
		}
	}
	return out
}

fn key_bytes(msg termkit.KeyMsg) string {
	match msg.key {
		termkit.key_enter {
			return '\n'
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

fn (mut app App) handle_key(msg termkit.KeyMsg) ?termkit.Cmd {
	if app.renaming {
		if msg.key == termkit.key_enter {
			app.rename_active()
			return none
		}
		if msg.key == termkit.key_esc {
			app.renaming = false
			app.rename_buf = ''
			app.status = 'rename cancelled'
			return none
		}
		if msg.key == termkit.key_backspace && app.rename_buf.len > 0 {
			app.rename_buf = app.rename_buf[..app.rename_buf.len - 1]
		} else {
			text := msg.text()
			if text != '' {
				app.rename_buf += text
			}
		}
		app.status = 'rename pane: ${app.rename_buf}'
		return none
	}
	if app.session.panes.len > 0 {
		mut screen := &app.session.panes[app.session.active].screen
		match msg.key {
			termkit.key_page_up {
				screen.scroll_up(5)
				app.status = 'scrollback ${screen.scrolled()}'
				return none
			}
			termkit.key_page_down {
				screen.scroll_down(5)
				app.status = 'scrollback ${screen.scrolled()}'
				return none
			}
			termkit.key_home {
				screen.reset_scroll()
				app.status = 'live'
				return none
			}
			else {}
		}
	}
	action := key_action(msg)
	match action {
		'split_v', 'split_h' {
			direction := if action == 'split_v' { split_vertical } else { split_horizontal }
			app.session.split(direction)
			app.relayout()
			app.start_pane(app.session.active)
			app.status = 'split'
			return none
		}
		'focus_next' {
			app.session.focus_next()
			app.status = 'focused ${app.session.active + 1}/${app.session.panes.len}'
			return none
		}
		'focus_prev' {
			app.session.focus_prev()
			app.status = 'focused ${app.session.active + 1}/${app.session.panes.len}'
			return none
		}
		'close' {
			app.close_active()
			return none
		}
		'rename' {
			app.rename_active()
			return none
		}
		'detach' {
			app.detach()
			return termkit.quit()
		}
		'quit' {
			remove_session()
			return termkit.quit()
		}
		else {}
	}
	bytes := key_bytes(msg)
	if bytes != '' && app.session.panes.len > 0 {
		app.session.panes[app.session.active].screen.reset_scroll()
		app.session.panes[app.session.active].pty.write(bytes)
	}
	return none
}

// detach saves the session for a later attach and stops every child.
fn (mut app App) detach() {
	save_session(app.session) or {
		app.status = err.msg()
		return
	}
	for i in 0 .. app.session.panes.len {
		app.session.panes[i].pty.close()
	}
	app.status = 'detached'
}

fn (app App) area() layout.Rect {
	return layout.Rect{ x: 0, y: 0, width: app.width, height: app.height - 1 }
}

// border_at finds the split whose divider is under the pointer.
fn (app App) border_at(x int, y int) int {
	area := app.area()
	for i, dir in app.session.splits {
		r := app.session.split_rect(i, area) or { continue }
		f := app.session.fraction(i)
		if dir == split_vertical {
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

fn (mut app App) handle_mouse(msg termkit.MouseMsg) {
	match msg.action {
		.down {
			if msg.button == .left {
				app.drag_split = app.border_at(msg.x, msg.y)
				if app.drag_split >= 0 {
					app.status = 'resizing split ${app.drag_split + 1}'
				}
			}
		}
		.drag {
			if app.drag_split < 0 || msg.button != .left {
				return
			}
			area := app.area()
			r := app.session.split_rect(app.drag_split, area) or { return }
			dir := app.session.splits[app.drag_split]
			mut f := f32(0.5)
			if dir == split_vertical && r.width > 0 {
				f = f32(msg.x - r.x + 1) / f32(r.width)
			} else if dir == split_horizontal && r.height > 0 {
				f = f32(msg.y - r.y + 1) / f32(r.height)
			}
			app.session.set_fraction(app.drag_split, f)
			app.session.layout(area)
			for i in 0 .. app.session.panes.len {
				app.session.panes[i].pty.resize(app.session.panes[i].cols, app.session.panes[i].rows)
			}
		}
		.up {
			if app.drag_split >= 0 {
				app.status = 'resized'
			}
			app.drag_split = -1
		}
		else {}
	}
}

fn (mut app App) poll() {
	for i in 0 .. app.session.panes.len {
		mut pane := &app.session.panes[i]
		data := pane.pty.read_available()
		if data != '' {
			pane.screen.feed(data)
			if pane.screen.title != '' && pane.title != pane.screen.title {
				pane.title = pane.screen.title
			}
		}
		if !pane.pty.alive() && app.status != 'pane ${i + 1} exited' {
			app.status = 'pane ${i + 1} exited'
		}
	}
}

fn (mut app App) relayout() {
	app.session.layout(app.area())
	for i in 0 .. app.session.panes.len {
		app.session.panes[i].pty.resize(app.session.panes[i].cols, app.session.panes[i].rows)
	}
}

// init starts every restored pane and a polling timer.
pub fn (mut app App) init() termkit.Cmd {
	app.relayout()
	for i in 0 .. app.session.panes.len {
		app.start_pane(i)
	}
	queued := pending_input()
	if queued != '' && app.session.panes.len > 0 {
		app.session.panes[app.session.active].pty.write(queued)
		clear_pending_input()
	}
	return termkit.every(1, 60 * time.millisecond, poll_msg)
}

// update handles one message.
pub fn (mut app App) update(msg termkit.Msg) (termkit.Model, termkit.Cmd) {
	match msg {
		PollMsg {
			app.poll()
		}
		termkit.WindowSizeMsg {
			app.width = msg.width
			app.height = msg.height
			app.relayout()
		}
		termkit.MouseMsg {
			app.handle_mouse(msg)
		}
		termkit.KeyMsg {
			if cmd := app.handle_key(msg) {
				return app, cmd
			}
		}
		termkit.PasteMsg {
			if app.session.panes.len > 0 {
				app.session.panes[app.session.active].screen.reset_scroll()
				app.session.panes[app.session.active].pty.write(msg.text)
			}
		}
		else {}
	}
	return app, termkit.no_cmd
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

fn (app App) draw_pane(mut grid [][]string, rect layout.Rect, index int) {
	if rect.width < 3 || rect.height < 3 {
		return
	}
	color := if index == app.session.active { '\x1b[36m' } else { '' }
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
	mut title := app.session.panes[index].title
	if title.len > rect.width - 4 {
		title = title[..rect.width - 4]
	}
	put_cell(mut grid, rect.x + 1, rect.y, color + title + reset)
	lines := app.session.panes[index].screen.render().split('\n')
	for y, line in lines {
		if y >= rect.height - 2 {
			break
		}
		mut x := rect.x + 1
		for cell in styled_chars(line) {
			if x >= rect.right() - 1 {
				break
			}
			put_cell(mut grid, x, rect.y + 1 + y, cell)
			x++
		}
	}
}

// view renders the panes and status bar.
pub fn (app App) view() string {
	w := if app.width > 0 { app.width } else { 80 }
	h := if app.height > 1 { app.height - 1 } else { 1 }
	mut grid := [][]string{len: h, init: []string{len: w, init: ' '}}
	rects := app.session.rects(layout.Rect{ x: 0, y: 0, width: w, height: h })
	for i, rect in rects {
		if i < app.session.panes.len {
			app.draw_pane(mut grid, rect, i)
		}
	}
	mut lines := []string{len: h, init: ''}
	for y, row in grid {
		lines[y] = row.join('')
	}
	mut status := app.status
	if status.len > w {
		status = status[..w]
	}
	lines << status + ' '.repeat(if w > status.len { w - status.len } else { 0 })
	return lines.join('\n')
}
