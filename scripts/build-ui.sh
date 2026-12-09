#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../ui"
exec elm make src/Main.elm --output=ui.js "$@"
