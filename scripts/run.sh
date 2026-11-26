#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$HOME/Applications/Kafinat.app"

bash "$ROOT_DIR/scripts/build.sh"

if [[ "${RESTART:-0}" == "1" ]] && pgrep -x Kafinat >/dev/null 2>&1; then
    pkill -TERM -x Kafinat 2>/dev/null || true
    sleep 0.2
fi

if [[ "${1:-}" == "--foreground" ]]; then
    exec "$APP_DIR/Contents/MacOS/Kafinat"
else
    open "$APP_DIR"
fi
