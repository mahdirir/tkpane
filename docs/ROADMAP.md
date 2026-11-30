# Roadmap

## Delivered

- PTY backends: POSIX `forkpty` and Windows ConPTY.
- Focused pane splitting, resizable dividers, five layout presets, pane swapping.
- Scrollback with search (literal/regex), scrollbar, mouse wheel and status indicator.
- Pane zoom, renaming, OSC titles, OSC 52 clipboard, blinking cursor.
- Wide CJK/emoji glyphs, extended SGR attributes, private modes, DECSCUSR.
- Click-to-focus and SGR mouse forwarding to child applications.
- TOML configuration with validated keys, theme, behavior and custom bindings.
- Live TCP control daemon with auth token, multi-client sync and graceful shutdown.
- tmux-style CLI aliases and a `-CC` control-mode subset.
- Per-package tests plus Linux and Windows end-to-end scripts.

## Known limits

- The control protocol is tkpane-specific JSON, not the full tmux wire protocol;
  control-mode layout data is synthesized.
- `behavior.poll_ms` is read at startup; changing it needs a restart.
- File-based attach (no daemon) starts fresh shells; live processes need the daemon.
- Scrollback is capped per pane by `behavior.scrollback_lines`.

## Candidate next steps

1. Full tmux control protocol parity (real pane IDs, layout strings, event pushes).
2. TLS or named-pipe transport for the control server, with per-client tokens.
3. Named, user-defined layout presets and saved workspace templates.
4. Plugin actions loaded from configuration (e.g. Lua or small V scripts).
5. Scrollback search with match highlighting in the grid.
6. Session sharing: read-only observers and synchronized focus across clients.
7. Shell integration for per-command timestamps and semantic markers.
8. Packaging: Scoop/Homebrew formulas and prebuilt release binaries.

Contributions to any of these are welcome; see [CONTRIBUTING.md](CONTRIBUTING.md).
