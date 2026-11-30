module server

import os
import net
import io
import time
import json2
import tm.app
import tm.config
import tm.proto
import tm.session

const client_ttl_ms = 3000

pub struct Addr {
pub:
	port int
	pid  int
}

pub fn address_path() string {
	return os.join_path(os.home_dir(), '.tm', 'server.json')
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

// Server owns the live PTYs and the transient state shared by control clients.
// Control requests are short-lived (one JSON line per TCP connection), so a
// client is considered connected while it keeps making requests within
// client_ttl_ms. Attach clients poll every 100ms and stay in the set.
pub struct Server {
pub mut:
	model   app.App
	token   string
	clients map[string]i64
	notices map[string][]string
	stop    bool
}

pub fn new_server(token string) &Server {
	return &Server{ token: token }
}

pub fn (mut s Server) start_model(cfg config.Config, saved ?session.SavedSession) {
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
	s.model = model
}

// client_count is the public accessor for the number of recently active
// control clients. It is also returned with every response as `clients`.
pub fn (s &Server) client_count() int {
	return s.clients.len
}

// connected_clients reads the count from a running daemon over the control
// protocol. It returns 0 when the daemon cannot be reached.
pub fn connected_clients(address string) int {
	resp := proto.call(address, proto.Request{ cmd: 'clients' }) or { return 0 }
	return resp.clients
}

pub fn (mut s Server) prune(now i64) {
	mut stale := []string{}
	for id, seen in s.clients {
		if now - seen > client_ttl_ms {
			stale << id
		}
	}
	for id in stale {
		s.clients.delete(id)
		s.notices.delete(id)
	}
}

pub fn (mut s Server) track_client(id string) {
	now := time.now().unix_milli()
	s.prune(now)
	s.clients[id] = now
}

pub fn (mut s Server) queue_notice(from string, text string) {
	if text == '' {
		return
	}
	for id, _ in s.clients {
		if id == from {
			continue
		}
		if pending := s.notices[id] {
			mut updated := pending.clone()
			updated << text
			s.notices[id] = updated
		} else {
			mut fresh := []string{}
			fresh << text
			s.notices[id] = fresh
		}
	}
}

pub fn (mut s Server) take_notice(id string) string {
	if pending := s.notices[id] {
		s.notices.delete(id)
		return pending.join(' | ')
	}
	return ''
}

pub fn (mut s Server) request_shutdown() {
	s.stop = true
}

pub fn (s &Server) should_stop() bool {
	return s.stop
}

pub fn (mut s Server) close_panes() {
	for i in 0 .. s.model.session.panes.len {
		s.model.session.panes[i].pty.close()
	}
}

// serve owns the live PTYs and answers JSON-line control requests.
pub fn serve(cfg config.Config, saved ?session.SavedSession) ! {
	port := cfg.behavior.daemon_port
	token := proto.ensure_token() or { return err }
	mut listener := net.listen_tcp(.ip, '127.0.0.1:${port}')!
	defer {
		listener.close() or {}
		remove_address()
	}
	write_address(port, os.getpid()) or { return err }

	mut daemon := new_server(token)
	daemon.start_model(cfg, saved)

	for {
		listener.set_accept_deadline(time.now().add(50 * time.millisecond))
		listener.wait_for_accept() or {
			daemon.model.poll_now()
			daemon.prune(time.now().unix_milli())
			continue
		}
		mut conn := listener.accept() or { continue }
		daemon.handle(mut conn)
		conn.close() or {}
		// The kill acknowledgement has already been written; leave the loop
		// and close the PTYs only after the response is on the wire.
		if daemon.should_stop() {
			break
		}
	}
	daemon.close_panes()
}

// handle authenticates and services one control request. A kill request sends
// its acknowledgement first and only then signals the accept loop to stop.
pub fn (mut s Server) handle(mut conn net.TcpConn) {
	mut reader := io.new_buffered_reader(reader: conn)
	raw := reader.read_line() or { return }
	if raw.trim_space() == '' {
		return
	}
	req := json2.decode[proto.Request](raw.trim_space()) or { return }
	if req.token != s.token {
		proto.send_response(mut conn, proto.Response{ ok: false, text: 'unauthorized' }) or {}
		return
	}
	cid := if req.client_id != '' { req.client_id } else { 'anonymous' }
	s.track_client(cid)
	notice := s.take_notice(cid)
	mut response := proto.Response{ ok: true, clients: s.client_count() }
	if notice != '' {
		response.notice = 'input'
		response.notice_text = notice
	}
	match req.cmd {
		'view' {
			response.text = s.model.view()
			response.panes = s.model.session.panes.len
		}
		'capture' {
			idx := if req.pane >= 0 && req.pane < s.model.session.panes.len {
				req.pane
			} else {
				s.model.session.active
			}
			response.text = s.model.session.panes[idx].screen.plain_lines().join('\n')
			response.title = s.model.session.panes[idx].title
			response.panes = s.model.session.panes.len
		}
		'list' {
			response.panes = s.model.session.panes.len
			mut names := []string{}
			for pane in s.model.session.panes {
				names << pane.title
			}
			response.text = names.join(', ')
		}
		'send' {
			idx := if req.pane >= 0 { req.pane } else { s.model.session.active }
			mut text := req.text
			$if windows {
				// A POSIX client may send LF to a Windows ConPTY shell.
				text = text.replace('\n', '\r')
			}
			s.model.send_to(idx, text)
			s.queue_notice(cid, text)
		}
		'split_v' {
			s.model.split_pane(1)
			response.panes = s.model.session.panes.len
		}
		'split_h' {
			s.model.split_pane(0)
			response.panes = s.model.session.panes.len
		}
		'close' {
			s.model.close_pane()
			response.panes = s.model.session.panes.len
		}
		'focus' {
			idx := req.pane
			if idx >= 0 && idx < s.model.session.panes.len {
				s.model.session.active = idx
				s.model.status = 'focused ${idx + 1}/${s.model.session.panes.len}'
			}
			response.panes = s.model.session.panes.len
		}
		'resize' {
			s.model.resize_to(req.cols, req.rows)
		}
		'clients' {
			response.text = '${response.clients}'
		}
		'kill' {
			response.text = 'stopped'
			proto.send_response(mut conn, response) or {}
			s.request_shutdown()
			return
		}
		else {
			response.ok = false
			response.text = 'unknown command: ${req.cmd}'
		}
	}
	proto.send_response(mut conn, response) or {}
}
