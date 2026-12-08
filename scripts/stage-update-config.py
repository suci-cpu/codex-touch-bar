#!/usr/bin/env python3
"""Set a per-architecture Sparkle feed on the staged app, never on source files."""
import argparse
import base64
import binascii
import os
from pathlib import Path
import plistlib
from urllib.parse import urlsplit, urlunsplit

RELEASE_FEED = "https://github.com/suci-cpu/codex-touch-bar/releases/latest/download"


def update_configuration(info, architecture, public_key=None):
    feed = info.get("SUFeedURL")
    key = info.get("SUPublicEDKey")
    if public_key is not None:
        if key is not None and key != public_key:
            raise ValueError("Release signing key does not match the configured public key")
        key = public_key
        feed = feed or RELEASE_FEED + "/appcast.xml"
    if feed is None and key is None:
        return None
    if not isinstance(feed, str) or not isinstance(key, str):
        raise ValueError("A Sparkle feed and public key must be configured together")
    try:
        decoded = base64.b64decode(key, validate=True)
    except (ValueError, binascii.Error) as error:
        raise ValueError("Expected a Sparkle Ed25519 public key") from error
    if len(decoded) != 32 or base64.b64encode(decoded).decode("ascii") != key:
        raise ValueError("Expected a canonical 32-byte Sparkle Ed25519 public key")
    if architecture not in ("arm64", "x86_64"):
        raise ValueError("Unsupported Sparkle archive architecture")
    parts = urlsplit(feed)
    if (
        parts.scheme != "https" or not parts.hostname or parts.username is not None
        or parts.password is not None or parts.query or parts.fragment
    ):
        raise ValueError("Sparkle requires an HTTPS feed URL without credentials, query or fragment")
    path = parts.path.rsplit("/", 1)[0] + "/appcast-" + architecture + ".xml"
    return {
        **info,
        "SUFeedURL": urlunsplit(parts._replace(path=path)),
        "SUPublicEDKey": key,
        "SURequireSignedFeed": True,
        "SUVerifyUpdateBeforeExtraction": True,
        "SUEnableAutomaticChecks": False,
        "SUAutomaticallyUpdate": False,
        "SUAllowsAutomaticUpdates": False,
        "SUEnableSystemProfiling": False,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("plist", type=Path)
    parser.add_argument("architecture", choices=("arm64", "x86_64"))
    args = parser.parse_args()
    info = plistlib.loads(args.plist.read_bytes())
    try:
        configured = update_configuration(
            info, args.architecture, os.environ.get("CODEX_TOUCH_BAR_UPDATE_PUBLIC_KEY")
        )
    except ValueError as error:
        parser.exit(2, f"{error}\n")
    if configured is not None:
        args.plist.write_bytes(plistlib.dumps(configured, sort_keys=False))


if __name__ == "__main__":
    main()
