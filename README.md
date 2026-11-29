# tkpane

A small terminal multiplexer built as a real application on top of
[termkit](https://github.com/mahdirir/termkit). Each pane owns a genuine
pseudo-terminal with a shell, and output is parsed into a per-pane screen grid
and rendered through termkit's MVU runtime.

## Layout

The code is split into independent packages so each concern can be used or
replaced on its own:

| Package | Responsibility |
| --- | --- |
| `config/` | TOML configuration, defaults, validation and path resolution |
| `screen/` | Cell grid, ANSI/UTF-8 parser, scrollback and snapshotting |
| `tty/` | PTY abstraction with POSIX `forkpty` and Windows ConPTY backends |
| `session/` | Panes, split tree, layout and session snapshots |
| `persist/` | Session/key-queue files and CLI storage helpers |
| `app/` | termkit model, key/action registry, rendering, search, zoom and mouse |
| `proto/` | JSON-line control protocol shared by server and client |
| `server/` | Live daemon owning PTYs and answering control commands |
| `client/` | termkit attach client mirroring a live server session |
| `cli/` | tmux-shaped commands over the live server or saved sessions |
| `main.v` | Wiring: load config, attach or start, run the program |

## Configuration

Configuration lives in `~/.tkpane/config.toml`. Set `TKPANE_CONFIG` to use a
different path. Generate a commented example with `tkpane config init`, inspect
the effective settings with `tkpane config show`.

```toml
[keys]
split_vertical = "ctrl+b"
split_horizontal = "ctrl+v"
focus_next = "ctrl+n"
focus_prev = "ctrl+p"
close_pane = "ctrl+c"
rename = "ctrl+r"
detach = "ctrl+x"
quit = "ctrl+q"
scroll_up = "pgup"
scroll_down = "pgdown"
scroll_home = "home"
reload = ""                # optional; re-read config.toml at runtime
search = "ctrl+f"
zoom = "ctrl+z"
layout = "ctrl+l"
swap_next = "alt+n"
swap_prev = "alt+p"
prefix = ""                # optional tmux-style prefix key

[theme]
focused_border = "36"      # SGR parameters, e.g. "1;31"
unfocused_border = ""
status_fg = ""
status_bg = ""

[behavior]
shell = ""                 # empty: backend default (sh -i / cmd.exe)
poll_ms = 60
scrollback_lines = 2000
search_regex = false       # treat search text as a regular expression
alt_screen = true
mouse = true
split_fraction = 0.5
status_format = "{status}" # also {pane} and {panes}
daemon_port = 7331         # TCP port for the control server

[bindings]
"ctrl+t" = "split_v"       # key -> action name

# Optional prefix chords: press the prefix key, then a bound key.
[prefix_bindings]
"s" = "split_v"
```

Keys are written as `ctrl+x`, `alt+x` or the names reported by termkit
(`pgup`, `home`, `enter`, ...). An empty value removes the binding.

### Extending actions

Actions are registered by name, so new behaviour can be added without editing
the key handler:

```v ignore
mut model := app.new_app(0, 0)
model.register_action('my_action', fn (mut target app.App) ?termkit.Cmd {
    target.status = 'my action ran'
    return none
})
model.bind_key('ctrl+g', 'my_action')
```

Built-in names: `split_v`, `split_h`, `focus_next`, `focus_prev`, `close`,
`rename`, `detach`, `quit`, `scroll_up`, `scroll_down`, `scroll_home`,
`reload`, `search`, `zoom`, `layout`, `swap_next`, `swap_prev`, `prefix`.
The reload action re-reads bindings, theme, shell, scrollback and
status format immediately; `behavior.poll_ms` takes effect on next launch.

`tkpane config check` reports invalid values and conflicting key bindings;
`tkpane config show` prints the effective settings and bindings.

## Status and limits

Working prototype. Focused-pane splitting, resizable dividers, scrollback with
search, pane zoom, layout presets, prefix chords, renaming, OSC titles and
clipboard, wide CJK/emoji glyphs, mouse wheel scrolling, live command output
and a configurable status bar all work.

A live daemon (`tkpane server`) owns the PTYs and exposes a token-authenticated
JSON-line TCP control protocol; `tkpane attach-session` connects to it and
mirrors the session, so live shell processes survive detach/attach. Multiple
clients stay synchronized, including newly typed input. Without a daemon the
CLI falls back to file-based save/restore, which starts fresh shells.

A tmux-shaped compatibility layer accepts standard command names
(`tkpane tmux ls`, `send-keys`, `capture-pane`, ...) and a control mode
(`tkpane tmux -CC`) that emits `%begin`/`%end` blocks with `%output`,
`%layout-change` and `%pane-info`.

Limits: the wire protocol is a small tkpane-specific JSON subset, not the full
tmux protocol; control-mode layout is synthesized. Scrollback is capped per
pane by `behavior.scrollback_lines` (2000 by default). Changing `poll_ms`
takes effect on next launch.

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
| `PgUp` / `PgDn` or wheel | scroll back / forward through scrollback |
| `Home` | return to the live screen |
| `Ctrl+F` | search scrollback (Enter next match, Esc cancel) |
| `Ctrl+Z` | zoom / unzoom the focused pane |
| `Ctrl+L` | cycle layout preset |
| `Alt+N` / `Alt+P` | swap focused pane with next / previous |
| drag a pane border | resize the split with the mouse |
| other keys | forwarded to the focused shell |

All of these are configurable in `[keys]`.

## Install and run

```sh
v install mahdirir.termkit
v run .
```

The app enters the alternate screen (configurable). `Ctrl+Q` restores the
terminal on quit.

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
tkpane config init
tkpane config check
tkpane config show
tkpane server                 # run the live control server
tkpane tmux ls                # tmux-style command names
tkpane tmux -CC               # tmux-style control mode
```

With a server running, `list-sessions`, `capture-pane`, `send-keys`,
`split-window` and `kill-pane` talk to it over TCP; `attach-session` opens a
live client. Without one they operate on the saved session file.

## Tests

Each package has its own tests; run them from the repository root with a
single job per directory:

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

Platform-specific PTY tests run only on their own OS. `run_wsl_test.sh` is the
scripted Linux end-to-end check: it launches the app under `script`, runs a
command in two panes, and checks both outputs and a clean quit. On Windows,
`scripts/daemon_e2e.ps1` exercises the live control server end to end.
