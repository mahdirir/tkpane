# Install and setup

## Requirements

- V 0.5.2 or newer (`v version`).
- The `mahdirir.termkit` module.
- Windows 10+ with ConPTY support, or Linux/macOS with `forkpty`.
- A terminal that supports SGR colors and alternate screen (Windows Terminal,
  iTerm2, GNOME Terminal, Alacritty, etc.). Mouse features need SGR mouse
  reporting, enabled by tm through termkit.

## Install the dependency

```sh
v install mahdirir.termkit
```

## Build from source

```sh
git clone https://github.com/mahdirir/tm.git
cd tm
v build -o tm .
```

On Windows the output is `tm.exe`. Put it on your `PATH` if you want the
CLI commands available from any directory.

## First run

```sh
./tm
```

The app enters the alternate screen with one pane running a shell. Press
`Ctrl+Q` to quit and restore the terminal. `Ctrl+X` saves the session for the
next launch.

## Create a configuration file

```sh
tm config init
tm config show          # effective settings and bindings
tm config check         # validate values and bindings
```

The file lives at `~/.tm/config.toml`. Set `TM_CONFIG` to another
path. A minimal config:

```toml
[behavior]
shell = ""
poll_ms = 60
scrollback_lines = 2000

[keys]
split_vertical = "ctrl+b"
quit = "ctrl+q"
```

## Live daemon setup (optional)

The daemon owns the PTYs, so shells survive detach/attach.

```sh
tm server                       # terminal 1, stays running
tm attach-session               # terminal 2
```

The daemon writes its address to `~/.tm/server.json` and a shared secret
to `~/.tm/token`; clients read both automatically. Choose a free port
with `[behavior] daemon_port = 7331`. `tm new-session` stops a running
daemon.

## Verify the installation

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

On Linux, `bash run_wsl_test.sh` runs the scripted end-to-end check. On
Windows, `powershell -File scripts/daemon_e2e.ps1` exercises the control
server.
