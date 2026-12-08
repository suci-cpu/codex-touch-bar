#!/usr/bin/env bash
# Print only the public half of the local release signing key.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ -n "${CODEX_TOUCH_BAR_SPARKLE_KEY_FILE:-}" ]]; then
    xcrun swift "$ROOT/scripts/update-key-public.swift" "$CODEX_TOUCH_BAR_SPARKLE_KEY_FILE"
else
    TOOL="$ROOT/.build/artifacts/sparkle/Sparkle/bin/generate_keys"
    if [[ ! -x "$TOOL" ]]; then
        (cd "$ROOT" && swift package resolve >&2)
    fi
    ACCOUNT="${CODEX_TOUCH_BAR_UPDATE_KEY_ACCOUNT:-io.github.suci-cpu.CodexTouchBar.updates}"
    "$TOOL" --account "$ACCOUNT" -p
fi
