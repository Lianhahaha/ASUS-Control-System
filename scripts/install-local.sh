#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_ID="asus-control-system"
BIN_DIR="${HOME}/.local/bin"
APPS_DIR="${HOME}/.local/share/applications"
ICONS_DIR="${HOME}/.local/share/icons/hicolor"
BIN_SRC="${ROOT}/src-tauri/target/release/${APP_ID}"

cd "$ROOT"

echo "==> Building optimized Elm UI"
./scripts/build-ui.sh --optimize

echo "==> Building release binary"
cargo tauri build --no-bundle

if [[ ! -x "$BIN_SRC" ]]; then
  echo "error: expected release binary at $BIN_SRC" >&2
  exit 1
fi

echo "==> Installing binary"
install -Dm755 "$BIN_SRC" "${BIN_DIR}/${APP_ID}"

echo "==> Installing icons"
install -Dm644 "${ROOT}/src-tauri/icons/32x32.png"      "${ICONS_DIR}/32x32/apps/${APP_ID}.png"
install -Dm644 "${ROOT}/src-tauri/icons/128x128.png"    "${ICONS_DIR}/128x128/apps/${APP_ID}.png"
install -Dm644 "${ROOT}/src-tauri/icons/128x128@2x.png" "${ICONS_DIR}/256x256/apps/${APP_ID}.png"
install -Dm644 "${ROOT}/src-tauri/icons/512x512.png"    "${ICONS_DIR}/512x512/apps/${APP_ID}.png"
install -Dm644 "${ROOT}/src-tauri/icons/icon.png"       "${ICONS_DIR}/1024x1024/apps/${APP_ID}.png"

echo "==> Installing desktop entry"
mkdir -p "$APPS_DIR"
cat > "${APPS_DIR}/${APP_ID}.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=ASUS Control System
GenericName=ASUS Laptop Control Center
Comment=Centralized ASUS laptop controls for Arch Linux
Exec="${BIN_DIR}/${APP_ID}"
Icon=${APP_ID}
Terminal=false
Categories=Settings;HardwareSettings;
Keywords=asus;asusctl;rgb;keyboard;display;battery;gpu;performance;arch;linux;
StartupNotify=true
StartupWMClass=${APP_ID}
EOF
chmod 644 "${APPS_DIR}/${APP_ID}.desktop"

if command -v desktop-file-validate >/dev/null 2>&1; then
  desktop-file-validate "${APPS_DIR}/${APP_ID}.desktop"
fi

if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database "${APPS_DIR}" >/dev/null 2>&1 || true
fi

if command -v kbuildsycoca6 >/dev/null 2>&1; then
  kbuildsycoca6 --noincremental >/dev/null 2>&1 || true
elif command -v kbuildsycoca5 >/dev/null 2>&1; then
  kbuildsycoca5 >/dev/null 2>&1 || true
fi

echo
echo "Installed ASUS Control System"
echo "  binary: ${BIN_DIR}/${APP_ID}"
echo "  entry:  ${APPS_DIR}/${APP_ID}.desktop"
echo
echo "Search for 'ASUS Control System' in the application launcher."
