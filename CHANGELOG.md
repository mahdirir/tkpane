# Changelog

## Unreleased

- Expanded mouse support: click-to-focus and SGR mouse forwarding to child apps.
- Fixed pane geometry so the bottom prompt line is always rendered.
- Added a blinking block cursor and a scrollbar with position indicator.
- Fixed Enter handling per PTY backend (CR on Windows, LF on POSIX).
- Fixed duplicate character input caused by forwarding key release events.
- Added documentation set under `docs/`.

## 0.1.0

- Initial PTY multiplexer with termkit MVU runtime.
- POSIX `forkpty` and Windows ConPTY backends.
- Cell grid with ANSI parsing, UTF-8, SGR colors and scrollback.
- Focused-pane splits, draggable dividers and layout presets.
- TOML configuration with custom key bindings and actions.
- Live control daemon, attach client and tmux-style CLI.
