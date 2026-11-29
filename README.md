# tkpane

A small terminal multiplexer built as a real application on top of
[termkit](https://github.com/mahdirir/termkit). Each pane owns a genuine
pseudo-terminal with a shell, and output is parsed into a per-pane screen grid
and rendered through termkit's MVU runtime.

## Status

Working prototype. Both POSIX (`forkpty` with an interactive shell) and Windows
(ConPTY) backends are implemented. Keyboard commands, focused-pane splitting,
resizable dividers, scrollback, renaming, OSC titles, live command output and a
status bar work. Sessions can be detached and reattached, with a small
tmux-shaped CLI.

Limits: a detached session restores panes, screens, scrollback and layout but
starts fresh shell processes — live child processes are not preserved. The CLI
is file-based and has no live server/control protocol. Scrollback is capped at
2000 lines per pane.

## Keys

| Key | Action |
| --- | --- |
| `Ctrl+B` | split the focused pane vertically |
| `Ctrl+V` | split the focused pane horizontally |
| `Ctrl+N` / `Ctrl+P` | focus next / previous pane |
| `Ctrl+C` | close the focused pane |
| `Ctrl+R` | rename the focused pane |
| `Ctrl+X` | detach (save the session and quit) |
| `Ctrl+Q` | quit (clears the saved session) |
| `PgUp` / `PgDn` | scroll back / forward through scrollback |
| `Home` | return to the live screen |
| drag a pane border | resize the split with the mouse |
| other keys | forwarded to the focused shell |

## Install and run

```sh
v install mahdirir.termkit
v run .
```

The app enters the alternate screen. `Ctrl+Q` restores the terminal on quit.

A detached session is loaded automatically on the next launch. The CLI works
on the saved session file:

```sh
tkpane new-session
tkpane list-sessions
tkpane split-window -h
tkpane capture-pane -p 0
tkpane send-keys 'echo hello'
tkpane attach-session
tkpane kill-pane 1
```

## Tests

```sh
v -silent test .
```

Platform-specific PTY tests run only on their own OS. The scripted end-to-end
check for Linux is in `run_wsl_test.sh`; it launches the app under `script`,
runs a command in two panes, and checks both outputs and a clean quit.

## How it works

- `session.v` holds the panes, split directions and split fractions; `rects()`
  derives the tile layout deterministically and `split_rect()` locates a
  divider for mouse resizing.
- `ansi.v` and `screen.v` parse child output into a cell grid with scrollback,
  CSI cursor/editing/scroll commands, SGR colors (including 256-color and
  truecolor), OSC titles and split UTF-8 sequences.
- `pty_nix.c.v` uses `forkpty`; `pty_windows.c.v` uses ConPTY with Win32 pipe
  handles and runtime-resolved ConPTY entry points.
- `app.v` is the termkit `Model`; a 60 ms `every` command polls each PTY
  without blocking the frame loop.
- `persist.v` snapshots sessions to `~/.tkpane/session.json`; `cli.v` exposes
  the tmux-shaped commands over that file.
