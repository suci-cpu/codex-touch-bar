# Updates and release packaging

Download updates for Codex Touch Bar from [GitHub Releases](https://github.com/suci-cpu/codex-touch-bar/releases). Quit the running application before replacing the bundle in Applications. Verify the checksum as described in [Installation](INSTALLATION.md).

Existing manual builds (including 0.4.6) need one manual installation of the
first update-enabled release. After that, use **Check for Updates…** near the
top of the menu. Sparkle checks the signed release feed for this Mac's
architecture, shows the update, and installs only after you confirm. No
background checks, unattended installs, or system profiling are enabled.

The public bundle identifier is `io.github.suci-cpu.CodexTouchBar`. Its preferences and application support are scoped to this identity.

## Prepare a release

Run `swift test` and `bash scripts/build-app.sh`, then verify the staged bundle with `bash scripts/verify-app.sh`. `bash scripts/build-release.sh` builds both architectures and places the ZIPs and `SHA256SUMS` in `release/`. Upload the archives that have been verified for the release. A [GitHub Actions example](../scripts/examples/ci.yml) is available for adding CI in a repository with workflow permissions.

## Publish an update-enabled release

Use the project-specific release-signing key in the signing Mac's Keychain.
Creating a new key is a one-time operation, not a step to repeat for each
release. Keep a secure maintainer backup; never commit or upload the private
seed. The unattended build environment does not need the production private
key. The Sparkle tools are part of the pinned dependency:

```bash
swift build -c release
.build/artifacts/sparkle/Sparkle/bin/generate_keys --account io.github.suci-cpu.CodexTouchBar.updates
bash scripts/build-release.sh --sign-updates
```

The signed build reads the public half from the signing identity, embeds
it and the project HTTPS feed in both staged app bundles, and signs both
archives and their architecture-specific feeds. A checked-in public key, if
present, must match the signing identity. Use the same key for subsequent
releases and increase both the user-visible version and the build number.

Upload **both ZIPs**, `appcast-arm64.xml`, `appcast-x86_64.xml`, and
`SHA256SUMS` to a **draft** GitHub release for the matching version tag.
Verify the files before publishing it as the latest stable release. The
public feed URLs are
`https://github.com/suci-cpu/codex-touch-bar/releases/latest/download/appcast-arm64.xml`
and
`https://github.com/suci-cpu/codex-touch-bar/releases/latest/download/appcast-x86_64.xml`.
Do not edit a generated appcast or replace a ZIP without re-signing. A
later stable release marked latest must carry both feeds; a draft or
prerelease does not become the public update channel.

For tests, keep disposable signing keys and app identifiers separate from
production. Run `python3 scripts/test-update-config.py` for portable bundle
configuration checks and `python3 scripts/test-updater.py` on a logged-in Mac
for upgrade, current version, downgrade, and tamper cases.
[GitHub latest asset links](https://docs.github.com/en/repositories/releasing-projects-on-github/linking-to-releases) ·
[Sparkle publishing](https://sparkle-project.org/documentation/publishing/)
