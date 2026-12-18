# Homebrew installation and updates

From 0.4.8, Homebrew manages the application. The app's **Homebrew Update Guide…** menu opens this page; it does not run commands, check for updates in the background, or install software. No Sparkle update key is required.

## First install (macOS 15 or newer)

```sh
brew tap suci-cpu/tools https://github.com/suci-cpu/codex-touch-bar.git
# Homebrew 6+: trust only this cask after reviewing Casks/codex-touch-bar.rb in the tap.
brew trust --cask suci-cpu/tools/codex-touch-bar
brew install --cask suci-cpu/tools/codex-touch-bar
```

On versions without the `trust` command, omit that line. The explicit tap URL is required because this repository is not named `homebrew-tools`. Homebrew selects the Intel or Apple silicon ZIP and verifies its SHA-256 before installation. The app is ad-hoc signed, not notarized; macOS's first-open checks still apply.

**Migrating from a manually installed copy (including 0.4.7):** Quit Codex Touch Bar from its menu. Move the old application bundle from Applications (or your previous install location) to a backup folder. Don't delete its application data or preferences. Then run the install commands above and open the newly installed app. Check the version in its menu. If necessary, reselect it in Login Items. An old app's update button cannot migrate it to Homebrew. Don't use `--force` to overwrite your only working copy.

## Upgrade

Quit the running app, then run:

```sh
brew update
brew upgrade --cask suci-cpu/tools/codex-touch-bar
open -a 'Codex Touch Bar'
```

You can preview available upgrades with `brew outdated --cask suci-cpu/tools/codex-touch-bar`. This is a versioned cask: reinstalling the same version is not an update. Use `brew uninstall --cask suci-cpu/tools/codex-touch-bar` to remove the app without removing your settings.

## Publishing a new version

Set the version and build in `Resources/Info.plist`. Build with `bash scripts/build-release.sh`. Use the two verified ZIP files that will **actually be uploaded**. Run `python3 scripts/update-cask.py` to pin their SHA-256 digests, review the changes, and check with `python3 scripts/update-cask.py --check`. The git tag and cask URL must match (for example, `v0.4.8`). Publish those exact ZIPs and `SHA256SUMS` under a fresh tag; do not overwrite assets under old tags. Ensure both download URLs work and match the cask hashes before publishing the updated cask on the default branch. Never use `sha256 :no_check`.

Keep the GitHub “Latest” link pointing at the previous signed-feed release while old clients rely on it. Releases without feeds should be published without marking them latest. Homebrew uses a version-specific URL, not the latest release redirect.
