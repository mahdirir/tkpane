# tm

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

## Install and run

Quickest (prebuilt binary):

```sh
# macOS / Linux
curl -fsSL https://raw.githubusercontent.com/mahdirir/tm/main/install.sh | bash

# Windows (PowerShell)
powershell -c "irm https://raw.githubusercontent.com/mahdirir/tm/main/install.ps1 | iex"
```

Pin a version or install directory with `TM_VERSION` / `TM_INSTALL`.

Build from source (requires V 0.5.2+):

```sh
git clone https://github.com/mahdirir/tm.git
cd tm
v install mahdirir.termkit
v build -o tm .
./tm
```

Or run without installing:

```sh
v install mahdirir.termkit
v run .
```

On Windows the binary is `tm.exe`. Generate a config file with `tm config
init`, then edit `~/.tm/config.toml`.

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
tm server                       # live control server
tm attach-session               # attach to it
tm list-sessions
tm capture-pane -p 0
tm send-keys 'echo hello'
tm split-window -h
tm kill-pane 1
tm config init|show|check|path
tm tmux ls                      # tmux-style aliases
tm tmux -CC                     # tmux-style control mode
```

## MCP server

`tm mcp` runs a Model Context Protocol server over stdio, so agents can read
and control tm like any MCP tool server. Add it to your client config:

```json
{
  "mcpServers": {
    "tm": { "command": "tm", "args": ["mcp"] }
  }
}
```

Exposed tools: `list_panes`, `capture_pane`, `send_keys`, `split_pane`,
`close_pane`, `focus_pane`, `resize`, `get_status`, `new_session`, `detach`.
Resources: `pane://<n>` for each pane's screen. The server starts a live
daemon automatically if one is not running.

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

`run_e2e.vsh` is the scripted end-to-end check. On Linux it launches the app
under `script`, runs a command in two panes, and checks both outputs and a
clean quit. On Windows it exercises the live control server end to end. Run
it with `v run run_e2e.vsh`.

## License

MIT. See [LICENSE](LICENSE).
