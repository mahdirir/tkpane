module mcp

import io
import os
import time
import json2
import tm.config
import tm.proto
import tm.server

// handle runs the MCP server over stdio when the first argument is `mcp`.
pub fn handle() bool {
	args := os.args[1..]
	if args.len == 0 {
		return false
	}
	if args[0] != 'mcp' && !is_mcp_binary() {
		return false
	}
	run()
	return true
}

fn is_mcp_binary() bool {
	return os.args.len > 0 && os.args[0].ends_with('mcp')
}

fn run() {
	cfg := config.load()
	if !server.alive() {
		server.start(cfg) or {
			eprintln('tm mcp: cannot start server: ${err.msg()}')
			return
		}
	}
	addr := wait_for_server()
	if addr == '' {
		eprintln('tm mcp: control server not available')
		return
	}
	mut reader := io.new_buffered_reader(reader: os.stdin())
	for {
		line := reader.read_line() or { break }
		if line.trim_space() == '' {
			continue
		}
		handle_request(addr, line)
	}
}

fn wait_for_server() string {
	for _ in 0 .. 50 {
		if addr := server.read_address() {
			resp := proto.call('127.0.0.1:${addr.port}', proto.Request{ cmd: 'list' }) or { continue }
			if resp.ok {
				return '127.0.0.1:${addr.port}'
			}
		}
		time.sleep(100 * time.millisecond)
	}
	return ''
}

fn handle_request(address string, raw string) {
	req := json2.decode[map[string]json2.Any](raw.trim_space()) or {
		write_error(json2.Any(0), -32700, 'parse error')
		return
	}
	mut id := json2.Any(0)
	if v := req['id'] {
		id = v
	}
	method := if v := req['method'] { v.str() } else { '' }
	params := if v := req['params'] { v } else { json2.Any(map[string]json2.Any{}) }
	match method {
		'initialize' {
			mut result := map[string]json2.Any{}
			result['protocolVersion'] = json2.Any('2024-11-05')
			mut caps := map[string]json2.Any{}
			caps['tools'] = json2.Any(map[string]json2.Any{})
			caps['resources'] = json2.Any(map[string]json2.Any{})
			result['capabilities'] = json2.Any(caps)
			mut info := map[string]json2.Any{}
			info['name'] = json2.Any('tm')
			info['version'] = json2.Any('0.1.0')
			result['serverInfo'] = json2.Any(info)
			write_response(id, json2.Any(result))
		}
		'notifications/initialized', 'exit' {
			if method == 'exit' {
				exit(0)
			}
		}
		'ping' {
			write_response(id, json2.Any(map[string]json2.Any{}))
		}
		'tools/list' {
			mut result := map[string]json2.Any{}
			result['tools'] = json2.Any(tools_list())
			write_response(id, json2.Any(result))
		}
		'tools/call' {
			name := if params is map[string]json2.Any { param_str(params, 'name') } else { '' }
			args := if params is map[string]json2.Any {
				if a := params['arguments'] { a } else { json2.Any(map[string]json2.Any{}) }
			} else {
				json2.Any(map[string]json2.Any{})
			}
			result := call_tool(address, name, args)
			write_response(id, json2.Any(result))
		}
		'resources/list' {
			mut result := map[string]json2.Any{}
			result['resources'] = json2.Any(resources_list(address))
			write_response(id, json2.Any(result))
		}
		'resources/read' {
			uri := param_str(params, 'uri')
			result := read_resource(address, uri)
			write_response(id, json2.Any(result))
		}
		'shutdown' {
			write_response(id, json2.Any(map[string]json2.Any{}))
		}
		else {
			write_error(id, -32601, 'method not found: ${method}')
		}
	}
}

fn write_response(id json2.Any, result json2.Any) {
	mut m := map[string]json2.Any{}
	m['jsonrpc'] = json2.Any('2.0')
	m['id'] = id
	m['result'] = result
	print(json2.encode(m) + '\n')
}

fn write_error(id json2.Any, code int, message string) {
	mut m := map[string]json2.Any{}
	m['jsonrpc'] = json2.Any('2.0')
	m['id'] = id
	mut err := map[string]json2.Any{}
	err['code'] = json2.Any(code)
	err['message'] = json2.Any(message)
	m['error'] = json2.Any(err)
	print(json2.encode(m) + '\n')
}

fn param_str(params json2.Any, key string) string {
	if params is map[string]json2.Any {
		if v := params[key] {
			return v.str()
		}
	}
	return ''
}

fn param_int(params json2.Any, key string, fallback int) int {
	if params is map[string]json2.Any {
		if v := params[key] {
			n, ok := to_int(v)
			if ok {
				return n
			}
		}
	}
	return fallback
}

fn to_int(v json2.Any) (int, bool) {
	if v is int {
		return v, true
	}
	n := v.str().int()
	if n == 0 && v.str() != '0' {
		return 0, false
	}
	return n, true
}

fn tools_list() []json2.Any {
	mut out := []json2.Any{}
	out << tool('list_panes', 'List tm panes and their titles.', empty_schema())
	out << tool('capture_pane', 'Capture the visible screen of a pane as text.', object_schema({
		'pane': int_prop('pane index, default active')
	}))
	out << tool('send_keys', 'Send keystrokes to a pane.', object_schema({
		'text': string_prop('keystrokes to send')
		'pane': int_prop('pane index, default active')
	}))
	out << tool('split_pane', 'Split the active or specified pane.', object_schema({
		'direction': string_prop('vertical or horizontal')
	}))
	out << tool('close_pane', 'Close the active pane.', empty_schema())
	out << tool('focus_pane', 'Focus a pane by index.', object_schema({
		'pane': int_prop('pane index')
	}))
	out << tool('resize', 'Resize the terminal window.', object_schema({
		'cols': int_prop('columns')
		'rows': int_prop('rows')
	}))
	out << tool('get_status', 'Get the current status line.', empty_schema())
	out << tool('new_session', 'Start a fresh live session (stops any running server).', empty_schema())
	out << tool('detach', 'Save the session and stop the server.', empty_schema())
	return out
}

fn tool(name string, description string, schema json2.Any) json2.Any {
	mut m := map[string]json2.Any{}
	m['name'] = json2.Any(name)
	m['description'] = json2.Any(description)
	m['inputSchema'] = schema
	return json2.Any(m)
}

fn empty_schema() json2.Any {
	mut s := map[string]json2.Any{}
	s['type'] = json2.Any('object')
	s['properties'] = json2.Any(map[string]json2.Any{})
	return json2.Any(s)
}

fn object_schema(properties map[string]json2.Any) json2.Any {
	mut s := map[string]json2.Any{}
	s['type'] = json2.Any('object')
	s['properties'] = json2.Any(properties)
	return json2.Any(s)
}

fn string_prop(description string) json2.Any {
	mut p := map[string]json2.Any{}
	p['type'] = json2.Any('string')
	p['description'] = json2.Any(description)
	return json2.Any(p)
}

fn int_prop(description string) json2.Any {
	mut p := map[string]json2.Any{}
	p['type'] = json2.Any('integer')
	p['description'] = json2.Any(description)
	return json2.Any(p)
}

fn call_tool(address string, name string, args json2.Any) map[string]json2.Any {
	mut result := map[string]json2.Any{}
	mut text := ''
	mut is_error := false
	match name {
		'list_panes' {
			resp := proto.call(address, proto.Request{ cmd: 'list' }) or {
				is_error = true
				text = err.msg()
				resp := proto.Response{}
				resp
			}
			if !is_error {
				text = 'panes: ${resp.panes} - ${resp.text}'
			}
		}
		'capture_pane' {
			resp := proto.call(address, proto.Request{ cmd: 'capture', pane: param_int(args, 'pane', -1) }) or {
				is_error = true
				text = err.msg()
				resp := proto.Response{}
				resp
			}
			if !is_error {
				text = resp.text
			}
		}
		'send_keys' {
			text_arg := param_str(args, 'text')
			resp := proto.call(address, proto.Request{ cmd: 'send', pane: param_int(args, 'pane', -1), text: text_arg }) or {
				is_error = true
				text = err.msg()
				resp := proto.Response{}
				resp
			}
			if !is_error {
				text = 'sent'
			}
		}
		'split_pane' {
			direction := param_str(args, 'direction')
			cmd_name := if direction == 'horizontal' || direction == 'h' {
				'split_h'
			} else {
				'split_v'
			}
			resp := proto.call(address, proto.Request{ cmd: cmd_name }) or {
				is_error = true
				text = err.msg()
				resp := proto.Response{}
				resp
			}
			if !is_error {
				text = 'panes: ${resp.panes}'
			}
		}
		'close_pane' {
			resp := proto.call(address, proto.Request{ cmd: 'close', pane: -1 }) or {
				is_error = true
				text = err.msg()
				resp := proto.Response{}
				resp
			}
			if !is_error {
				text = 'panes: ${resp.panes}'
			}
		}
		'focus_pane' {
			resp := proto.call(address, proto.Request{ cmd: 'focus', pane: param_int(args, 'pane', 0) }) or {
				is_error = true
				text = err.msg()
				resp := proto.Response{}
				resp
			}
			if !is_error {
				text = 'focused ${resp.panes} panes'
			}
		}
		'resize' {
			resp := proto.call(address, proto.Request{ cmd: 'resize', cols: param_int(args, 'cols', 80), rows: param_int(args, 'rows', 24) }) or {
				is_error = true
				text = err.msg()
				resp := proto.Response{}
				resp
			}
			if !is_error {
				text = 'resized'
			}
		}
		'get_status' {
			resp := proto.call(address, proto.Request{ cmd: 'view' }) or {
				is_error = true
				text = err.msg()
				resp := proto.Response{}
				resp
			}
			if !is_error {
				lines := resp.text.split('\n')
				if lines.len > 0 {
					text = lines[lines.len - 1]
				}
			}
		}
		'new_session' {
			proto.call(address, proto.Request{ cmd: 'kill' }) or {}
			time.sleep(200 * time.millisecond)
			cfg := config.load()
			server.start(cfg) or {
				is_error = true
				text = err.msg()
			}
			if !is_error {
				time.sleep(200 * time.millisecond)
				text = 'new session started'
			}
		}
		'detach' {
			proto.call(address, proto.Request{ cmd: 'kill' }) or {}
			text = 'detached'
		}
		else {
			is_error = true
			text = 'unknown tool: ${name}'
		}
	}
	mut content := []json2.Any{}
	mut item := map[string]json2.Any{}
	item['type'] = json2.Any('text')
	item['text'] = json2.Any(text)
	content << json2.Any(item)
	result['content'] = json2.Any(content)
	result['isError'] = json2.Any(is_error)
	return result
}

fn resources_list(address string) []json2.Any {
	mut out := []json2.Any{}
	resp := proto.call(address, proto.Request{ cmd: 'list' }) or { return out }
	for i in 0 .. resp.panes {
		mut r := map[string]json2.Any{}
		r['uri'] = json2.Any('pane://${i}')
		r['name'] = json2.Any('pane ${i}')
		r['mimeType'] = json2.Any('text/plain')
		out << json2.Any(r)
	}
	return out
}

fn read_resource(address string, uri string) map[string]json2.Any {
	mut out := map[string]json2.Any{}
	mut contents := []json2.Any{}
	mut index := 0
	if uri.starts_with('pane://') {
		index = uri.all_after('pane://').int()
	}
	resp := proto.call(address, proto.Request{ cmd: 'capture', pane: index }) or {
		mut errmap := map[string]json2.Any{}
		errmap['uri'] = json2.Any(uri)
		errmap['mimeType'] = json2.Any('text/plain')
		errmap['text'] = json2.Any(err.msg())
		contents << json2.Any(errmap)
		out['contents'] = json2.Any(contents)
		return out
	}
	mut c := map[string]json2.Any{}
	c['uri'] = json2.Any(uri)
	c['mimeType'] = json2.Any('text/plain')
	c['text'] = json2.Any(resp.text)
	contents << json2.Any(c)
	out['contents'] = json2.Any(contents)
	return out
}
