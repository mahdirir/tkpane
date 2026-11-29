module main

#include <pty.h>
#include <fcntl.h>
#include <signal.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include <sys/wait.h>

pub struct C.winsize {
	ws_row    u16
	ws_col    u16
	ws_xpixel u16
	ws_ypixel u16
}

fn C.forkpty(master &int, name voidptr, termp voidptr, winp &C.winsize) int
fn C.execvp(path &char, argv &&char) int
fn C._exit(status int)
fn C.fcntl(fd int, cmd int, arg int) int
fn C.read(fd int, buf voidptr, count int) int
fn C.write(fd int, buf &char, count int) int
fn C.ioctl(fd int, request u64, arg voidptr) int
fn C.close(fd int) int
fn C.kill(pid int, sig int) int
fn C.waitpid(pid int, status voidptr, options int) int

const c_f_getfl = 3
const c_f_setfl = 4
const c_o_nonblock = 0x800
const c_tiocs_winsz = 0x5414
const c_sigterm = 15

// start forks a shell attached to a new pseudo-terminal.
pub fn (mut p Pty) start(command string, cols int, rows int) ! {
	ws := C.winsize{ ws_row: u16(rows), ws_col: u16(cols) }
	mut master := 0
	pid := C.forkpty(&master, unsafe { nil }, unsafe { nil }, &ws)
	if pid < 0 {
		return error('forkpty failed')
	}
	if pid == 0 {
		cmd := if command == '' { '/bin/sh' } else { command }
		// A multiplexer pane always wants an interactive shell. Without -i,
		// dash reads stdin non-interactively and never processes typed lines
		// when the parent terminal is in raw mode.
		if cmd == 'sh' || cmd == '/bin/sh' {
			args := [cmd.str, c'-i', unsafe { nil }]
			C.execvp(cmd.str, &args[0])
		} else {
			args := [cmd.str, unsafe { nil }]
			C.execvp(cmd.str, &args[0])
		}
		C._exit(127)
	}
	flags := C.fcntl(master, c_f_getfl, 0)
	C.fcntl(master, c_f_setfl, flags | c_o_nonblock)
	p.fd = master
	p.pid = int(pid)
	p.running = true
}

// read_available returns whatever the child has written without blocking.
pub fn (mut p Pty) read_available() string {
	if p.fd < 0 {
		return ''
	}
	mut buf := []u8{len: 8192}
	n := C.read(p.fd, unsafe { &buf[0] }, buf.len)
	if n < 0 {
		// EAGAIN: no output right now, the child is still alive.
		return ''
	}
	if n == 0 {
		// EOF: the child closed its end of the terminal.
		C.close(p.fd)
		p.fd = -1
		p.running = false
		return ''
	}
	return buf[..n].bytestr()
}

// write sends bytes to the child's terminal input.
pub fn (mut p Pty) write(data string) {
	if p.fd < 0 || data.len == 0 {
		return
	}
	C.write(p.fd, data.str, data.len)
}

// resize updates the pseudo-terminal's window size.
pub fn (mut p Pty) resize(cols int, rows int) {
	if p.fd < 0 || cols <= 0 || rows <= 0 {
		return
	}
	ws := C.winsize{ ws_row: u16(rows), ws_col: u16(cols) }
	C.ioctl(p.fd, c_tiocs_winsz, &ws)
}

// close terminates the child and releases the master descriptor.
pub fn (mut p Pty) close() {
	if p.fd >= 0 {
		C.close(p.fd)
		p.fd = -1
	}
	if p.pid > 0 {
		C.kill(p.pid, c_sigterm)
		C.waitpid(p.pid, unsafe { nil }, 0)
		p.pid = -1
	}
	p.running = false
}
