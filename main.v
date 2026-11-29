module main

import termkit

fn main() {
	if handle_cli() {
		return
	}
	mut app := new_app(0, 0)
	if saved := load_session() {
		app.session = restore_session(saved)
		app.status = 'attached'
	}
	mut program := termkit.new_program(&app, termkit.ProgramOpts{ alt_screen: true, mouse: true })
	program.run() or { panic(err) }
}
