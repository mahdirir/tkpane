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
	app.session.layout(layout.Rect{ x: 0, y: 0, width: app.width, height: app.height - 1 })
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
	app.session.layout(layout.Rect{ x: 0, y: 0, width: app.width, height: app.height - 1 })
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
	action := key_action(msg)
	match action {
		'split_v', 'split_h' {
			direction := if action == 'split_v' { split_vertical } else { split_horizontal }
			app.session.split(direction)
			app.session.layout(layout.Rect{ x: 0, y: 0, width: app.width, height: app.height - 1 })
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
		'quit' {
			return termkit.quit()
		}
		else {}
	}
	bytes := key_bytes(msg)
	if bytes != '' && app.session.panes.len > 0 {
		app.session.panes[app.session.active].pty.write(bytes)
	}
	return none
}

fn (mut app App) poll() {
	for i in 0 .. app.session.panes.len {
		mut pane := &app.session.panes[i]
		data := pane.pty.read_available()
		if data != '' {
			pane.screen.feed(data)
		}
	}
}

// init starts the first pane and a polling timer.
pub fn (mut app App) init() termkit.Cmd {
	app.start_pane(0)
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
			app.session.layout(layout.Rect{ x: 0, y: 0, width: app.width, height: app.height - 1 })
			for i in 0 .. app.session.panes.len {
				mut pane := &app.session.panes[i]
				pane.pty.resize(pane.cols, pane.rows)
			}
		}
		termkit.KeyMsg {
			if cmd := app.handle_key(msg) {
				return app, cmd
			}
		}
		termkit.PasteMsg {
			if app.session.panes.len > 0 {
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
		put_cell(mut grid, rect.x + 1, rect.y + 1 + y, line)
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
