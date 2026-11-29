module proto

import net
import io
import json2
import time
import os
import crypto.rand
import encoding.hex

pub struct Request {
pub:
	cmd  string
	pane int = -1
	text string
	cols int
	rows int
pub mut:
	// token and client_id are filled in automatically by call/send. They are
	// mutable so callers can supply an explicit identity when needed.
	token     string
	client_id string
}

pub struct Response {
pub mut:
	ok          bool
	text        string
	panes       int
	title       string
	clients     int
	notice      string
	notice_text string
}

// token_path is the shared secret persisted by the daemon and read by clients.
pub fn token_path() string {
	return os.join_path(os.home_dir(), '.tkpane', 'token')
}

// read_token returns the persisted token, if any. It never logs the value.
pub fn read_token() ?string {
	path := token_path()
	if !os.exists(path) {
		return none
	}
	text := os.read_file(path) or { return none }
	token := text.trim_space()
	if token == '' {
		return none
	}
	return token
}

// ensure_token creates the control token on first use and returns the stable
// value afterwards. The daemon calls this at startup; clients only read it.
pub fn ensure_token() !string {
	if token := read_token() {
		return token
	}
	bytes := rand.bytes(32)!
	token := hex.encode(bytes, hex.EncodeParams{})
	dir := os.dir(token_path())
	if !os.is_dir(dir) {
		os.mkdir_all(dir)!
	}
	os.write_file(token_path(), token)!
	os.chmod(token_path(), 0o600) or {}
	return token
}

// prepare_request adds the token and a per-process client identity to a
// request. Existing callers do not have to know about either field.
pub fn prepare_request(req Request) Request {
	mut out := req
	if out.token == '' {
		if token := read_token() {
			out.token = token
		}
	}
	if out.client_id == '' {
		out.client_id = 'tkpane-${os.getpid()}'
	}
	return out
}

pub fn send(mut conn net.TcpConn, req Request) ! {
	conn.write_string(json2.encode(prepare_request(req)) + '\n')!
}

pub fn send_response(mut conn net.TcpConn, res Response) ! {
	conn.write_string(json2.encode(res) + '\n')!
}

pub fn recv(mut conn net.TcpConn) !Response {
	mut reader := io.new_buffered_reader(reader: conn)
	line := reader.read_line() or { return error('control connection closed') }
	if line.trim_space() == '' {
		return error('empty control response')
	}
	return json2.decode[Response](line.trim_space())
}

// call_with_token is the explicit-token variant of call. An empty token still
// allows the on-disk token to be used, which keeps older callers working.
pub fn call_with_token(address string, req Request, token string) !Response {
	mut conn := net.dial_tcp(address) or { return err }
	defer {
		conn.close() or {}
	}
	conn.set_read_timeout(2 * time.second)
	mut prepared := req
	if prepared.token == '' {
		prepared.token = token
	}
	send(mut conn, prepared) or { return err }
	return recv(mut conn)
}

pub fn call(address string, req Request) !Response {
	return call_with_token(address, req, '')
}
