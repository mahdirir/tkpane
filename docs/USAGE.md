# Usage guide

## Panes and splits

- `Ctrl+B` splits the focused pane vertically; `Ctrl+V` splits horizontally.
- `Ctrl+N` / `Ctrl+P` cycle focus; `Ctrl+C` closes the focused pane.
- Drag a pane border with the mouse to resize a split.
- `Ctrl+L` cycles layout presets: tree, even-horizontal, even-vertical,
  main-horizontal, main-vertical.
- `Alt+N` / `Alt+P` swap the focused pane with its neighbour.
- `Ctrl+Z` zooms the focused pane to the whole window; press again to restore.
- Click a pane to focus it.

## Typing and commands

Everything not bound to an action is forwarded to the focused shell. Enter is
sent as CR on Windows (ConPTY) and LF on POSIX, matching each backend. Paste
works through termkit's bracketed-paste support.

## Scrollback and search

- `PgUp` / `PgDn` or the mouse wheel scroll 5 / 3 lines at a time.
- `Home` returns to the live screen.
- A scrollbar on each pane's right edge shows position; its thumb turns amber
  while scrolled and the status bar shows `scroll <pane>:<offset>`.
- `Ctrl+F` opens search. Type a pattern, press Enter for the next match and
  Esc to cancel. Set `[behavior] search_regex = true` for regex patterns.

## Titles, clipboard and mouse in apps

The pane title follows OSC 0/1/2 sequences from the child. `Ctrl+R` sets a
user title. OSC 52 clipboard writes are stored in the screen state. When an
app enables mouse reporting (`?1000`, `?1002`, `?1003`, optionally `?1006`),
clicks, drags and wheel events are forwarded to that pane.

## Detach and attach

- `Ctrl+X` saves panes, screens, scrollback, layout and titles to
  `~/.tkpane/session.json`, closes the PTYs and quits.
- Launching `tkpane` again restores that session with fresh shells.
- With `tkpane server` running, use `tkpane attach-session` instead: the
  server keeps the PTYs alive, so the same shell processes are still there.

## CLI commands

| Command | Meaning |
| --- | --- |
| `new-session` | create a fresh saved session (or stop a live server) |
| `server` | run the live control server in the foreground |
| `attach-session` | attach to a live server, or start the local UI |
| `list-sessions` | list saved or live sessions |
| `capture-pane [-p] [n]` | print a pane's screen (`-p` strips ANSI) |
| `send-keys <text>` | send keys to the focused pane |
| `split-window [-h|-v] [n]` | split a pane |
| `kill-pane [n]` | close a pane |
| `config init|path|show|check` | manage the TOML config |
| `help` | show usage |

## tmux-style interface

`tkpane tmux <command>` accepts common tmux names and aliases: `ls`,
`new-session`, `attach-session`, `capture-pane`, `send-keys`, `split-window`,
`kill-pane`, `kill-server`, `rename-window`, `select-pane`, `display-message`
and `list-panes`. A copy or symlink named `tmux` works too.

`tkpane tmux -CC` starts control mode: it emits `%begin`/`%end` blocks with
`%output`, `%layout-change` and `%pane-info` lines, refreshed every 500 ms.
On stdin, `send-keys <text>` and `detach` are recognized.

## Prefix chords

Set `[keys] prefix = "ctrl+a"` and define `[prefix_bindings]`, e.g. `"s" =
"split_v"`. Pressing the prefix key consumes that key; the next key is looked
up in the prefix map. It stays unbound by default so shell shortcuts keep
working.
