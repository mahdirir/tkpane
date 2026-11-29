# tkpane

A small terminal multiplexer built as a real application on top of
[termkit](https://github.com/mahdirir/termkit). Each pane owns a genuine
pseudo-terminal with a shell, and output is parsed into a per-pane screen grid
and rendered through termkit's MVU runtime.

## Status

Working prototype. Both POSIX (`forkpty`) and Windows (ConPTY) backends are
implemented. Keyboard commands, split panes, focus cycling, renaming, live
command output and a status bar work. Scrollback, mouse resizing, detach/attach
and tmux protocol compatibility are not implemented.

## Keys

| Key | Action |
| --- | --- |
| `Ctrl+B` | split the first pane vertically |
| `Ctrl+V` | split the first pane horizontally |
| `Ctrl+N` / `Ctrl+P` | focus next / previous pane |
| `Ctrl+C` | close the focused pane |
| `Ctrl+R` | rename the focused pane |
| `Ctrl+Q` | quit |
| other keys | forwarded to the focused shell |

## Install and run

```sh
v install mahdirir.termkit
v run .
```

The app enters the alternate screen. `Ctrl+Q` restores the terminal on quit.

## Tests

```sh
v -silent test .
```

Platform-specific PTY tests run only on their own OS. A scripted end-to-end
check for Linux is in `run_wsl_test.sh`; it launches the app under `script`,
runs a command, splits a pane and checks command output, split visibility and
a clean quit.

## How it works

- `session.v` holds the pane list and split directions; `rects()` derives the
  tile layout deterministically.
- `ansi.v` and `screen.v` parse child output into a cell grid, including CSI
  cursor movement, erase, SGR colors and split UTF-8 sequences.
- `pty_nix.c.v` uses `forkpty`; `pty_windows.c.v` uses ConPTY with Win32 pipe
  handles and runtime-resolved ConPTY entry points.
- `app.v` is the termkit `Model`; a 60 ms `every` command polls each PTY
  without blocking the frame loop.
