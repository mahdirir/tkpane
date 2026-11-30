# API reference

Public API of each package. Types marked `pub mut` are mutable through the
public struct fields.

## config

- `struct Config { keys Keys, theme Theme, behavior Behavior, bindings map[string]string, prefix_bindings map[string]string }`
- `struct Keys`, `struct Theme`, `struct Behavior`
- `fn path() string` — config file path (`TKPANE_CONFIG` override)
- `fn load() Config` — load or fall back to defaults
- `fn save(cfg Config) !`
- `fn check(cfg Config) []string` — validation problems
- `fn describe(cfg Config) string` — effective settings for `config show`
- `fn example() string` — template written by `init_file`
- `fn init_file() !bool` — true when a file was created
- `fn (cfg Config) validated() Config`

## screen

- `struct Cell { ch, fg, bg string, attrs, span u8 }`
- `struct Screen` and `struct SavedScreen`
- `pub fn new_screen(cols, rows int) Screen`
- `pub fn restore_screen(d SavedScreen) Screen`
- `fn (mut s Screen) feed(data string)` — parse terminal output
- `fn (mut s Screen) put(text string)`, `resize`, `render`
- `fn (mut s Screen) scroll_up(n int)`, `scroll_down(n int)`, `reset_scroll`,
  `set_view_offset(value int)`
- `fn (s Screen) scrolled() int`, `history_len() int`, `plain_lines() []string`
- `fn (s Screen) dump() SavedScreen`
- Constants: `default_history`, `attr_faint`, `attr_blink`, `attr_hidden`,
  `attr_strike`.

The parser handles CSI cursor/editing/scroll commands, SGR (including 256-color
and truecolor), OSC titles and OSC 52 clipboard, DECSCUSR, private modes and
split UTF-8 sequences.

## tty

- `struct Pty` with `running bool`
- `pub fn (mut p Pty) start(command string, cols, rows int) !`
- `pub fn (mut p Pty) read_available() string`
- `pub fn (mut p Pty) write(data string)`
- `pub fn (mut p Pty) resize(cols, rows int)`
- `pub fn (mut p Pty) close()`
- `pub fn (p Pty) alive() bool`

## session

- `struct Pane`, `struct Session`, `struct SavedPane`, `struct SavedSession`
- Layout constants: `layout_tree`, `layout_even_h`, `layout_even_v`,
  `layout_main_h`, `layout_main_v`; split constants `split_horizontal`,
  `split_vertical`
- `fn new_session(cols, rows int) Session`
- `fn (mut s Session) split(direction int) bool`, `close() bool`
- `fn (mut s Session) focus_next()`, `focus_prev()`, `layout(area)`,
  `set_fraction(index int, value f32) bool`, `next_layout() int`,
  `swap_active(delta int)`
- `fn (s Session) rects(area) []layout.Rect`, `split_rect(index, area) ?Rect`,
  `fraction(index int) f32`, `snapshot() SavedSession`
- `fn restore(d SavedSession) Session`, `key_action(msg) string`

## persist

- `fn session_path() string`
- `fn save(s &session.Session) !`, `fn load() ?session.SavedSession`, `fn remove()`
- `fn queue_input(text string)`, `fn pending_input() string`,
  `fn clear_pending_input()`

## app

- `struct App`, `struct PollMsg`, `type ActionFn = fn (mut App) ?termkit.Cmd`
- `fn new_app(width, height int) App`
- `fn new_app_with_config(width, height int, cfg config.Config) App`
- `fn new_app_from_saved(width, height int, cfg config.Config, saved session.SavedSession) App`
- `fn (mut app App) register_action(name string, handler ActionFn)`
- `fn (mut app App) bind_key(key, action string)`
- `fn key_name(msg termkit.KeyMsg) string`
- `fn format_status(cfg config.Config, status string, pane, panes int) string`
- `fn (mut app App) init() termkit.Cmd`, `update(msg) (Model, Cmd)`, `view() string`
- Server helpers: `poll_now`, `send_to`, `resize_to`, `split_pane`,
  `close_pane`, `start_pane`

## proto

- `struct Request { cmd, text string, pane, cols, rows, token, client_id ... }`
- `struct Response { ok bool, text, title string, panes, clients int,
  notice, notice_text string }`
- `fn send(mut conn net.TcpConn, req Request) !`, `recv`, `send_response`
- `fn call(address string, req Request) !Response`, `call_with_token`
- Token helpers: `token_path`, `read_token`, `ensure_token`, `prepare_request`

## server

- `struct Addr { port, pid int }`, `struct Server`
- `fn address_path() string`, `write_address`, `read_address`, `remove_address`
- `fn alive() bool`, `fn start(cfg config.Config) !`
- `fn serve(cfg config.Config, saved ?session.SavedSession) !`
- `Server` methods: `new_server`, `client_count`, `connected_clients`,
  `track_client`, `prune`, `queue_notice`, `take_notice`, `request_shutdown`,
  `should_stop`, `close_panes`, `start_model`, `handle`

## client

- `struct Remote`, `fn new_remote(address string) Remote`,
  `new_remote_with_id(address, id string) Remote`
- `fn (m Remote) client_count() int`
- `fn run(address string)`

## tmux and cli

- `tmux.handle() bool` — recognizes tmux-style invocations and `-CC` control mode
- `cli.handle() bool` — handles all non-interactive CLI commands

## Example: custom action

```v ignore
import termkit
import tkpane.app

mut model := app.new_app(0, 0)
model.register_action('stamp', fn (mut target app.App) ?termkit.Cmd {
	target.status = 'stamp'
	return none
})
model.bind_key('ctrl+g', 'stamp')
```
