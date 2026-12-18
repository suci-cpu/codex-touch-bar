# Codex Touch Bar

A native macOS monitor for Codex sessions beside the bottom Dock or on a physical Touch Bar. It shows remaining Codex quota, session states, elapsed time, model and reasoning effort, and context usage when recorded.

[简体中文](README.zh-CN.md) · [Install](docs/INSTALLATION.md) · [Usage](docs/USAGE.md) · [Releases](https://github.com/suci-cpu/codex-touch-bar/releases)

[![Physical Touch Bar showing Codex quota, six session cards, and brightness and volume controls](docs/assets/codex-touch-bar.png)](docs/assets/codex-touch-bar.png)

*Captured on a MacBook Pro Touch Bar with example quota and sessions. Select the image to see it at full size.*

## What it does

- Shows available quota windows and reset times at the left edge.
- On the physical Touch Bar, fits up to six complete session cards across the center. Swipe for more and tap a card to open its conversation.
- Orders local and remote cards by recent activity. Cards keep the last recorded details when work finishes or fails.
- Uses your existing managed SSH connection to read session metadata when desktop IPC cannot supply a live snapshot. The remote reader returns status, timing, model, and token counts. It uses noninteractive authentication and requires Python 3 on the SSH host.
- Dock Bar shows status, title, duration, model, and context percentage. Both sides share a scroll position and adapt to Dock resizing.
- The physical Touch Bar keeps a brightness button and a volume button at the right edge. Each opens a thumb-free adjustment track labeled in Chinese.

## Requirements and build

Use macOS 15 or later. The physical display option requires a Touch Bar MacBook Pro. Quota and local activity use Codex Desktop and its CLI. The first release is verified on an Intel MacBook Pro. The repository includes an Apple Silicon build configuration.

Use [Homebrew to install and upgrade](docs/UPDATES.md) on Intel or Apple silicon, download the matching ZIP and checksum from [Releases](https://github.com/suci-cpu/codex-touch-bar/releases), or build from source with Xcode and Swift 6:

```bash
bash scripts/build-app.sh
open 'dist/Codex Touch Bar.app'
```

See [Installation](docs/INSTALLATION.md) for checksum verification, first launch, and login items.

## License and attribution

[MIT](LICENSE). This independent community project is maintained by [suci-cpu](https://github.com/suci-cpu). See [NOTICE.md](NOTICE.md) for source attribution and bundled components.
