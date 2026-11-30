# Contributing

## Development setup

```sh
v install mahdirir.termkit
git clone https://github.com/mahdirir/tkpane.git
cd tkpane
v build -o tkpane .
```

## Before submitting a change

1. Run `v fmt -w` on every V file you touched, then `v fmt -l .` (must be clean).
2. Run the package tests:
   `v test config`, `v test screen`, `v test session`, `v test app`,
   `v test proto`, `v test server`, `v test client`, `v test tmux`, `v test tty`.
3. Run an end-to-end check: `bash run_wsl_test.sh` on Linux or
   `powershell -File scripts/daemon_e2e.ps1` on Windows.
4. Keep platform-specific code inside `tty/`; keep `app` backend-agnostic.
5. Add a test for new behavior in the matching package's `*_test.v` file.

## Style

- One package per concern; avoid importing `app` from lower-level packages.
- Public functions and structs need a short `//` comment explaining intent.
- Do not shadow imported package names with local variables.
- Backend differences belong behind a small helper (see `enter_bytes()`).

## Documentation

Update `README.md` and the relevant file in `docs/` when behaviour, config
keys or APIs change. Add a `CHANGELOG.md` entry for user-visible changes.

## Reporting bugs

Include the OS and terminal, `v version`, the config file (with secrets
removed), the exact keys or commands used, and the expected versus actual
output. For rendering bugs, a capture from `script` (Linux/macOS) is useful.
