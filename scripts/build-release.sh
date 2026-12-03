#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SIGN_UPDATES=false
if [[ $# -gt 0 ]]; then
    [[ $# -eq 1 && "$1" == "--sign-updates" ]] || {
        echo "usage: $0 [--sign-updates]" >&2; exit 2;
    }
    SIGN_UPDATES=true
fi
VERSION="$(plutil -extract CFBundleShortVersionString raw "$ROOT/Resources/Info.plist")"
if [[ "$SIGN_UPDATES" == true ]]; then
    if ! plutil -extract SUFeedURL raw "$ROOT/Resources/Info.plist" >/dev/null 2>&1 ||
       ! plutil -extract SUPublicEDKey raw "$ROOT/Resources/Info.plist" >/dev/null 2>&1; then
        echo "Configure the release feed and its public key before signing updates." >&2
        exit 2
    fi
fi
OUTPUT="$ROOT/release"
mkdir -p "$OUTPUT"
# Rebuilt archives have new bytes. Never leave a feed advertising an old signature.
rm -f "$OUTPUT/appcast-arm64.xml" "$OUTPUT/appcast-x86_64.xml"

for architecture in arm64 x86_64; do
    bash "$ROOT/scripts/build-app.sh" --arch "$architecture"
    cp "$ROOT/dist/$architecture/Codex-Touch-Bar.zip" \
        "$OUTPUT/Codex-Touch-Bar-$VERSION-macos-$architecture.zip"
done

cd "$OUTPUT"
shasum -a 256 "Codex-Touch-Bar-$VERSION-macos-arm64.zip" \
    "Codex-Touch-Bar-$VERSION-macos-x86_64.zip" > SHA256SUMS
shasum -a 256 -c SHA256SUMS
echo "Release archives and checksums: $OUTPUT"
if [[ "$SIGN_UPDATES" == true ]]; then
    bash "$ROOT/scripts/generate-appcast.sh"
fi
