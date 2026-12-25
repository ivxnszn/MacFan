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
3. Look at the popover in your language. It is narrow, and long sentences wrap.

## What must stay true

- No network service, analytics, account, or cloud dependency.
- A mode is shown as active only after the hardware confirms it.
- A lost heartbeat, a silent sensor, sleep, a quit or a helper failure returns the fans to macOS.
- A missing reading is shown as missing. Nothing is estimated.

## Before you open a pull request

1. Run `swift test`. On a Mac, also run `xcodebuild -project MacFan.xcodeproj -scheme MacFan -destination 'platform=macOS,arch=arm64' test`. CI runs both, so a change that you cannot test locally is still welcome. Say so.
2. If you change what the helper does or how fans are controlled, explain why it is safe.
3. Leave out telemetry databases, screenshots of your desktop, signing identities and passwords.
