#!/usr/bin/env bash
# Zoo one-line installer (macOS arm64/x86_64 & Linux x86_64)
# Usage: curl -fsSL https://raw.githubusercontent.com/aldoalmeida/zoo-releases/main/install.sh | sh
if [ -z "${BASH_VERSION:-}" ] || (shopt -oq posix) 2>/dev/null; then
  unset POSIXLY_CORRECT
  exec bash +o posix "$0" "$@"
fi
set -euo pipefail

REPO="${ZOO_RELEASE_REPO:-aldoalmeida/zoo-releases}"
BIN_DIR="${ZOO_BIN_DIR:-$HOME/.local/bin}"
HOST="${ZOO_HOST:-127.0.0.1}"
PORT="${ZOO_PORT:-7420}"

OS="$(uname -s)"
ARCH="$(uname -m)"
case "$OS" in
  Darwin) OS_NAME="darwin" ;;
  Linux) OS_NAME="linux" ;;
  *) echo "Unsupported OS: $OS" >&2; exit 1 ;;
esac
case "$ARCH" in
  arm64|aarch64) ARCH_NAME="arm64" ;;
  x86_64|amd64) ARCH_NAME="x86_64" ;;
  *) echo "Unsupported architecture: $ARCH" >&2; exit 1 ;;
esac

ASSET="zoo-${OS_NAME}-${ARCH_NAME}.tar.gz"
BASE_URL="https://github.com/${REPO}/releases/latest/download"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "==> Downloading ${ASSET} from ${REPO}..."
curl -fsSL "${BASE_URL}/${ASSET}" -o "${TMP_DIR}/${ASSET}"

if curl -fsSL "${BASE_URL}/SHA256SUMS.txt" -o "${TMP_DIR}/SHA256SUMS.txt" 2>/dev/null; then
  EXPECTED="$(awk -v a="$ASSET" '$2 == a || $2 == "*"a {print $1; exit}' "${TMP_DIR}/SHA256SUMS.txt")"
  if [ -n "$EXPECTED" ]; then
    if command -v shasum >/dev/null 2>&1; then
      ACTUAL="$(shasum -a 256 "${TMP_DIR}/${ASSET}" | awk '{print $1}')"
    else
      ACTUAL="$(sha256sum "${TMP_DIR}/${ASSET}" | awk '{print $1}')"
    fi
    if [ "$ACTUAL" != "$EXPECTED" ]; then
      echo "Checksum mismatch! Expected ${EXPECTED}, got ${ACTUAL}" >&2
      exit 1
    fi
    echo "    SHA-256 verified."
  fi
fi

tar -xzf "${TMP_DIR}/${ASSET}" -C "${TMP_DIR}"
mkdir -p "${BIN_DIR}"
install -m 0755 "${TMP_DIR}/zoo" "${BIN_DIR}/zoo.new"
mv -f "${BIN_DIR}/zoo.new" "${BIN_DIR}/zoo"
echo "    Installed ${BIN_DIR}/zoo ($("${BIN_DIR}/zoo" --version))"

if [ "$OS" = "Darwin" ]; then
  PLIST_DIR="${HOME}/Library/LaunchAgents"
  PLIST="${PLIST_DIR}/com.zoo.service.plist"
  LOG_DIR="${HOME}/Library/Logs/zoo"
  mkdir -p "$PLIST_DIR" "$LOG_DIR"
  cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.zoo.service</string>
  <key>ProgramArguments</key>
  <array>
    <string>${BIN_DIR}/zoo</string>
    <string>serve</string>
    <string>--host</string>
    <string>${HOST}</string>
    <string>--port</string>
    <string>${PORT}</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>StandardOutPath</key>
  <string>${LOG_DIR}/zoo.out.log</string>
  <key>StandardErrorPath</key>
  <string>${LOG_DIR}/zoo.err.log</string>
</dict>
</plist>
EOF
  UID_NUM="$(id -u)"
  launchctl bootout "gui/${UID_NUM}" "$PLIST" 2>/dev/null || true
  launchctl bootstrap "gui/${UID_NUM}" "$PLIST"
  launchctl kickstart -k "gui/${UID_NUM}/com.zoo.service"
  echo "==> Zoo is running at https://${HOST}:${PORT}"
elif [ "$OS" = "Linux" ] && command -v systemctl >/dev/null 2>&1; then
  UNIT_DIR="${HOME}/.config/systemd/user"
  mkdir -p "$UNIT_DIR"
  cat > "${UNIT_DIR}/zoo.service" <<EOF
[Unit]
Description=Zoo Multi-Agent Workspace
After=network-online.target

[Service]
ExecStart=${BIN_DIR}/zoo serve --host ${HOST} --port ${PORT}
Restart=always
RestartSec=2

[Install]
WantedBy=default.target
EOF
  systemctl --user daemon-reload
  systemctl --user enable --now zoo.service
  systemctl --user restart zoo.service
  echo "==> Zoo is running at https://${HOST}:${PORT}"
fi

case ":${PATH}:" in
  *":${BIN_DIR}:"*) ;;
  *) echo "Note: add ${BIN_DIR} to your PATH to run 'zoo' and 'zoo update' directly." ;;
esac
