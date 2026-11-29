module server

import os
import net
import io
import time
import json2
import tkpane.app
import tkpane.config
import tkpane.proto
import tkpane.session

pub struct Addr {
pub:
	port int
	pid  int
}

pub fn address_path() string {
	return os.join_path(os.home_dir(), '.tkpane', 'server.json')
}

pub fn write_address(port int, pid int) ! {
	path := address_path()
	dir := os.dir(path)
	if !os.is_dir(dir) {
		os.mkdir_all(dir) or { return err }
	}
	os.write_file(path, json2.encode(Addr{ port: port, pid: pid })) or { return err }
}

pub fn read_address() ?Addr {
	path := address_path()
	if !os.exists(path) {
		return none
	}
	text := os.read_file(path) or { return none }
	return json2.decode[Addr](text) or { none }
}

pub fn remove_address() {
	path := address_path()
	if os.exists(path) {
		os.rm(path) or {}
	}
}

pub fn alive() bool {
	addr := read_address() or { return false }
	conn := net.dial_tcp('127.0.0.1:${addr.port}') or { return false }
	conn.close() or {}
	return true
}

pub fn start(cfg config.Config) ! {
	exe := os.executable()
	mut daemon := os.new_process(exe)
	daemon.set_args(['server'])
	daemon.create_no_window = true
	daemon.use_pgroup = true
	daemon.run()
	daemon.close()
}

// serve owns the live PTYs and answers JSON-line control requests.
pub fn serve(cfg config.Config, saved ?session.SavedSession) ! {
	port := cfg.behavior.daemon_port
	mut listener := net.listen_tcp(.ip, '127.0.0.1:${port}')!
	defer {
		listener.close() or {}
		remove_address()
	}
	write_address(port, os.getpid()) or { return err }

	mut model := if restored := saved {
		app.new_app_from_saved(80, 24, cfg, restored)
	} else {
		app.new_app_with_config(80, 24, cfg)
	}
	model.resize_to(80, 24)
	for i in 0 .. model.session.panes.len {
		model.start_pane(i)
	}
	model.poll_now()

	for {
		listener.set_accept_deadline(time.now().add(50 * time.millisecond))
		listener.wait_for_accept() or {
			model.poll_now()
			continue
		}
		mut conn := listener.accept() or { continue }
		handle(mut conn, mut model)
		conn.close() or {}
	}
}

fn handle(mut conn net.TcpConn, mut model app.App) {
	mut reader := io.new_buffered_reader(reader: conn)
	raw := reader.read_line() or { return }
	if raw.trim_space() == '' {
		return
	}
	req := json2.decode[proto.Request](raw.trim_space()) or { return }
	mut response := proto.Response{ ok: true }
	match req.cmd {
		'view' {
			response.text = model.view()
			response.panes = model.session.panes.len
		}
		'capture' {
			idx := if req.pane >= 0 && req.pane < model.session.panes.len {
				req.pane
			} else {
				model.session.active
			}
			response.text = model.session.panes[idx].screen.plain_lines().join('\n')
			response.title = model.session.panes[idx].title
			response.panes = model.session.panes.len
		}
		'list' {
			response.panes = model.session.panes.len
			mut names := []string{}
			for pane in model.session.panes {
				names << pane.title
			}
			response.text = names.join(', ')
		}
		'send' {
			idx := if req.pane >= 0 { req.pane } else { model.session.active }
			model.send_to(idx, req.text)
		}
		'split_v' {
			model.split_pane(1)
			response.panes = model.session.panes.len
		}
		'split_h' {
			model.split_pane(0)
			response.panes = model.session.panes.len
		}
		'close' {
			model.close_pane()
			response.panes = model.session.panes.len
		}
		'resize' {
			model.resize_to(req.cols, req.rows)
		}
		'kill' {
			for i in 0 .. model.session.panes.len {
				model.session.panes[i].pty.close()
			}
			proto.send_response(mut conn, proto.Response{ ok: true, text: 'stopped' }) or {}
			time.sleep(50 * time.millisecond)
			remove_address()
			exit(0)
		}
		else {
			response.ok = false
			response.text = 'unknown command: ${req.cmd}'
		}
	}
	proto.send_response(mut conn, response) or {}
}
