# Usage

Codex Touch Bar opens across the entire Touch Bar at launch. Codex quota and tasks start on the left. Brightness and volume stay at the right edge.

## Open the status bar and adjust system controls

Open the menu-bar icon to see the installed version and build. Download new versions
from [Codex Touch Bar Releases](https://github.com/suci-cpu/codex-touch-bar/releases).
See [Updates and release packaging](UPDATES.md).

Tap the sun or speaker button to show its slider next to the two buttons. Tap the same button again to close the slider. Brightness controls the built-in display, and volume controls the current audio output. Fixed-volume outputs disable the volume slider.

**Show Touch Bar** and **Show Dock Bar** are independent, saved menu switches.
The physical bar is available on supported hardware. The screen bar follows
the bottom Dock on its display, placing quota at the lower left and conversation
cards on both sides of the Dock. Both surfaces are enabled on first use where
available. Scroll over either group for more conversations, click a card to
open its task, or click quota to refresh. The left group fits up to three conversation cards after quota. Each card shows the model on the left and context percentage on the right. Hover for the full title and available project details. Dock Bar withdraws when the Dock disappears or moves to
the side. **Task order** applies to both displays.

## Read the status groups

- `5H` and `7D` — only the quota windows the account actually provides, with the remaining percentage. The 7D card shows the Mac’s current time, and its thin pink line starts full and shrinks as time runs out before the next reset. Quota help includes the next reset time. A separate yellow dot means the value is stale.
- Session scrubber — local and remote tasks share the available session area, with up to six complete cards. Swipe horizontally for cards beyond the visible area. Each card shows state and task identity first, then the recorded time, model/effort, and context percentage whenever available. Time counts up from a verified current start, or shows the latest recorded turn duration.

Quota windows are identified by duration, not response order. If the account plan exposes only one window, the missing window takes no Touch Bar space. A `--` value means the helper could not obtain a current or eligible cached value.

If Codex exposes a 5H window but you prefer to reserve that width for 7D and task cards, set the local display preference and restart the helper:

```bash
defaults write io.github.suci-cpu.CodexTouchBar hideFiveHourQuota -bool true
```

Set it to `false` to restore the 5H module. This changes only presentation; collection and caching remain intact.

The session width is recalculated from the physical Touch Bar width, the two system controls, and the visible quota windows. The task item has higher visibility priority than quota items. The helper does not mutate this composition from `NSTouchBarItem.isVisible`: private system-modal items can report false while they are visibly rendered, so that signal would incorrectly remove quota. Under genuine space pressure, AppKit applies the declared priorities.

Task states are deliberately distinct: green `RUN` means fresh runtime evidence confirms productive execution, yellow `WAIT` needs your input, red `ERR` is a task failure, gray `IDLE` is explicitly finished or inactive, orange `COMPACT` is an in-progress context compaction, and blue `SYNC` means Codex Desktop cannot yet confirm fresh state for the card's remote host. `—` means there is not enough current evidence to claim any of those states. Every visible task on a recovering host shows `SYNC`, including tasks last seen as `IDLE`, until Desktop reports that reconnect recovery is complete. Catalog activity alone never produces `RUN` or `IDLE`.

Both bars use the same English state labels. Working, waiting, synchronizing, and compacting indicators animate; idle and error dots stay still. The session background is blue for standard effort and blue-violet for Ultra. Fast mode moves a highlight across either palette. Cards without model or effort evidence use a neutral background unless Fast is known. Reduce Motion keeps the palettes and uses static indicators.

The lower-right token count is cumulative for that conversation (for example,
`664K`, `33.1M`, or `1.2B`). Hover for the full count. It is separate from the
context percentage and 7D quota, and stays blank until a source reports it.

## Refresh immediately

Tap `5H` or `7D`. The app requests a fresh local read immediately and keeps the previous value visible while it waits. Tapping the persistent status-strip icon also refreshes and re-presents the bar.

If nothing changes, the source may have returned the same value or no eligible quota window. The app cannot manufacture a value that Codex has not exposed locally.

## Monitor tasks independently

Tasks in the same project have separate cards, states, models, and context readings.
**Recent activity** orders the cards by each task's recorded activity, newest first.
Polling and host sync do not advance the task's activity time. Undated tasks appear
last, and task identity breaks ties.
Swipe horizontally to see the remaining tasks. Refreshes keep the visible cards in view, and changes to their order wait until the swipe finishes.

**Task order** also offers **Running first** and **Waiting first**. These modes group
by state, with project and task recency deciding the order within a state. The
preference is saved and applies immediately. Select **Recent activity** to restore
chronological order.
Expired waiting evidence becomes unknown and loses its waiting priority.

Switching to an inactive task in Codex can refresh that task's metadata, but does
not replace a running task's card or scroll the monitoring viewport to the focused
task. Background tasks continue to be sampled independently, including tasks
outside the visible area. When another app becomes frontmost, monitoring continues.

When a remote connection is interrupted, task state falls back to `SYNC`. Cards may still show the last recorded model, context percentage, and duration. A missing field stays empty.

When Desktop IPC cannot supply live status for a recently active managed SSH host, Codex Touch Bar uses the existing SSH alias to read recent session records. This fallback requires a trusted host key, noninteractive SSH authentication, and Python 3 on the remote host. It reads lifecycle, model, and token metadata and batches it by host. Fresh observations can update a task while Desktop is synchronizing.

The helper first reads focused-primary-window activity metadata from a bounded tail of Codex Desktop's local diagnostic log; it does not inspect prompt or response text. If that source cannot resolve a task, a read-only Accessibility fallback may request access once.

## Open a task in Codex Desktop

Tap any real session card, including a remote-host card whose model or context is unavailable. The helper opens that exact thread in Codex Desktop through its registered `codex://threads/<thread-id>` route. Codex Desktop resolves the thread's local or remote host from its own task catalog.

The compact model/effort text remains display-only. Its [model display policy](integrations/MODEL-DISPLAY-INTERFACE.md) provides editable exact-name, family-suffix, provider-specific, and effort mappings. The shipped rules show `GPT6-astra` and `gpt-6-astra` as `6.0A`; unknown suffixes remain visible after configured prefix removal. Both bars show `Fast` alongside the model for fast/priority service and place elapsed time at the top right. These labels do not change a task's model settings.

## Automatically continue after a transient error

Open **自动继续** in the menu bar to find two independent switches. Both start off.

- **自动恢复 Goal** reactivates the existing Goal and keeps the original objective and budget.
- **普通会话自动发送「继续」** sends `继续` to the same conversation after the server confirms that it has no Goal.

The app checks that the latest turn failed within five minutes, that the server
reports a transient connection or service error, and that the owning app-server
reports no active turn. The first eligible failure is retried on the next check.
If a new turn also ends in a confirmed transient failure, the minimum wait after
that failure increases to 15, 30, 60, then 120 seconds. Further consecutive
failures keep the two-minute wait with no attempt limit. A successful intervening
turn resets the delay. Polling can add time to these minimums.

Each dispatch is recorded against the host, conversation, and failed turn before
sending, including across app restarts. An ambiguous acknowledgement requires
a new failed turn before another dispatch. Turning off the corresponding switch
stops future dispatches. Interruptions, policy blocks, quota limits, and unknown
errors do not qualify.

For local and managed SSH conversations, the app checks the threads loaded
by each host’s running Codex app-server. For SSH it uses the catalog’s SSH
alias, noninteractive public-key or agent authentication, a trusted host key,
and the remote `codex app-server proxy` command. The Goal and latest turn are
read from that host. Cloud or device-paired sessions that only publish status
have no control connection through this integration.

## Use CLI display mode without Codex Desktop

The helper starts refreshing at launch. With Codex CLI available, it displays the authoritative account-wide quota from `codex app-server` and reads session, model, and effort from bounded local session logs even when Codex Desktop is absent. If the app-server query is temporarily unavailable, quota fallback records are accepted only for the account-wide `codex` limit; a model-specific bucket cannot replace the 7D value.

Startup is progressive: a minimal local cache is painted first, the focused task is fetched next, then quota and the complete catalog proceed concurrently. Model, context, fast-mode, and compaction details from slower per-thread Desktop runtime requests are added as they arrive. Each runtime request briefly follows the exact task so Codex Desktop can deliver its current in-memory snapshot, then unfollows it. One unavailable source does not hold the entire task area blank.

SSH-host tasks are covered by the normal regression suite. Device-paired Remote Control tasks use the same composite identity and snapshot contract, but remain conditionally supported until a real second-device acceptance run has verified idle, run, wait, compaction, disconnect, and recovery behavior for the installed Desktop version.

This fallback is display-only for live mutations. It does not edit `config.toml` or claim to change an already-running CLI process. Opening a task requires Codex Desktop's registered URL handler, and approval delivery requires a matching confirmation from Codex Desktop.

See [Compatibility](COMPATIBILITY.md) for the tested desktop host and the limits of
CLI-only, external-publisher, Intel, and paired-device support. The optional
[doctor command](DIAGNOSTICS.md) reports local readiness without opening tasks.

## Answer an approval request

When an external agent explicitly registers a decision gate, status metrics temporarily give way to three buttons:

- **Approve** — continue with the proposed action.
- **Reject** — stop or decline the proposed action.
- **Request changes** — return the decision to the source thread for revision.

Unanswered entries expire after 24 hours. The local queue stores at most 32 records. Metrics return after the queue is empty.

## Sleep and wake behavior

After the Mac wakes, the app cancels inherited requests and starts fresh reads
without opening the Touch Bar. A 15-second check expires stale task evidence;
it never requests presentation or restarts the app.

The private presentation bridge has no reliable system-dismissal callback. Each
explicit opening action gets at most one immediate composition-reset retry if
its presentation call fails. There is no delayed recovery. If the display later
needs restoring, tap the restore icon or switch **Show Touch Bar** off and back on.

The app does not keep the physical display awake and does not prevent normal system sleep. User keyboard or mouse activity remains governed by macOS power settings.
