module main

import time

fn test_conpty_cmd_output() {
	mut p := Pty{}
	p.start('cmd.exe', 80, 24) or {
		assert false, err.msg()
		return
	}
	assert p.alive()
	p.write('echo TKWIN_OK\r\n')
	mut out := ''
	for _ in 0 .. 100 {
		out += p.read_available()
		if out.contains('TKWIN_OK') {
			break
		}
		time.sleep(20 * time.millisecond)
	}
	assert out.contains('TKWIN_OK'), 'got: ${out}'
	p.resize(60, 20)
	p.close()
	assert !p.alive()
}
