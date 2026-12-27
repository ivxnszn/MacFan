# Contributing to MacFan

Contributions of any size are welcome, and you do not need a Mac for all of them.

## Where to start

| You have | You can |
| --- | --- |
| A Mac | [Name its sensors](Profiles/README.md). No code, no Xcode: MacFan prepares the file and GitHub makes the pull request. |
| Another language | Translate MacFan. See below. |
| Any computer with Swift | Work on the rules in `MacFan/Domain`: they are plain Swift, and `swift test` runs them on Linux. For example, `buildProcessNames` lists the build tools that MacFan recognises. If it misses yours, add it with a test. |
| A Mac and Xcode | Work on the interface, or run [the checks that need real hardware](docs/OWNER_CHECKLIST.md) on your model and report what you see. |

For anything larger, open an issue first, so that nobody works for nothing.

## Translate MacFan

1. Add your language to every entry of `MacFan/Resources/Localizable.xcstrings`. Xcode opens it as a table.
2. Add it to `AppLanguage` in `MacFan/App/AppSettings.swift`, to `LocalizedCopy.locale`, and to `CFBundleLocalizations` in `project.yml`.
3. Look at the popover in your language. It is narrow, so look at it in all four styles.

## How the code is laid out

| Folder | Holds |
| --- | --- |
| `MacFan/Domain` | The rules: thresholds, verdicts, wording, the four styles and their pictures. Plain Swift, tested on Linux. |
| `MacFan/Services` | What reads the Mac or writes to disk. Actors, one per source. |
| `MacFan/App` | The model, the menu-bar item and the windows. |
| `MacFan/UI` | SwiftUI views. |
| `MacFanHelper` | The root helper, the only code that can move a fan. |
| `MacFanCLI` | The `macfan` command and its MCP server. |

The project builds in Swift 6 mode and without warnings. Views read their state with `@Environment`, and Observation redraws only those that show what changed: keep a value that changes often in a small view of its own. An asynchronous `Canvas` draws outside the main thread, so its closure is `@Sendable`. SwiftUI may also build the rows of a `ForEach` there: copy what they show into constants before the `ForEach`, and never read a service from a row.

## What must stay true

- No network service, analytics, account, or cloud dependency.
- A mode is shown as active only after the hardware confirms it.
- A lost heartbeat, a silent sensor, sleep, a quit or a helper failure returns the fans to macOS.
- A missing reading is shown as missing. Nothing is estimated.

## Before you open a pull request

1. Run `swift test`. On a Mac, also run `xcodebuild -project MacFan.xcodeproj -scheme MacFan -destination 'platform=macOS,arch=arm64' test`. CI runs both, so a change that you cannot test locally is still welcome. Say so.
2. If you change what the helper does or how fans are controlled, explain why it is safe.
3. Leave out telemetry databases, screenshots of your desktop, signing identities and passwords.
