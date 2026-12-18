# Changelog

## Unreleased

## Codex Touch Bar 0.4.8 — 2026-12-18

### Changed

- Install and upgrade with a Homebrew cask on Intel and Apple silicon. The menu opens the guide without installing anything. Manually installed copies require a one-time migration.
- Match the 5H Touch Bar quota card to 7D with the local weekday and time and a separate pink countdown line for its own reset.

## Codex Touch Bar 0.4.7

### Added

- Official signed builds can check for online updates from the main menu, using separate signed feeds for Intel and Apple silicon.

## Codex Touch Bar 0.4.6

### Added

- Show each conversation’s cumulative tokens at the bottom right of its card (K/M/B), separate from context percentage and account quota.

### Changed

- Show time remaining until the 7D quota reset with a pink line that shrinks from full to empty.

## Codex Touch Bar 0.4.4

### Fixed

- Show the local clock on each 7D quota card. A thin pink line shows the elapsed part of the seven-day quota window, and the reset date is available in the quota help.

## Codex Touch Bar 0.4.3

### Changed

- Share English session states and animated indicators across both bars. Blue and violet card backgrounds distinguish standard and Ultra effort, with a moving highlight in Fast mode. Both bars show the Fast label alongside the model and place elapsed time at the top right.
- Prefer newer applied model and effort settings over an earlier turn context when reading local sessions.

- Show up to three conversation cards left of the Dock and right-align the context percentage on each card.

- Compact the Dock quota and conversation cards and group the model with its context percentage.

- Retry successive confirmed transient turn failures with a capped exponential delay and persistent per-turn deduplication.

- Check the owning app-server for local and managed SSH conversations when automatic continuation is enabled.

### Added

- Add an adaptive screen bar beside the bottom Dock and separate persistent menu switches for physical and screen bars.

- Add two opt-in menu switches to restore an existing Goal or send `继续` to an ordinary local Codex conversation after a confirmed transient turn failure.

## Codex Touch Bar 0.2.0 — 2026-12-04

### Changed

- Use the project name for the executable, build targets, and configuration variables.
- Draw the app and menu bar icons from the current layout of quota, session cards, and controls.
- Keep current documentation and release assets scoped to Codex Touch Bar.

## Codex Touch Bar 0.1.2 — 2026-12-04

### Fixed

- Reconnect brightness and volume slider actions so dragging the tracks changes the system levels.

## Codex Touch Bar 0.1.1 — 2026-12-03

### Fixed

- Keep the visible conversation cards in view when a refresh changes their order or membership. Defer rearranging cards during a swipe.

## Codex Touch Bar 0.1.0 — 2026-12-03

### Changed

- Display the local app as Codex Touch Bar in macOS and in its menu.
- Distribute the session area across up to six whole cards.
- Remove the remote tag and show recorded duration, model, and context in every session state.
- Sort cards by actual session activity by default, including managed SSH rollout activity.
- Use equally wide, compact quota and session cards on the full-width Touch Bar.
- Show brightness and volume as thumb-free tracks with Chinese labels.

### Fixed

- Right-align the reset time and percentage on compact quota cards.
- Read live state and model/context metadata from managed SSH sessions when Desktop IPC is unavailable.
- Brightness and volume buttons open an inline slider on the full-width Touch Bar.

### Changed

- Open a full-width Touch Bar with Codex quota and task cards on the left and
  brightness and volume on the far right.
