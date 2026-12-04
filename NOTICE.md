# Attribution

Codex Touch Bar is maintained by [suci-cpu](https://github.com/suci-cpu) and is based on [RehireBar](https://github.com/mumchristmas/RehireBar).

RehireBar is derived from [Codex Status Touch Bar](https://github.com/binlabongbom/codex-status-touch-bar), originally created by Wongsakorn Uphonram and distributed under the MIT License.

The original copyright and permission notice is preserved in `LICENSE`. RehireBar includes subsequent changes by RehireBar contributors. Source distributions retain both files; application bundles include them in `Contents/Resources/`.

The former documentation illustrations used a [MacBook Pro Touch Bar photograph by Nik](https://unsplash.com/photos/black-and-gray-lenovo-laptop-3LJdk7FlqrI) under the [Unsplash License](https://unsplash.com/license).

Codex Touch Bar is an independent community project and is not affiliated with Apple or OpenAI.

The application embeds [Sparkle](https://github.com/sparkle-project/Sparkle), an
open-source macOS update framework. Its full copyright, permission, and bundled
component notices are preserved in `Contents/Resources/Sparkle-LICENSE.txt` in
each application package. Swift Package Manager pins the framework distribution.

The user-triggered Touch Bar presentation behavior was inspired by
[Empsunrise](https://github.com/Empsunrise)'s
[Codex Status Touch Bar PR #2](https://github.com/binlabongbom/codex-status-touch-bar/pull/2).
Thank you for identifying unwanted reopening after dismissal and proposing that
presentation recovery stay within an explicit user action. Codex Touch Bar adapts that
principle while retaining independent task monitoring and state-expiry checks.
