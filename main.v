module main

import termkit

fn main() {
	mut app := new_app(0, 0)
	mut program := termkit.new_program(&app, termkit.ProgramOpts{ alt_screen: true })
	program.run() or { panic(err) }
}
