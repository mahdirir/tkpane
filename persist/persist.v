module persist

import os
import json2
import tkpane.session

pub fn session_path() string {
	return os.join_path(os.home_dir(), '.tkpane', 'session.json')
}

pub fn save(s &session.Session) ! {
	path := session_path()
	dir := os.dir(path)
	if !os.is_dir(dir) {
		os.mkdir_all(dir) or { return err }
	}
	encoded := json2.encode(session.snapshot(s), escape_unicode: true, time_as_unix: true)
	os.write_file(path, encoded) or { return err }
}

pub fn load() ?session.SavedSession {
	path := session_path()
	if !os.exists(path) {
		return none
	}
	text := os.read_file(path) or { return none }
	decoded := json2.decode[session.SavedSession](text) or { return none }
	if decoded.panes.len == 0 {
		return none
	}
	return decoded
}

pub fn remove() {
	path := session_path()
	if os.exists(path) {
		os.rm(path) or {}
	}
}

fn queue_path() string {
	return os.join_path(os.home_dir(), '.tkpane', 'input.queue')
}

pub fn queue_input(text string) {
	path := queue_path()
	dir := os.dir(path)
	if !os.is_dir(dir) {
		os.mkdir_all(dir) or { return }
	}
	existing := os.read_file(path) or { '' }
	os.write_file(path, existing + text) or {}
}

pub fn pending_input() string {
	return os.read_file(queue_path()) or { '' }
}

pub fn clear_pending_input() {
	path := queue_path()
	if os.exists(path) {
		os.rm(path) or {}
	}
}
