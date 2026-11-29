module tmux

fn test_is_tmux_argv() {
	assert !is_tmux_argv(['tkpane', 'list-sessions']), 'plain tkpane argv'
	assert is_tmux_argv(['tmux', 'new-session']), 'tmux leader'
	assert is_tmux_argv(['C:\\bin\\tmux.exe', 'capture-pane']), 'windows symlink'
	assert is_tmux_argv(['/usr/local/bin/tmux']), 'posix symlink'
	assert !is_tmux_argv(['tkpane', 'server']), 'plain server'
	assert !is_tmux_argv([]), 'empty argv'
}

fn test_parse_invocation_strips_leader() {
	inv := parse_invocation(['tkpane', 'tmux', 'new-session', '-d'])
	assert inv.is_tmux
	assert inv.cmd == 'new-session'
	assert inv.argv == ['tkpane', 'new-session', '-d']

	symlink := parse_invocation(['tmux', 'capture-pane', '-p', '2'])
	assert symlink.is_tmux
	assert symlink.cmd == 'capture-pane'
	assert symlink.argv == ['tmux', 'capture-pane', '-p', '2']
}

fn test_parse_invocation_maps_aliases() {
	cases := {
		'ls':     'list-sessions'
		'send':   'send-keys'
		'split':  'split-window'
		'killp':  'kill-pane'
		'lsp':    'list-panes'
		'rename': 'rename-window'
	}
	for alias, expected in cases {
		inv := parse_invocation(['tkpane', 'tmux', alias])
		assert inv.cmd == expected, '${alias} should map to ${expected}'
	}
}

fn test_parse_invocation_control() {
	cc := parse_invocation(['tkpane', 'tmux', '-CC'])
	assert cc.is_tmux
	assert cc.control
	assert cc.cmd == ''
	assert cc.argv.len == 1

	word := parse_invocation(['tmux', 'control'])
	assert word.control
	assert word.cmd == ''

	with_flags := parse_invocation(['tmux', '-f', '/tmp/tmux.conf', '-CC'])
	assert with_flags.control
	assert with_flags.argv.len == 1

	plain := parse_invocation(['tkpane', 'list-sessions'])
	assert !plain.control
}

fn test_format_control_lines() {
	assert format_begin(1234) == '%begin 1234 0'
	assert format_end(1234) == '%end 1234 0'
	assert format_output(2, 'hello') == '%output %2 hello'
	assert format_layout_change(1, '80x24,0,0,1') == '%layout-change @1 80x24,0,0,1'
	assert format_pane_info(3, 'shell') == '%pane-info %3 title=shell'
	assert layout_string(3, 80, 24) == '80x24,0,0,3'
}

fn test_format_pane_helpers() {
	assert format_pane_line(1, 'pane 2') == '1: pane 2'
	assert format_message(4) == 'tkpane: 4 panes'
	assert split_titles('one, two, three') == ['one', 'two', 'three']
	assert split_titles('').len == 0
}

fn test_parse_control_line() {
	send := parse_control_line('send-keys   echo hi  ')
	assert send.action == .send
	assert send.text == 'echo hi'

	detach := parse_control_line('detach')
	assert detach.action == .detach

	unknown := parse_control_line('capture-pane')
	assert unknown.action == .noop
}

fn test_pane_index() {
	assert pane_index(['-t', '3']) == 3
	assert pane_index(['-p', '0']) == 0
	assert pane_index(['-h']) == -1
}
