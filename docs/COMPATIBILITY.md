# Compatibility

Codex Touch Bar is a native macOS Touch Bar monitor. Codex is the built-in integration;
other agents publish the [shared status contract](integrations/AGENT-STATUS-INTERFACE.md).
No Claude Code or OpenCode adapter is bundled with the app.

## Choose the right integration

| Environment | Current support |
| --- | --- |
| Codex in a compatible desktop application, with Codex CLI available | Built-in quota, task, model, and context collection. Task opening uses the desktop's registered `codex://` handler. |
| Codex CLI without the desktop | Display fallback from the CLI and eligible local session logs. Desktop task-catalog monitoring, task opening, and approval delivery are unavailable or conditional. |
| Claude Code, OpenCode, or another agent | A publisher must be installed or implemented. Schema support is a display interface, not a shipped integration. |
| SSH-hosted Codex tasks | Composite identity and host/runtime recovery have regression coverage. Validate the installed desktop version and remote host together. |
| Paired-device Remote Control | Conditional; the complete two-device acceptance matrix has not been completed. |

Approval buttons require an agent to [register a decision gate](APPROVAL-INTEGRATION.md).
They do not automatically replace every native Codex permission prompt. Registering
a question and delivering its answer are separate operations; delivery needs an
exact-thread acknowledgement from Desktop.

## Desktop identity

Codex Touch Bar locates Desktop by its Bundle ID, which can differ from the visible
application name. The default is `com.openai.codex`; use
[doctor](DIAGNOSTICS.md) to check the installed application and CLI.
See [custom Codex locations](INSTALLATION.md#custom-codex-locations) when an
override is needed. Desktop integration uses version-sensitive interfaces, so
successful detection alone does not establish that task opening or approval
delivery works with a particular release.

## Hardware and acceptance boundaries

Both architectures require **macOS 15 or later**. Dock Bar uses the screen beside the bottom Dock. The hardware display requires a physical Touch Bar. Apple's [Sequoia compatibility list](https://support.apple.com/en-us/120282)
includes the 2018–2020 Intel Touch Bar MacBook Pro generations; it does not include
the 2016–2017 models. Supporting their older operating systems requires a separate
API and hardware validation effort.

| Check | Project evidence |
| --- | --- |
| Intel Touch Bar | Tested on a 16-inch 2019 MacBook Pro (MacBookPro16,1) with macOS 26.6.2. |
| Apple silicon | Build configuration is available. |
| Task scrolling and controls | The Intel build was checked on a physical Touch Bar for complete cards, retained scroll position, and brightness and volume adjustment. |
| `codex://` registration | A readiness check. Verify the destination with an actual card tap. |
| Approval answer delivery | Requires explicit registration and a matching desktop acknowledgement. |
| Paired-device Remote Control | Acceptance testing requires a second device. |
| Signing | Published archives use ad-hoc signing. |

For each new acceptance row, record Codex Touch Bar version/build, macOS, hardware model,
process architecture/translation, desktop version/build, CLI version, the operation,
and its observed result. Keep readiness, automated regression, and physical
acceptance as separate evidence. A successful build does not certify private
macOS or Desktop interfaces on another version.
