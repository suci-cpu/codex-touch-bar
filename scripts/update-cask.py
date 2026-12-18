#!/usr/bin/env python3
"""Pin the exact release archives, or check that the checked-in cask matches."""
import argparse
import hashlib
import plistlib
import re
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--check", action="store_true")
args = parser.parse_args()
root = Path(__file__).resolve().parent.parent
version = plistlib.loads((root / "Resources/Info.plist").read_bytes())["CFBundleShortVersionString"]
if not re.fullmatch(r"[0-9]+(?:\.[0-9]+){2}", version):
    raise SystemExit("Invalid marketing version")
cask = root / "Casks/codex-touch-bar.rb"
text = cask.read_text()
new = text
for pattern, value in [(r'^(  version )"[^"]+"', version)] + [
    (rf'^(  sha256 {name}: +|         {name}: +)"[^"]+"',
     hashlib.sha256((root / "release" / f"Codex-Touch-Bar-{version}-macos-{arch}.zip").read_bytes()).hexdigest())
    for name, arch in [("arm", "arm64"), ("intel", "x86_64")]
]:
    new, count = re.subn(pattern, lambda m: f'{m[1]}"{value}"', new, flags=re.MULTILINE)
    if count != 1:
        raise SystemExit("Unexpected cask layout; review manually")
if args.check and text != new:
    raise SystemExit("Cask version or SHA-256 differs from release archives")
if not args.check and text != new:
    cask.write_text(new)
print(f"Cask checked against both {version} ZIPs")
