module main

import time

fn test_posix_pty_shell_output() {
	mut p := Pty{}
	p.start('/bin/sh', 80, 24) or {
		assert false, err.msg()
		return
	}
	assert p.alive()
	p.write('echo TKPTY_NIX\r')
	mut out := ''
	for _ in 0 .. 200 {
		out += p.read_available()
		if out.contains('TKPTY_NIX') {
			break
		}
		time.sleep(10 * time.millisecond)
	}
	assert out.contains('TKPTY_NIX'), 'got: ${out}'
	p.resize(60, 20)
	p.close()
	assert !p.alive()
}
