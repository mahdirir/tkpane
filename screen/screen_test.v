module screen

import termkit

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
	assert s.cells[2].span == 2
	assert s.cells[4].ch == 'X'
	assert s.cells[4].fg == '31'
	assert s.cells[4].bg == '42'
}

fn test_screen_truecolor_from_ansi() {
	mut s := new_screen(2, 1)
	s.feed('\x1b[38;2;10;20;30mZ')
	assert s.cells[0].fg == '38;2;10;20;30'
	assert s.render().contains('\x1b[38;2;10;20;30m')
}

fn test_screen_256_color_from_ansi() {
	mut s := new_screen(2, 1)
	s.feed('\x1b[48;5;42mA')
	assert s.cells[0].bg == '48;5;42'
	assert s.render().contains('\x1b[48;5;42m')
}

fn test_screen_scrollback() {
	mut s := new_screen(3, 2)
	s.feed('aaa\r\nbbb\r\nccc')
	assert s.history.len == 4
	s.scroll_up(4)
	assert s.render().contains('aaa')
	s.scroll_down(1)
	assert s.render().contains('bbb')
}

fn test_screen_save_restore_cursor() {
	mut s := new_screen(5, 3)
	s.feed('\x1b[2;2H\x1b[sXY\x1b[3;4H\x1b[uZ')
	assert s.cells[1 * 5 + 1].ch == 'Z'
}

fn test_screen_osc_title_and_private_mode() {
	mut s := new_screen(4, 1)
	s.feed('\x1b]0;hello\x07\x1b[?25l')
	assert s.title == 'hello'
	assert !s.cursor_visible
	s.feed('\x1b[?25h')
	assert s.cursor_visible
}

fn test_screen_insert_and_delete_lines() {
	mut s := new_screen(3, 3)
	s.feed('\x1b[1;1Haa\x1b[2;1Hbb\x1b[3;1Hcc')
	s.feed('\x1b[2;1H\x1b[L')
	assert s.cells[1 * 3].ch == ' '
	assert s.cells[2 * 3].ch == 'b'
	s.feed('\x1b[2;1H\x1b[M')
	assert s.cells[1 * 3].ch == 'b'
}

fn test_screen_scroll_region() {
	mut s := new_screen(3, 3)
	s.feed('\x1b[2;3r')
	s.feed('\x1b[2;1HA\r\nB\r\nC\r\nD')
	assert s.cells[0].ch == ' '
	assert s.cells[1 * 3].ch == 'C'
	assert s.cells[2 * 3].ch == 'D'
}

fn test_wide_glyph_occupies_two_cells() {
	mut s := new_screen(4, 1)
	s.feed('你a')
	assert s.cells[0].ch == '你'
	assert s.cells[0].span == 2
	assert s.cells[1].span == 0
	assert s.cells[2].ch == 'a'
	assert s.render().contains('你a')
}

fn test_osc52_clipboard() {
	mut s := new_screen(2, 1)
	s.feed('\x1b]52;c;aGVsbG8=\x07')
	assert s.clipboard == 'hello'
}

fn test_cursor_style_and_private_modes() {
	mut s := new_screen(4, 1)
	s.feed('\x1b[?7l\x1b[?6h\x1b[?2004h\x1b[3 q')
	assert !s.autowrap
	assert s.origin_mode
	assert s.bracketed_paste
	assert s.cursor_style == 'bar'
}

fn test_mouse_modes_from_ansi() {
	mut s := new_screen(4, 1)
	s.feed('\x1b[?1000h\x1b[?1006h')
	assert s.mouse_reporting
	assert s.mouse_sgr
	s.feed('\x1b[?1000l')
	assert !s.mouse_reporting
}

fn test_extended_sgr_attributes() {
	mut s := new_screen(2, 1)
	s.feed('\x1b[1;2;5;9;38;5;42mX')
	c := s.cells[0]
	assert c.attrs & termkit.attr_bold != 0
	assert c.attrs & attr_faint != 0
	assert c.attrs & attr_blink != 0
	assert c.attrs & attr_strike != 0
	assert c.fg == '38;5;42'
	assert s.render().contains('\x1b[9m')
	s.feed('\x1b[22;25;29mY')
	assert s.cells[1].attrs & attr_blink == 0
	assert s.cells[1].attrs & attr_strike == 0
}

fn test_screen_dump_and_restore() {
	mut s := new_screen(3, 2)
	s.feed('abc\r\ndef')
	s.feed('ghi\r\n')
	snapshot := s.dump()
	mut restored := restore_screen(snapshot)
	assert restored.render() == s.render()
	assert restored.history.len == s.history.len
}
