module server

import os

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
