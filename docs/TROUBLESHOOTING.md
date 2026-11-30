# Troubleshooting

## Garbled output or missing colors

Check that the terminal supports SGR colors. tkpane emits color codes through
termkit; a basic terminal may show escape codes literally. Use Windows
Terminal, iTerm2, GNOME Terminal or Alacritty.

## Characters typed twice

This was a bug where both key-down and key-up events were forwarded. Only
press events are handled now. If you still see it, check that the client and
server binaries are current.

## Enter does not run a command

Enter is sent as CR on Windows and LF on POSIX. If you connect a POSIX client
to a Windows daemon, the server normalizes LF to CR before writing to ConPTY.

## No visible cursor

The focused pane draws a blinking inverse-video cell at the shell's cursor.
Apps can hide it with `?25l`; tkpane honours that. It is also hidden while you
are scrolled back — press `Home` to return live.

## Scrolling does nothing

Scrollback only exists once output has pushed lines off the top of a pane.
Run `seq 1 60` to generate history. The thumb sits at the bottom while live
and turns amber when scrolled; the status bar shows `scroll <pane>:<offset>`.

## Mouse does not work in vim/htop

The child must enable mouse reporting. tkpane detects `?1000`/`?1002`/`?1003`
and forwards SGR events. Some apps need `set mouse=a` in their config. If your
terminal does not support SGR mouse, disable `[behavior] mouse` and use the
keyboard.

## `v test app` appears to hang

Earlier versions leaked ConPTY children that held the test runner's output
pipe open. The tests now close every PTY before returning; `v test app`
completes normally.

## Windows build warning about `InitializeProcThreadAttributeList`

The compiler may try `tcc` first, fail on that symbol and regenerate with GCC.
This is expected; the GCC build works. Install MinGW/GCC if you do not have it.

## Daemon will not start

- Check `[behavior] daemon_port` is free.
- Stale state: remove `~/.tkpane/server.json` and restart.
- Address and token files are written under `~/.tkpane/`; make sure the
  directory is writable.

## Config changes do not take effect

`tkpane config check` reports invalid values. Use `tkpane config show` to see
effective settings. The `reload` action re-reads bindings, theme, shell,
scrollback and status format; `poll_ms` requires a restart.

## Cannot quit the attach client

Press `Ctrl+Q` in the client to detach without killing the server. `tkpane
new-session` stops a live server.
