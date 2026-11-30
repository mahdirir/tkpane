# tkpane

A terminal multiplexer for Windows and Linux, built as a real application on
top of [termkit](https://github.com/mahdirir/termkit). Every pane owns a
genuine pseudo-terminal with an interactive shell; output is parsed into a
per-pane cell grid, rendered through termkit's MVU runtime, and kept in
scrollback.

## Features

- Real PTYs: `forkpty` on POSIX, ConPTY on Windows.
- Focused-pane splits, draggable dividers, five layout presets and pane swapping.
- Scrollback with search (literal or regex), a scrollbar, and mouse wheel scrolling.
- Pane zoom, renaming, OSC window titles, OSC 52 clipboard and wide CJK/emoji glyphs.
- A blinking block cursor, mouse click-to-focus and SGR mouse forwarding to child apps.
- TOML configuration for keys, theme, shell, polling, scrollback and daemon port.
- Live daemon with a token-authenticated TCP control protocol and a tmux-style CLI.
- Detach/attach that preserves live shell processes when the daemon is running.

## Quick start

```sh
v install mahdirir.termkit
v run .
```

Or build a standalone binary:

```sh
v build -o tkpane .
./tkpane
```

On Windows, `tkpane.exe` works the same way. Generate a config file with
`tkpane config init`, then edit `~/.tkpane/config.toml`.

## Keys

| Key | Action |
| --- | --- |
| `Ctrl+B` / `Ctrl+V` | split the focused pane vertically / horizontally |
| `Ctrl+N` / `Ctrl+P` | focus next / previous pane |
| `Ctrl+C` | close the focused pane |
| `Ctrl+R` | rename the focused pane |
| `Ctrl+X` | detach · `Ctrl+Q` quit |
| `PgUp` / `PgDn`, wheel | scrollback · `Home` returns to live |
| `Ctrl+F` | search scrollback (Enter: next, Esc: cancel) |
| `Ctrl+Z` | zoom/unzoom · `Ctrl+L` cycle layout |
| `Alt+N` / `Alt+P` | swap with next/previous pane |
| click / drag border | focus a pane / resize a split |
| `Ctrl+T` | custom `split_v` binding from the example config |

Every binding is configurable; see [docs/CONFIG.md](docs/CONFIG.md).

## Commands

```sh
tkpane server                       # live control server
tkpane attach-session               # attach to it
tkpane list-sessions
tkpane capture-pane -p 0
tkpane send-keys 'echo hello'
tkpane split-window -h
tkpane kill-pane 1
tkpane config init|show|check|path
tkpane tmux ls                      # tmux-style aliases
tkpane tmux -CC                     # tmux-style control mode
```

Without a running server, session commands operate on the saved session file
and attaching starts fresh shells.

## Documentation

- [Install and setup](docs/INSTALL.md)
- [Usage guide](docs/USAGE.md)
- [Configuration reference](docs/CONFIG.md)
- [Architecture](docs/ARCHITECTURE.md)
- [API reference](docs/API.md)
- [Roadmap](docs/ROADMAP.md)
- [Troubleshooting](docs/TROUBLESHOOTING.md)
- [Contributing](docs/CONTRIBUTING.md)
- [Changelog](CHANGELOG.md)

## Tests

```sh
v test config
v test screen
v test session
v test app
v test proto
v test server
v test client
v test tmux
v test tty
```

`run_wsl_test.sh` is the scripted Linux end-to-end check. On Windows,
`scripts/daemon_e2e.ps1` exercises the live control server.

## License

MIT. See [LICENSE](LICENSE).
