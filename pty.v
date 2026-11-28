module main

// Pty is a platform-specific pseudo-terminal. Only one of the two backend
// files (pty_nix.c.v or pty_windows.c.v) is compiled for a given target.
pub struct Pty {
pub mut:
	running bool
mut:
	fd  int = -1
	pid int = -1
	// Windows ConPTY handles (unused on POSIX).
	in_read     voidptr
	in_write    voidptr
	out_read    voidptr
	out_write   voidptr
	pc          voidptr
	proc_handle voidptr
}

// alive reports whether the child command is still running.
pub fn (p Pty) alive() bool {
	return p.running
}
