# MacFan

MacFan lives in the menu bar and shows how your Mac is coping, right now, as a small volcanic island. It is made for people who compile: it says which project is heating the machine, when macOS slowed it down, and what is listening on which port.

![The MacFan popover on a calm Mac, during a build, and while macOS slows the machine down](docs/screenshots/popover-moods.png)

Everything stays on your Mac. There is no account, no cloud service and no analytics.

It is also light. In our CI, the menu-bar item alone uses 0.1% of one core and 14 MB of memory; with the popover open and the island moving, 0.7% and 25 MB. Those machines have no sensors to read, so measure yours with `zsh Scripts/measure-footprint.sh`.

## The island tells the truth

The scene is drawn from readings, not from a mood board. When a reading is missing, the island goes grey and says so.

| You see | It means |
| --- | --- |
| Blue sky, calm sea | CPU under 62 °C |
| Violet dusk | CPU from 62 °C |
| Orange eruption | CPU from 82 °C |
| Red sky, "Slowed by macOS." | macOS reports thermal pressure, or the CPU reached 97 °C |
| Grey | No temperature reading. Nothing is estimated |

Colours change with two degrees of slack, so a Mac that hovers around a limit does not flicker. The island runs at eight frames a second, only while you can see it, and stands still when Reduce Motion is on.

## For coders

![The Machine page](docs/screenshots/machine.png)

- **Who is heating.** Watts per project, not per anonymous process.
- **Recent builds.** How long each one took and how hot it ran.
- **Throttle journal.** When macOS limited the machine, and for how long.
- **Open ports.** Open a development server in the browser, or stop it. Stopping asks first, and only reaches a process you own.
- **Sensors, history, battery.** Every temperature sensor, up to 30 days of history, and battery power, health and cycles.

### Claude Code

MacFan ships a read-only [MCP](https://modelcontextprotocol.io) server, so a coding agent can check the machine before it starts a heavy build. Copy the command from **Machine → Claude Code**, or run:

```sh
claude mcp add --scope user macfan -- /Applications/MacFan.app/Contents/Helpers/macfan mcp
```

The same tool works in a shell. `Scripts/claude-statusline.sh` puts the short form in the Claude Code status line.

```sh
macfan             # one line
macfan --json      # everything, versioned
macfan --profile   # a hardware profile with no personal data
```

None of these can change a fan.

## Fan control

Control is optional and off until you install the helper. MacFan is a complete monitor without it.

- **Auto** leaves the fans to macOS. This is the default.
- **Smart** starts them earlier when the CPU crosses your threshold, and lets go once it has settled.
- **Max** asks for full speed. **Cool Burst** does it for ten minutes.
- **Manual** sets a target or a curve for each fan, within the limits the hardware reports.

Before the first command, the helper checks that the fans obey. That check briefly runs them at full speed, so MacFan never starts it on its own while the Mac is cool: it waits for heat, or for you to choose a mode.

Every override expires. If MacFan quits, sleeps, loses its sensor or stops answering for 12 seconds, the helper returns the fans to macOS. A mode is only shown as active once the hardware confirms it.

> Fan writes use private Apple Silicon interfaces that Apple does not support. They can stop working after a macOS update. Never run two fan controllers at once.

## Install

You need an Apple Silicon Mac, macOS 14 or later, Xcode 16 or later, and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
zsh Scripts/install-local.sh             # app, macfan command and fan helper
zsh Scripts/install-local.sh --app-only  # without the helper
```

The script builds a Release copy, checks its signatures, asks for your administrator password once, and opens the app. The helper answers only that exact build, so run the script again after every update. `zsh Scripts/uninstall-local.sh` returns the fans to macOS and removes everything.

The app is signed on your Mac and not notarized by Apple, so build it on the Mac that will run it.

## Build and test

```sh
xcodegen generate
swift test      # portable rules, also on Linux
xcodebuild -project MacFan.xcodeproj -scheme MacFan \
  -destination 'platform=macOS,arch=arm64' test
```

Continuous integration runs the portable rules on Linux, the unit tests on macOS 15, macOS 26 and Xcode 27, a signed Release build, and UI tests that photograph every screen in every state, in English and French. The screenshots here come from those runs, with fixed sample readings.

Those machines have no fans and no thermal sensors, so a green run does not prove fan control. The checks that need a real Mac are in [docs/OWNER_CHECKLIST.md](docs/OWNER_CHECKLIST.md).

## Data and privacy

History is one SQLite file, and the current reading one JSON file, both in `~/Library/Application Support/MacFan/`. Raw samples are kept for a day, one-minute summaries for a week, five-minute summaries for 30 days. You can clear them from the dashboard.

## More

[Quick start](docs/QUICKSTART.md) · [Add your Mac](docs/PROFILES.md) · [Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [Third-party notices](THIRD_PARTY_NOTICES.md)

MacFan is released under the [MIT License](LICENSE). The current published version is 0.1.2; the work described here is on its way to 1.0.
