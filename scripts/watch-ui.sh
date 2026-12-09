#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
find ui/src -name '*.elm' | entr -r ./scripts/build-ui.sh
