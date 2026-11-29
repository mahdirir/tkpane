module server

import os
import net
import time
import tkpane.proto

fn test_address_roundtrip() {
	old := os.getenv('HOME')
	dir := os.join_path(os.vtmp_dir(), 'tkpane-server-test-home')
	os.mkdir_all(dir) or {}
	defer {
		if old == '' {
			os.unsetenv('HOME')
		} else {
			os.setenv('HOME', old, true)
		}
	}
	os.setenv('HOME', dir, true)
	write_address(7451, 4242) or {
		assert false, err.msg()
		return
	}
	addr := read_address() or {
		assert false, 'address not readable'
		return
	}
	assert addr.port == 7451
	assert addr.pid == 4242
	remove_address()
	assert !os.exists(address_path())
}

fn listen_addr(listener &net.TcpListener) string {
	port := net.addr_from_socket_handle(listener.sock.handle).port() or { return '' }
	return '127.0.0.1:${port}'
}

fn roundtrip(mut daemon &Server, listener &net.TcpListener, req proto.Request) !proto.Response {
	mut client := net.dial_tcp(listen_addr(listener))!
	defer {
		client.close() or {}
	}
	client.set_read_timeout(2 * time.second)
	proto.send(mut client, req)!
	mut conn := listener.accept()!
	defer {
		conn.close() or {}
	}
	daemon.handle(mut conn)
	return proto.recv(mut client)
}

fn test_kill_sends_ack_then_requests_shutdown() {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0') or {
		assert false, err.msg()
		return
	}
	defer {
		listener.close() or {}
	}
	mut daemon := new_server('test-token')

	res := roundtrip(mut daemon, listener, proto.Request{
		cmd:       'kill'
		token:     'test-token'
		client_id: 'killer'
	}) or {
		assert false, err.msg()
		return
	}
	assert res.ok
	assert res.text == 'stopped'
	assert daemon.should_stop()
}

fn test_unauthorized_request_is_rejected_without_shutdown() {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0') or {
		assert false, err.msg()
		return
	}
	defer {
		listener.close() or {}
	}
	mut daemon := new_server('test-token')

	res := roundtrip(mut daemon, listener, proto.Request{
		cmd:       'kill'
		token:     'wrong-token'
		client_id: 'intruder'
	}) or {
		assert false, err.msg()
		return
	}
	assert !res.ok
	assert res.text == 'unauthorized'
	assert !daemon.should_stop()
	assert daemon.client_count() == 0
}

fn test_clients_count_and_input_broadcast() {
	mut listener := net.listen_tcp(.ip, '127.0.0.1:0') or {
		assert false, err.msg()
		return
	}
	defer {
		listener.close() or {}
	}
	mut daemon := new_server('test-token')

	first := roundtrip(mut daemon, listener, proto.Request{
		cmd:       'clients'
		token:     'test-token'
		client_id: 'client-a'
	}) or {
		assert false, err.msg()
		return
	}
	assert first.clients == 1

	second := roundtrip(mut daemon, listener, proto.Request{
		cmd:       'clients'
		token:     'test-token'
		client_id: 'client-b'
	}) or {
		assert false, err.msg()
		return
	}
	assert second.clients == 2
	assert daemon.client_count() == 2

	daemon.queue_notice('client-a', 'echo 40111')

	notified := roundtrip(mut daemon, listener, proto.Request{
		cmd:       'clients'
		token:     'test-token'
		client_id: 'client-b'
	}) or {
		assert false, err.msg()
		return
	}
	assert notified.ok
	assert notified.clients == 2
	assert notified.notice == 'input'
	assert notified.notice_text == 'echo 40111'

	// Notifications are consumed once, and are not echoed back to the sender.
	again := roundtrip(mut daemon, listener, proto.Request{
		cmd:       'clients'
		token:     'test-token'
		client_id: 'client-b'
	}) or {
		assert false, err.msg()
		return
	}
	assert again.notice == ''
}
