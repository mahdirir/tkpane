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
	assert key_bytes(msg) == 'echo hi\n'
}
