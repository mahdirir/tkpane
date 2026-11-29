module proto

import net
import io
import json2
import time

pub struct Request {
pub:
	cmd  string
	pane int = -1
	text string
	cols int
	rows int
}

pub struct Response {
pub mut:
	ok    bool
	text  string
	panes int
	title string
}

pub fn send(mut conn net.TcpConn, req Request) ! {
	conn.write_string(json2.encode(req) + '\n')!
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

pub fn call(address string, req Request) !Response {
	mut conn := net.dial_tcp(address) or { return err }
	defer {
		conn.close() or {}
	}
	conn.set_read_timeout(2 * time.second)
	send(mut conn, req) or { return err }
	return recv(mut conn)
}
