module proto

import os
import json2

fn use_temp_home(name string) string {
	dir := os.join_path(os.vtmp_dir(), name)
	os.mkdir_all(dir) or {}
	os.setenv('HOME', dir, true)
	os.setenv('USERPROFILE', dir, true)
	return dir
}

fn restore_home(home string, profile string) {
	if home == '' {
		os.unsetenv('HOME')
	} else {
		os.setenv('HOME', home, true)
	}
	if profile == '' {
		os.unsetenv('USERPROFILE')
	} else {
		os.setenv('USERPROFILE', profile, true)
	}
}

fn test_request_roundtrip() {
	req := Request{ cmd: 'send', pane: 2, text: 'echo hi\r' }
	wire := json2.encode(req) + '\n'
	decoded := json2.decode[Request](wire.trim_space()) or {
		assert false, err.msg()
		return
	}
	assert decoded.cmd == 'send'
	assert decoded.pane == 2
	assert decoded.text == 'echo hi\r'
}

fn test_response_roundtrip() {
	res := Response{ ok: true, text: 'pane 1', panes: 3 }
	wire := json2.encode(res) + '\n'
	decoded := json2.decode[Response](wire.trim_space()) or {
		assert false, err.msg()
		return
	}
	assert decoded.ok
	assert decoded.text == 'pane 1'
	assert decoded.panes == 3
}

fn test_token_roundtrip() {
	old_home := os.getenv('HOME')
	old_profile := os.getenv('USERPROFILE')
	defer {
		restore_home(old_home, old_profile)
	}
	use_temp_home('tkpane-proto-token-test')
	assert !os.exists(token_path())

	token := ensure_token() or {
		assert false, err.msg()
		return
	}
	assert token.len >= 32
	assert os.exists(token_path())

	loaded := read_token() or {
		assert false, 'token not readable'
		return
	}
	assert loaded == token

	// A second server start keeps the same secret, so existing clients work.
	again := ensure_token() or {
		assert false, err.msg()
		return
	}
	assert again == token
}

fn test_prepare_request_adds_token_and_client_id() {
	old_home := os.getenv('HOME')
	old_profile := os.getenv('USERPROFILE')
	defer {
		restore_home(old_home, old_profile)
	}
	use_temp_home('tkpane-proto-prepare-test')
	token := ensure_token() or {
		assert false, err.msg()
		return
	}

	prepared := prepare_request(Request{ cmd: 'view' })
	assert prepared.token == token
	assert prepared.client_id.starts_with('tkpane-')

	explicit := prepare_request(Request{ cmd: 'view', token: 'given', client_id: 'peer' })
	assert explicit.token == 'given'
	assert explicit.client_id == 'peer'
}

fn test_response_carries_sync_fields() {
	res := Response{
		ok:          true
		clients:     2
		notice:      'input'
		notice_text: 'echo hi'
	}
	wire := json2.encode(res) + '\n'
	decoded := json2.decode[Response](wire.trim_space()) or {
		assert false, err.msg()
		return
	}
	assert decoded.clients == 2
	assert decoded.notice == 'input'
	assert decoded.notice_text == 'echo hi'
}
