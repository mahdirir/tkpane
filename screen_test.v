module main

fn test_screen_put_and_render() {
	mut s := new_screen(5, 2)
	s.feed('abc')
	assert s.cells[0].ch == 'a'
	assert s.cells[1].ch == 'b'
	assert s.cells[2].ch == 'c'
	assert s.render().split('\n')[0].contains('abc')
}

fn test_screen_cursor_and_overwrite() {
	mut s := new_screen(5, 2)
	s.feed('\x1b[2;3HI')
	assert s.cells[1 * 5 + 2].ch == 'I'
	assert s.cx == 3 && s.cy == 1
	s.feed('\x1b[1;1HXY')
	assert s.cells[0].ch == 'X'
	assert s.cells[1].ch == 'Y'
}

fn test_screen_wrap_and_scroll() {
	mut s := new_screen(3, 2)
	s.feed('abcde')
	assert s.cells[0].ch == 'a'
	assert s.cells[1 * 3].ch == 'd'
	assert s.cells[1 * 3 + 1].ch == 'e'
	s.feed('\nfgh')
	// LF keeps the column: f lands in column 2, then wrapping scrolls it up.
	assert s.cells[2].ch == 'f'
	assert s.cells[1 * 3].ch == 'g'
	assert s.cells[1 * 3 + 1].ch == 'h'
}

fn test_screen_erase_commands() {
	mut s := new_screen(4, 2)
	s.feed('abcdefgh')
	s.feed('\x1b[1;2H\x1b[K')
	assert s.cells[0].ch == 'e'
	assert s.cells[1].ch == ' '
	assert s.cells[3].ch == ' '
	s.feed('\x1b[2J')
	assert s.cells[0].ch == ' '
	assert s.cells[7].ch == ' '
}

fn test_screen_sgr_and_render() {
	mut s := new_screen(4, 1)
	s.feed('\x1b[1;31;42mA\x1b[0mB')
	assert s.cells[0].fg == '31'
	assert s.cells[0].bg == '42'
	assert s.cells[0].attrs == 1
	assert s.cells[1].fg == ''
	assert s.render().contains('\x1b[31m')
	assert s.render().contains('\x1b[42m')
}

fn test_screen_partial_escape_and_utf8() {
	mut s := new_screen(6, 1)
	s.feed('\x1b[1;')
	s.feed('3H')
	s.feed('你')
	s.feed('\x1b[31;')
	s.feed('42mX')
	assert s.cells[2].ch == '你'
	assert s.cells[3].ch == 'X'
	assert s.cells[3].fg == '31'
	assert s.cells[3].bg == '42'
}

fn test_screen_truecolor_from_ansi() {
	mut s := new_screen(2, 1)
	s.feed('\x1b[38;2;10;20;30mZ')
	assert s.cells[0].fg == '2;10;20;30'
	assert s.render().contains('\x1b[2;10;20;30m')
}
