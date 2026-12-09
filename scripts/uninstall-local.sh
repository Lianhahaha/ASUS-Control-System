#!/usr/bin/env bash
set -euo pipefail

APP_ID="asus-control-system"

rm -f "${HOME}/.local/bin/${APP_ID}"
rm -f "${HOME}/.local/share/applications/${APP_ID}.desktop"
find "${HOME}/.local/share/icons/hicolor" -type f -name "${APP_ID}.png" -delete 2>/dev/null || true

if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database "${HOME}/.local/share/applications" >/dev/null 2>&1 || true
fi

if command -v kbuildsycoca6 >/dev/null 2>&1; then
  kbuildsycoca6 --noincremental >/dev/null 2>&1 || true
elif command -v kbuildsycoca5 >/dev/null 2>&1; then
  kbuildsycoca5 >/dev/null 2>&1 || true
fi

echo "Removed ${APP_ID}"
