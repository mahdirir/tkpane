module client

import termkit

fn test_fit_normalises_frame() {
	text := fit('abc\nxy', 5, 3)
	lines := text.split('\n')
	assert lines.len == 3
	assert lines[0] == 'abc  '
	assert lines[1] == 'xy   '
	assert lines[2] == '     '
}

fn test_key_bytes_line_burst() {
	msg := termkit.KeyMsg{ key: 'e', utf8: 'echo hi\n' }
	assert key_bytes(msg) == 'echo hi' + enter_bytes()
}

fn test_remote_client_count_accessor() {
	mut model := new_remote_with_id('127.0.0.1:7331', 'peer-1')
	assert model.client_id == 'peer-1'
	assert model.client_count() == 0
	model.clients = 3
	assert model.client_count() == 3
}
