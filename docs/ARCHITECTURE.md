# Architecture

tkpane is split into small V packages. `main.v` only wires them together.

| Package | Responsibility |
| --- | --- |
| `config` | TOML loading, defaults, validation, path resolution |
| `screen` | cell grid, ANSI/UTF-8 parser, scrollback, snapshots |
| `tty` | PTY API with POSIX `forkpty` and Windows ConPTY backends |
| `session` | panes, split tree, layout presets, session snapshots |
| `persist` | session and key-queue files |
| `app` | termkit model, action registry, rendering, mouse, search |
| `proto` | JSON-line control protocol and auth token helpers |
| `server` | live daemon owning PTYs |
| `client` | termkit attach client mirroring a server session |
| `tmux` | tmux-style command aliases and control mode |
| `cli` | command-line entry points over server or saved session |

## Data flow

1. termkit delivers `KeyMsg`, `MouseMsg`, `WindowSizeMsg` and timer messages.
2. `app.update` resolves a key name through the binding map to an action name,
   then through the action registry to a handler. Unbound text is forwarded to
   the focused pane's PTY.
3. A 60 ms timer polls every PTY. Output is fed to the pane's `Screen`, which
   parses ANSI/UTF-8, maintains the cell grid, scrollback, title and modes.
4. `app.view` builds a character grid: borders, titles, pane content, a
   scrollbar, a blinking cursor and the status bar. termkit diffs it into
   escape sequences.
5. When the daemon is used, `server` owns the `App` model and PTYs; `client`
   polls `view` over the control protocol and sends keys back.

## Screen model

Cells carry a `span`: 1 for a normal glyph, 2 for a wide CJK/emoji glyph and 0
for its continuation column. `render()` skips continuations, so one visible
column maps to one cell. Scrollback is a bounded list of rows; `view_offset`
selects history or live rows, and `plain_lines()` returns text for search and
capture.

## Layout

`Session.rects(area)` derives one rectangle per pane. The default `tree`
layout repeatedly splits the first rectangle; presets (even/main,
horizontal/vertical) ignore the split tree. `layout()` sizes every pane's
screen to the rectangle interior (borders and scrollbar excluded), and resizes
the PTY to match.

## Control protocol

The daemon listens on `127.0.0.1:<daemon_port>`. Each request is one JSON line
with `cmd`, optional `pane`, `text`, `cols`, `rows`, `token` and `client_id`.
Responses carry `ok`, `text`, `panes`, `title`, `clients` and optional notices.
A random token in `~/.tkpane/token` authenticates requests; it is never
printed. Commands include `view`, `capture`, `list`, `send`, `split_v`,
`split_h`, `close`, `resize`, `clients` and `kill`.

## Extension points

- `App.register_action(name, fn)` plus `bind_key` or `[bindings]` adds new
  behaviour without editing the key handler.
- `Screen` can be fed and inspected without a PTY, so new parsers are testable.
- `tty.Pty` is the only platform-specific layer; both backends share one API.
- The control protocol is a flat JSON struct, easy to extend with new commands.
