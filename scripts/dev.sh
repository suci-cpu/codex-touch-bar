#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-release}"
APP_NAME="CodexTouchBar"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_BUNDLE="$ROOT_DIR/dist/Codex Touch Bar.app"
APP_BINARY="$APP_BUNDLE/Contents/MacOS/CodexTouchBar"

if [[ "$MODE" == "release" ]]; then
    exec bash "$ROOT_DIR/scripts/test-release.sh" --build
fi

if [[ -d "$HOME/Downloads/Xcode-beta.app/Contents/Developer" ]]; then
    export DEVELOPER_DIR="${DEVELOPER_DIR:-$HOME/Downloads/Xcode-beta.app/Contents/Developer}"
fi
export COPYFILE_DISABLE=1

for pid in $(pgrep -x "$APP_NAME" || true); do
    if [[ "$(ps -p "$pid" -o comm= 2>/dev/null || true)" == "$APP_BINARY" ]]; then
        kill -TERM "$pid"
    fi
done
bash "$ROOT_DIR/scripts/build-app.sh"

open_app() {
    /usr/bin/open -n "$APP_BUNDLE"
}

case "$MODE" in
    run)
        open_app
        ;;
    --debug|debug)
        lldb -- "$APP_BINARY"
        ;;
    --logs|logs)
        open_app
        /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\""
        ;;
    --verify|verify)
        open_app
        for _ in {1..20}; do
            for pid in $(pgrep -x "$APP_NAME" || true); do
                if [[ "$(ps -p "$pid" -o comm= 2>/dev/null || true)" == "$APP_BINARY" ]]; then
                    echo "Verified running process: $APP_BINARY"
                    exit 0
                fi
            done
            sleep 0.1
        done
        echo "Process did not start: $APP_NAME" >&2
        exit 1
        ;;
    *)
        echo "usage: $0 [release|run|debug|logs|verify]" >&2
        exit 2
        ;;
esac
