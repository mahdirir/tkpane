# Configuration reference

Config path: `~/.tkpane/config.toml`, overridden by `TKPANE_CONFIG`.
Invalid files fall back to defaults; `tkpane config check` reports problems
and conflicting bindings.

## [keys]

Each value is a key name: `ctrl+x`, `alt+x`, or a termkit name such as
`pgup`, `pgdown`, `home`, `enter`, `esc`. An empty value removes the binding.

| Key | Default | Action |
| --- | --- | --- |
| `split_vertical` | `ctrl+b` | split focused pane vertically |
| `split_horizontal` | `ctrl+v` | split horizontally |
| `focus_next` | `ctrl+n` | focus next pane |
| `focus_prev` | `ctrl+p` | focus previous pane |
| `close_pane` | `ctrl+c` | close focused pane |
| `rename` | `ctrl+r` | rename focused pane |
| `detach` | `ctrl+x` | save and quit |
| `quit` | `ctrl+q` | quit and clear saved session |
| `scroll_up` | `pgup` | scroll back 5 lines |
| `scroll_down` | `pgdown` | scroll forward 5 lines |
| `scroll_home` | `home` | return to live screen |
| `reload` | empty | re-read config at runtime |
| `search` | `ctrl+f` | scrollback search |
| `zoom` | `ctrl+z` | zoom/unzoom |
| `layout` | `ctrl+l` | cycle layout preset |
| `swap_next` | `alt+n` | swap with next pane |
| `swap_prev` | `alt+p` | swap with previous pane |
| `prefix` | empty | tmux-style prefix key |

## [theme]

Values are SGR parameter strings, e.g. `"36"` or `"1;31"`. Empty means the
terminal default.

| Key | Default | Meaning |
| --- | --- | --- |
| `focused_border` | `36` | border color of the focused pane |
| `unfocused_border` | empty | border color of other panes |
| `status_fg` | empty | status bar foreground |
| `status_bg` | empty | status bar background |

## [behavior]

| Key | Default | Meaning |
| --- | --- | --- |
| `shell` | empty | pane command; empty uses `sh -i` / `cmd.exe` |
| `poll_ms` | `60` | PTY poll interval; takes effect on next launch |
| `scrollback_lines` | `2000` | max history lines per pane |
| `search_regex` | `false` | treat search text as a regex |
| `alt_screen` | `true` | use the terminal alternate screen |
| `mouse` | `true` | enable mouse tracking |
| `split_fraction` | `0.5` | initial ratio of a new split |
| `status_format` | `{status}` | status template; also `{pane}`, `{panes}` |
| `daemon_port` | `7331` | TCP port of the live control server |

## [bindings]

Extra key → action mappings. They override the built-in `[keys]` entries.

```toml
[bindings]
"ctrl+t" = "split_v"
```

Action names: `split_v`, `split_h`, `focus_next`, `focus_prev`, `close`,
`rename`, `detach`, `quit`, `scroll_up`, `scroll_down`, `scroll_home`,
`reload`, `search`, `zoom`, `layout`, `swap_next`, `swap_prev`, `prefix`.

## [prefix_bindings]

Used only after pressing the `prefix` key.

```toml
[keys]
prefix = "ctrl+a"

[prefix_bindings]
"s" = "split_v"
"n" = "focus_next"
```

## Full example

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
reload = ""
search = "ctrl+f"
zoom = "ctrl+z"
layout = "ctrl+l"
swap_next = "alt+n"
swap_prev = "alt+p"
prefix = ""

[theme]
focused_border = "36"
unfocused_border = ""
status_fg = ""
status_bg = ""

[behavior]
shell = ""
poll_ms = 60
scrollback_lines = 2000
search_regex = false
alt_screen = true
mouse = true
split_fraction = 0.5
status_format = "{status}"
daemon_port = 7331

[bindings]

[prefix_bindings]
```

Generate this automatically with `tkpane config init`.
