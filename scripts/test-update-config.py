#!/usr/bin/env python3
"""Portable tests for staging the updater configuration."""
import base64
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import unittest

SCRIPT = Path(__file__).with_name("stage-update-config.py")
FIXTURE_KEY = base64.b64encode(bytes(range(32))).decode("ascii")


class UpdateConfigTests(unittest.TestCase):
    def stage(self, path, arch, key=None):
        env = os.environ.copy()
        env.pop("CODEX_TOUCH_BAR_UPDATE_PUBLIC_KEY", None)
        if key is not None:
            env["CODEX_TOUCH_BAR_UPDATE_PUBLIC_KEY"] = key
        return subprocess.run(
            [sys.executable, SCRIPT, path, arch], env=env, capture_output=True, check=False
        )

    def test_manual_build_preserves_the_original_plist(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "Info.plist"
            original = plistlib.dumps({"CFBundleVersion": "16"})
            path.write_bytes(original)
            self.assertEqual(self.stage(path, "arm64").returncode, 0)
            self.assertEqual(path.read_bytes(), original)

    def test_signed_build_embeds_only_the_architecture_specific_feed(self):
        for arch in ("arm64", "x86_64"):
            with tempfile.TemporaryDirectory() as folder:
                path = Path(folder) / "Info.plist"
                path.write_bytes(plistlib.dumps({"CFBundleVersion": "16"}))
                result = self.stage(path, arch, FIXTURE_KEY)
                self.assertEqual(result.returncode, 0, result.stderr)
                info = plistlib.loads(path.read_bytes())
                self.assertEqual(info["SUPublicEDKey"], FIXTURE_KEY)
                self.assertEqual(
                    info["SUFeedURL"],
                    f"https://github.com/suci-cpu/codex-touch-bar/releases/latest/download/appcast-{arch}.xml",
                )
                self.assertIs(info["SURequireSignedFeed"], True)
                self.assertIs(info["SUVerifyUpdateBeforeExtraction"], True)
                self.assertIs(info["SUEnableAutomaticChecks"], False)
                self.assertIs(info["SUAutomaticallyUpdate"], False)
                self.assertEqual(info["CFBundleVersion"], "16")

    def test_invalid_partial_or_mismatched_configuration_never_rewrites_bundle(self):
        other_key = base64.b64encode(bytes(reversed(range(32)))).decode("ascii")
        for initial, key in (
            ({}, "not-a-key"),
            ({"SUFeedURL": "https://example.invalid/appcast.xml"}, None),
            ({"SUFeedURL": "http://example.invalid/appcast.xml", "SUPublicEDKey": FIXTURE_KEY}, None),
            ({"SUFeedURL": "https://user@example.invalid/appcast.xml", "SUPublicEDKey": FIXTURE_KEY}, None),
            ({"SUFeedURL": "https://example.invalid/appcast.xml", "SUPublicEDKey": other_key}, FIXTURE_KEY),
        ):
            with tempfile.TemporaryDirectory() as folder:
                path = Path(folder) / "Info.plist"
                original = plistlib.dumps(initial)
                path.write_bytes(original)
                self.assertNotEqual(self.stage(path, "arm64", key).returncode, 0)
                self.assertEqual(path.read_bytes(), original)


if __name__ == "__main__":
    unittest.main()
