module main

import termkit
import tm.app
import tm.cli
import tm.config
import tm.mcp
import tm.persist
import tm.tmux

fn main() {
	if tmux.handle() {
		return
	}
	if mcp.handle() {
		return
	}
	if cli.handle() {
		return
	}
	cfg := config.load()
	mut model := if saved := persist.load() {
		app.new_app_from_saved(0, 0, cfg, saved)
	} else {
		app.new_app_with_config(0, 0, cfg)
	}
	opts := termkit.ProgramOpts{
		alt_screen: cfg.behavior.alt_screen
		mouse:      cfg.behavior.mouse
	}
	mut program := termkit.new_program(&model, opts)
	program.run() or { panic(err) }
}
