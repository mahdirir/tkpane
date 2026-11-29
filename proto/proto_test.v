module proto

import json2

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
