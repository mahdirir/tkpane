#!/usr/bin/env bash
set -euo pipefail

# tm installer — https://github.com/mahdirir/tm
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/mahdirir/tm/main/install.sh | bash
#   TM_VERSION=v0.1.0 curl -fsSL ... | bash
#   TM_INSTALL=/usr/local/bin curl -fsSL ... | bash

REPO="mahdirir/tm"
INSTALL_DIR="${TM_INSTALL:-$HOME/.tm/bin}"

case "$(uname -s)" in
    Linux)   OS=linux ;;
    Darwin)  OS=darwin ;;
    *) echo "tm: unsupported OS: $(uname -s)" >&2; exit 1 ;;
esac

case "$(uname -m)" in
    x86_64|amd64)  ARCH=x64 ;;
    arm64|aarch64)  ARCH=arm64 ;;
    *) echo "tm: unsupported architecture: $(uname -m)" >&2; exit 1 ;;
esac

if [ "$OS" = "darwin" ] && [ "$ARCH" = "x64" ]; then
    echo "tm: Intel macOS is not shipped as a prebuilt binary yet; build from source:" >&2
    echo "    git clone https://github.com/${REPO}.git && cd tm && v build -o tm ." >&2
    exit 1
fi
if [ "$OS" = "linux" ] && [ "$ARCH" = "arm64" ]; then
    echo "tm: Linux arm64 is not shipped as a prebuilt binary yet; build from source:" >&2
    echo "    git clone https://github.com/${REPO}.git && cd tm && v build -o tm ." >&2
    exit 1
fi

VERSION="${TM_VERSION:-latest}"
if [ "$VERSION" = "latest" ]; then
    URL="https://github.com/${REPO}/releases/latest/download/tm-${OS}-${ARCH}"
else
    URL="https://github.com/${REPO}/releases/download/${VERSION}/tm-${OS}-${ARCH}"
fi

mkdir -p "$INSTALL_DIR"
TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT

echo "Downloading tm from ${URL}..."
curl -fsSL "$URL" -o "$TMP"
chmod +x "$TMP"
mv -f "$TMP" "$INSTALL_DIR/tm"
trap - EXIT

echo "Installed tm to ${INSTALL_DIR}/tm"
case ":$PATH:" in
    *":${INSTALL_DIR}:"*) ;;
    *) echo "Add it to your PATH:  export PATH=\"${INSTALL_DIR}:\$PATH\"" ;;
esac
