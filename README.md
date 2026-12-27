# MacFan

MacFan lives in the menu bar and shows how your Mac is coping, right now, in pixels. It is made for people who compile: it says which project is heating the machine, when macOS slowed it down, and what is listening on which port.

![The MacFan popover on a calm Mac, during a build, and while macOS slows the machine down](docs/screenshots/popover-moods.png)

## Install

You need an Apple Silicon Mac and macOS 14 or later.

```sh
curl -fsSL https://raw.githubusercontent.com/ivxnszn/MacFan/main/Scripts/install.sh | zsh
```

[The script](Scripts/install.sh) downloads the latest release, checks it, and puts MacFan in your Applications folder. It needs neither Xcode nor your password. Run the same line again to update; if you installed fan control, the update asks for your password.

You can also take `MacFan.zip` from the [releases page](https://github.com/ivxnszn/MacFan/releases/latest) and move the app to Applications yourself. MacFan is not notarized by Apple, so macOS stops the first launch of a copy downloaded with a browser: open **System Settings → Privacy & Security** and choose **Open Anyway**. Every release is built in public by [this workflow](.github/workflows/release.yml), and `gh attestation verify MacFan.zip --repo ivxnszn/MacFan` proves that your copy came from it.

To remove MacFan and return the fans to macOS:

```sh
zsh /Applications/MacFan.app/Contents/Resources/Installer/uninstall.sh
```

## Private and light

Everything stays on your Mac. There is no account, no cloud service and no analytics.

In our CI, the menu-bar item alone uses 0.1% of one core and 14 MB of memory; with the popover open and its picture moving, 0.5% to 1.2% and up to 26 MB, depending on the style; with the dashboard open, about 1.3% and 41 MB. Those machines have no sensors to read, so measure yours with `zsh Scripts/measure-footprint.sh`.

## Four styles, one truth

![The four styles of MacFan: Horizon, Paper, Pocket and Lines](docs/screenshots/styles.png)

Choose one in **Settings**, or from the menu of the popover. Every window follows. The readings and the buttons are the same in all four.

- **Horizon.** The sun is as high as the processor is hot. The near ridge is its temperature over the last 90 minutes, the far ridge is the speed of the fans, and the wind blows as fast as they turn.
- **Paper.** Big black figures on white. The last 90 minutes are a field of dots.
- **Pocket.** A handheld machine with a liquid-crystal screen, a fan that turns with yours, and keys that go down.
- **Lines.** One line for each value, with its last ten minutes.

The colours are readings too. They say one thing only: how hot the processor is.

| Horizon | Paper | Pocket | Lines | It means |
| --- | --- | --- | --- | --- |
| Green dawn | Green | Mint | Blue | CPU under 62 °C |
| Violet dusk | Violet | Yellow | Yellow | CPU from 62 °C |
| Orange sunset | Orange | Apricot | Orange | CPU from 82 °C |
| Red sky | Crimson | Red | Pink | macOS reports thermal pressure, or the CPU reached 97 °C |
| Grey, no sun | Grey | Grey | Grey | No temperature reading. Nothing is estimated |

Colours change with two degrees of slack, so a Mac that hovers around a limit does not flicker. Pictures move at ten frames a second, only while something in them moves and you can see it, and stand still when Reduce Motion or Low Power Mode is on.

## For coders

![The Machine page](docs/screenshots/machine.png)

- **Who is heating.** Watts per project, not per anonymous process.
- **Recent builds.** How long each one took and how hot it ran.
- **Throttle journal.** When macOS limited the machine, and for how long.
- **Open ports.** Open a development server in the browser, or stop it. Stopping asks first, and only reaches a process you own.
- **Sensors, history, battery.** Temperature sensors, up to 30 days of history, and battery power, health and cycles.

### Claude Code

A hot Mac builds slowly, and nothing in the build log says so. MacFan ships a read-only [MCP](https://modelcontextprotocol.io) server, so Claude can check the machine before a heavy build, and tell a slowdown by macOS from a regression in your code. In Claude Code:

```
/plugin marketplace add ivxnszn/MacFan
/plugin install macfan@macfan
```

[The plugin](plugins/macfan) holds the server and a short skill that says when to ask. For the server alone, or another agent, copy the command from **Machine → Claude Code**.

The same tool works in a shell, and fan control setup puts it on your PATH. `Scripts/claude-statusline.sh` puts the short form in the Claude Code status line.

```sh
macfan             # one line
macfan --json      # everything, versioned
macfan --profile   # a hardware profile with no personal data
```

None of these can change a fan.

## Fan control

Control is optional, experimental in 0.9, and off until you install the helper from **Settings**, which asks for your password once. MacFan is a complete monitor without it. The helper answers only the build it was installed with, so repair it from Settings if you replace the app by hand; the install script does it for you.

- **Auto** leaves the fans to macOS. This is the default.
- **Smart** starts them earlier when the CPU crosses your threshold, and lets go once it has settled.
- **Max** asks for full speed. **Cool for 10 min** does it for ten minutes.
- **Manual** sets a target or a curve for each fan, within the limits the hardware reports.

Before the first command, the helper checks that the fans obey. That check briefly runs them at full speed, so MacFan never starts it on its own while the Mac is cool: it waits for heat, or for you to choose a mode.

Every override expires. If MacFan quits, sleeps, loses its sensor or stops answering for 12 seconds, the helper returns the fans to macOS. A mode is only shown as active once the hardware confirms it.

> Fan writes use private Apple Silicon interfaces that Apple does not support. They can stop working after a macOS update. Never run two fan controllers at once.

## Build and test

You need Xcode 16 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
zsh Scripts/install-local.sh    # builds this folder and installs it like a download

xcodegen generate
swift test                      # portable rules, also on Linux
xcodebuild -project MacFan.xcodeproj -scheme MacFan \
  -destination 'platform=macOS,arch=arm64' test
```

Continuous integration runs the portable rules on Linux, the unit tests on macOS 15, macOS 26 and Xcode 27, and UI tests that photograph every screen in every state, in English and French. It also builds the file people download, then installs, updates and removes it on a clean Mac. The screenshots here come from those runs, with fixed sample readings.

Those machines have no fans and no thermal sensors, so a green run does not prove fan control. The checks that need a real Mac are in [docs/OWNER_CHECKLIST.md](docs/OWNER_CHECKLIST.md).

## Help

The most useful thing you can send takes no code: [the names of your Mac's sensors](Profiles/README.md). Apple documents none of them, and every model has its own. [CONTRIBUTING.md](CONTRIBUTING.md) lists other places to start.

## Data and privacy

History is one SQLite file, and the current reading one JSON file, both in `~/Library/Application Support/MacFan/`. Raw samples are kept for a day, one-minute summaries for a week, five-minute summaries for 30 days. You can clear them from the dashboard.

## More

[Quick start](docs/QUICKSTART.md) · [Name your Mac's sensors](Profiles/README.md) · [Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [Third-party notices](THIRD_PARTY_NOTICES.md)

MacFan is released under the [MIT License](LICENSE).
