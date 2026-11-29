module main

import os

// ConPTY functions are declared below; V emits their C prototypes. Builtin
// bindings already supply CreatePipe/ReadFile/WriteFile/CreateProcessW.

pub struct SecurityAttributes {
	n_length               u32
	lp_security_descriptor voidptr
	b_inherit_handle       bool
}

pub struct Coord {
	x i16
	y i16
}

pub struct StartupInfoA {
pub mut:
	cb                u32
	lp_reserved       voidptr
	lp_desktop        voidptr
	lp_title          voidptr
	dw_x              u32
	dw_y              u32
	dw_x_size         u32
	dw_y_size         u32
	dw_x_count_chars  u32
	dw_y_count_chars  u32
	dw_fill_attribute u32
	dw_flags          u32
	w_show_window     u16
	cb_reserved2      u16
	lp_reserved2      voidptr
	h_std_input       voidptr
	h_std_output      voidptr
	h_std_error       voidptr
}

pub struct StartupInfoEx {
pub mut:
	lp_startup_info   StartupInfoA
	lp_attribute_list voidptr
}

pub struct ProcessInformation {
	h_process     voidptr
	h_thread      voidptr
	dw_process_id u32
	dw_thread_id  u32
}

fn C.LoadLibraryA(name &char) voidptr
fn C.InitializeProcThreadAttributeList(list voidptr, count u32, flags u32, size &u64) bool
fn C.UpdateProcThreadAttribute(list voidptr, flags u32, attribute u64, value voidptr, value_size u64, previous voidptr, used &u64) bool
fn C.TerminateProcess(process voidptr, code u32) bool

type CreatePseudoConsoleFn = fn (Coord, voidptr, voidptr, u32, &voidptr) int
type ResizePseudoConsoleFn = fn (voidptr, Coord) int
type ClosePseudoConsoleFn = fn (voidptr)

fn conpty_proc(name string) ?voidptr {
	kernel := C.LoadLibraryA(c'kernel32.dll')
	if kernel == unsafe { nil } {
		return none
	}
	addr := C.GetProcAddress(kernel, &u8(name.str))
	if addr == unsafe { nil } {
		return none
	}
	return addr
}

const c_extended_startupinfo_present = 0x00080000
const c_proc_thread_attribute_pseudoconsole = 0x00020016

fn wide(text string) []u16 {
	n := C.MultiByteToWideChar(0, 0, text.str, -1, unsafe { nil }, 0)
	mut buf := []u16{len: n}
	C.MultiByteToWideChar(0, 0, text.str, -1, unsafe { &buf[0] }, n)
	return buf
}

// start creates cmd.exe attached to a Windows ConPTY.
pub fn (mut p Pty) start(command string, cols int, rows int) ! {
	sa := SecurityAttributes{
		n_length:         u32(sizeof(SecurityAttributes))
		b_inherit_handle: true
	}
	mut in_read := unsafe { nil }
	mut in_write := unsafe { nil }
	if !C.CreatePipe(&in_read, &in_write, &sa, 0) {
		return error('CreatePipe input failed')
	}
	mut out_read := unsafe { nil }
	mut out_write := unsafe { nil }
	if !C.CreatePipe(&out_read, &out_write, &sa, 0) {
		return error('CreatePipe output failed')
	}
	size := Coord{ x: i16(cols), y: i16(rows) }
	create_addr := conpty_proc('CreatePseudoConsole') or {
		return error('ConPTY is unavailable on this Windows build')
	}
	create_console := CreatePseudoConsoleFn(create_addr)
	mut console := unsafe { nil }
	if create_console(size, in_read, out_write, 0, &console) != 0 || console == unsafe { nil } {
		return error('CreatePseudoConsole failed')
	}
	mut list_size := u64(0)
	C.InitializeProcThreadAttributeList(unsafe { nil }, 1, 0, &list_size)
	mut attr_buf := []u8{len: int(list_size)}
	mut attr_list := unsafe { &attr_buf[0] }
	if !C.InitializeProcThreadAttributeList(attr_list, 1, 0, &list_size) {
		return error('InitializeProcThreadAttributeList failed')
	}
	if !C.UpdateProcThreadAttribute(attr_list, 0, c_proc_thread_attribute_pseudoconsole, console,
		u64(sizeof(voidptr)), unsafe { nil }, unsafe { nil }) {
		return error('UpdateProcThreadAttribute failed')
	}
	mut startup := StartupInfoEx{}
	startup.lp_startup_info.cb = u32(sizeof(StartupInfoEx))
	startup.lp_attribute_list = attr_list
	mut info := ProcessInformation{}
	mut app_path := if command == '' { 'cmd.exe' } else { command }
	if !app_path.contains('\\') && !app_path.contains('/') {
		app_path = os.join_path(os.getenv('WINDIR'), 'System32', app_path)
	}
	app := wide(app_path)
	cmdline := wide(app_path)
	if !C.CreateProcessW(unsafe { &app[0] }, unsafe { &cmdline[0] }, unsafe { nil }, unsafe { nil },
		true, c_extended_startupinfo_present | 0x00000400, unsafe { nil }, unsafe { nil }, &startup, &info) {
		return error('CreateProcessW failed')
	}
	p.in_read = in_read
	p.in_write = in_write
	p.out_read = out_read
	p.out_write = out_write
	p.pc = console
	p.proc_handle = info.h_process
	p.pid = int(info.dw_process_id)
	p.running = true
}

pub fn (mut p Pty) read_available() string {
	if p.out_read == unsafe { nil } {
		return ''
	}
	mut available := C.DWORD(0)
	if !C.PeekNamedPipe(p.out_read, unsafe { nil }, 0, unsafe { nil }, voidptr(&available), unsafe { nil }) {
		// Broken pipe: the child exited and closed its output handle.
		p.running = false
		return ''
	}
	if available == 0 {
		return ''
	}
	n := if available > 8192 { 8192 } else { int(available) }
	mut buf := []u8{len: n}
	mut read := C.DWORD(0)
	if !C.ReadFile(p.out_read, unsafe { &buf[0] }, C.DWORD(n), &read, unsafe { nil }) || read == 0 {
		return ''
	}
	return buf[..read].bytestr()
}

pub fn (mut p Pty) write(data string) {
	if p.in_write == unsafe { nil } || data.len == 0 {
		return
	}
	mut written := C.DWORD(0)
	C.WriteFile(p.in_write, &u8(data.str), C.DWORD(data.len), &written, unsafe { nil })
}

pub fn (mut p Pty) resize(cols int, rows int) {
	if p.pc == unsafe { nil } || cols <= 0 || rows <= 0 {
		return
	}
	addr := conpty_proc('ResizePseudoConsole') or { return }
	resize_console := ResizePseudoConsoleFn(addr)
	resize_console(p.pc, Coord{ x: i16(cols), y: i16(rows) })
}

pub fn (mut p Pty) close() {
	if p.pc != unsafe { nil } {
		if addr := conpty_proc('ClosePseudoConsole') {
			close_console := ClosePseudoConsoleFn(addr)
			close_console(p.pc)
		}
		p.pc = unsafe { nil }
	}
	if p.proc_handle != unsafe { nil } {
		C.TerminateProcess(p.proc_handle, 1)
		C.CloseHandle(p.proc_handle)
		p.proc_handle = unsafe { nil }
	}
	for h in [p.in_read, p.in_write, p.out_read, p.out_write] {
		if h != unsafe { nil } {
			C.CloseHandle(h)
		}
	}
	p.in_read = unsafe { nil }
	p.in_write = unsafe { nil }
	p.out_read = unsafe { nil }
	p.out_write = unsafe { nil }
	p.running = false
}
