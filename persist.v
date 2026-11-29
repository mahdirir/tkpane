module main

import os
import json2

// SavedPane is the on-disk form of one pane. Live child processes cannot be
// serialized, so attaching restores screens and layout with fresh shells.
pub struct SavedPane {
pub mut:
	id      int
	title   string
	command string
	screen  SavedScreen
}

// SavedSession is the on-disk form of a detached session.
pub struct SavedSession {
pub mut:
	panes     []SavedPane
	splits    []int
	fractions []f32
	active    int
}

pub fn session_path() string {
	return os.join_path(os.home_dir(), '.tkpane', 'session.json')
}

// snapshot captures everything that can be restored across a detach.
pub fn (s &Session) snapshot() SavedSession {
	mut out := SavedSession{
		splits:    s.splits.clone()
		fractions: s.fractions.clone()
		active:    s.active
	}
	for pane in s.panes {
		out.panes << SavedPane{
			id:      pane.id
			title:   pane.title
			command: pane.command
			screen:  pane.screen.dump()
		}
	}
	return out
}

// restore_session rebuilds a session from a snapshot.
pub fn restore_session(d SavedSession) Session {
	mut s := Session{}
	mut largest_id := 0
	for saved in d.panes {
		s.panes << Pane{
			id:      saved.id
			title:   saved.title
			command: saved.command
			screen:  restore_screen(saved.screen)
		}
		if saved.id > largest_id {
			largest_id = saved.id
		}
	}
	s.splits = d.splits.clone()
	s.fractions = d.fractions.clone()
	s.active = if d.active >= 0 && d.active < s.panes.len { d.active } else { 0 }
	s.next_id = largest_id + 1
	if s.next_id < 2 {
		s.next_id = 2
	}
	return s
}

pub fn save_session(s &Session) ! {
	path := session_path()
	dir := os.dir(path)
	if !os.is_dir(dir) {
		os.mkdir_all(dir) or { return err }
	}
	encoded := json2.encode(s.snapshot(), escape_unicode: true, time_as_unix: true)
	os.write_file(path, encoded) or { return err }
}

pub fn load_session() ?SavedSession {
	path := session_path()
	if !os.exists(path) {
		return none
	}
	text := os.read_file(path) or { return none }
	decoded := json2.decode[SavedSession](text) or { return none }
	if decoded.panes.len == 0 {
		return none
	}
	return decoded
}

pub fn remove_session() {
	path := session_path()
	if os.exists(path) {
		os.rm(path) or {}
	}
}
