# Installation

Codex Touch Bar requires macOS 15 or later. Choose **Show Dock Bar** for the screen display or **Show Touch Bar** on a MacBook Pro with a physical Touch Bar. Use the ChatGPT desktop app with Codex and its bundled or installed Codex CLI.

## Preferred: Homebrew

Use the [Homebrew install, migration and upgrade guide](UPDATES.md).

## Manual ZIP installation

1. Download the archive and `SHA256SUMS` from [GitHub Releases](https://github.com/suci-cpu/codex-touch-bar/releases). Choose the ZIP matching your Mac (arm64 or x86_64).
2. From the download folder, run `shasum -a 256 <downloaded-zip>` and compare it to the matching filename in `SHA256SUMS`.
3. Extract the archive and move **Codex Touch Bar.app** to Applications. Open it from Finder.
4. If macOS blocks the ad-hoc-signed, unnotarized app, use **System Settings → Privacy & Security → Open Anyway** after verifying the download. [Apple's first-open instructions](https://support.apple.com/en-us/102445)

The app runs in the menu bar. Open its menu and choose **Quit Codex Touch Bar** to return the Touch Bar to macOS. To start at login, add **Codex Touch Bar.app** under **System Settings → General → Login Items** if it is not listed there.

[Usage](USAGE.md) covers task ordering, system controls, and the managed SSH fallback. The app stores its preferences under `io.github.suci-cpu.CodexTouchBar` and its application data under `~/Library/Application Support/Codex Touch Bar/`.

## Build from source

Use Git and Xcode with Swift 6 and the macOS 15 SDK or newer:

```bash
git clone https://github.com/suci-cpu/codex-touch-bar.git
cd codex-touch-bar
swift test
bash scripts/build-app.sh
bash scripts/verify-app.sh
open 'dist/Codex Touch Bar.app'
```

To build a specific architecture, use `bash scripts/build-app.sh --arch x86_64` or `bash scripts/build-app.sh --arch arm64`. The application and ZIP are placed under `dist/<architecture>/`.

## Diagnostics

```bash
'/Applications/Codex Touch Bar.app/Contents/MacOS/CodexTouchBar' doctor --json
```

## Custom Codex locations

If you need to specify a custom Codex executable when running directly, set `CODEX_TOUCH_BAR_CODEX_PATH` before launching the executable in the bundle. A login launch uses its own environment. See [Diagnostics](DIAGNOSTICS.md).
