# Updates and release packaging

Download updates for Codex Touch Bar from [GitHub Releases](https://github.com/suci-cpu/codex-touch-bar/releases). Quit the running application before replacing the bundle in Applications. Verify the checksum as described in [Installation](INSTALLATION.md).

The public release has no automatic update feed. The embedded Sparkle framework is retained for a future signed feed. An upstream RehireBar update is separate from the Codex Touch Bar release process.

The public bundle identifier is `io.github.suci-cpu.CodexTouchBar`. Its preferences and application support are scoped to this identity.

## Prepare a release

Run `swift test` and `bash scripts/build-app.sh`, then verify the staged bundle with `bash scripts/verify-app.sh`. `bash scripts/build-release.sh` builds both architectures and places the ZIPs and `SHA256SUMS` in `release/`. Upload the archives that have been verified for the release. A [GitHub Actions example](../scripts/examples/ci.yml) is available for adding CI in a repository with workflow permissions.

To enable a future signed feed, set both `SUFeedURL` and `SUPublicEDKey` in `Resources/Info.plist`. Use this repository's release URL and a signing key belonging to this project. `bash scripts/build-release.sh --sign-updates` is for releases with both settings configured. Keep the private signing key outside the repository. [Sparkle signing documentation](https://sparkle-project.org/documentation/#eddsa-ed25519-signatures)
