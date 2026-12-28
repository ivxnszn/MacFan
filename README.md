# MacFan

**Your build is slow. Is it your code, or is your Mac too hot?**

[![CI](https://github.com/ivxnszn/MacFan/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/ivxnszn/MacFan/actions/workflows/ci.yml)
[![Latest release](https://img.shields.io/github/v/release/ivxnszn/MacFan?label=release)](https://github.com/ivxnszn/MacFan/releases/latest)
[![MIT License](https://img.shields.io/github/license/ivxnszn/MacFan)](LICENSE)

MacFan is a menu-bar app for people who compile on Apple Silicon. It shows how hot the Mac is, which project is heating it, and when macOS slowed it down. It can run the fans too, and it can tell Claude Code before a heavy build.

![The MacFan window: the pointer walks back through the last 90 minutes, and every number becomes the one of that moment](docs/screenshots/macfan.gif)

The picture is the reading. The near ridge is the temperature of the last 90 minutes, the far ridge is the speed of the fans, and the sun is as high as the processor is hot. Point at it, and every number on the page becomes the one of that moment, down to the project that was heating.

## Install

You need an Apple Silicon Mac and macOS 14 or later.

```sh
curl -fsSL https://raw.githubusercontent.com/ivxnszn/MacFan/main/Scripts/install.sh | zsh
```

[The script](Scripts/install.sh) downloads the latest release, checks it, and puts MacFan in your Applications folder. It needs neither Xcode nor your password. Run the same line again to update; if you installed fan control, the update asks for your password.

<details>
<summary>Install by hand, check where a copy comes from, or remove MacFan</summary>

You can also take `MacFan.zip` from the [releases page](https://github.com/ivxnszn/MacFan/releases/latest) and move the app to Applications yourself. MacFan is not notarized by Apple, so macOS stops the first launch of a copy downloaded with a browser: open **System Settings → Privacy & Security** and choose **Open Anyway**.

Every release is built in public by [this workflow](.github/workflows/release.yml), and `gh attestation verify MacFan.zip --repo ivxnszn/MacFan` proves that your copy came from it.

To remove MacFan and return the fans to macOS:

```sh
zsh /Applications/MacFan.app/Contents/Resources/Installer/uninstall.sh
```

</details>

## One look is enough

![The MacFan popover on a calm Mac, during a build, and while macOS slows the machine down](docs/screenshots/popover-moods.png)

Click the menu bar. The sentence answers first, the numbers come after. The colour of the sky says one thing only: how hot the processor is. When a reading is missing, the picture goes grey. Nothing is estimated.

## Claude Code knows when your Mac is hot

A hot Mac builds slowly, and nothing in the build log says so. An agent that sees a slow build looks for the cause in your code.

MacFan ships a read-only [MCP](https://modelcontextprotocol.io) server with one tool. This is what Claude reads:

```
CPU: 97°C
macOS thermal state: serious
System power: 45.0 W
Fans: 6740 RPM
Using the most energy: mobile-app (swift-frontend) 27.4 W, Docker (com.docker.krun) 8.1 W, api-server (node) 4.0 W
Local servers: :3000 mobile-app, :5432 postgres
Slowed by macOS in the last 24 h: 4 min 12 s
```

In Claude Code:

```
/plugin marketplace add ivxnszn/MacFan
/plugin install macfan@macfan
```

[The plugin](plugins/macfan) holds the server and a short skill that tells Claude when to ask: before a heavy build, or when one takes longer than usual. For the server alone, or for another agent, copy the command from **Projects → Claude Code** in the app.

The same tool works in a shell. `Scripts/claude-statusline.sh` puts the short form in the status line of Claude Code.

```console
$ macfan             # one line
97°C · 45 W · mobile-app · slowed by macOS
$ macfan --json      # everything, versioned
$ macfan --profile   # a hardware profile with no personal data
```

None of these can change a fan.

## The window

<table>
<tr>
<td width="50%"><img src="docs/screenshots/history.png" alt="The History page: a day of temperature, its peak, and 30 days on one sheet"></td>
<td width="50%"><img src="docs/screenshots/projects.png" alt="The Projects page: watts for each project, open ports, recent builds and the Claude Code command"></td>
</tr>
<tr>
<td><b>History.</b> 30 days on one sheet, one line for each day. Click a day to open it on its hottest moment. Builds, hot spells and slowdowns are listed next to it.</td>
<td><b>Projects.</b> Watts for each project, not for each anonymous process. How long every build took and how hot it ran. The ports that are listening, and a button that stops a server after asking.</td>
</tr>
<tr>
<td><img src="docs/screenshots/mac.png" alt="The Mac page: every sensor on one scale, fans, cores, memory, disk, network and battery"></td>
<td><img src="docs/screenshots/slowed.png" alt="The Now page at 103 degrees, under a red sky, while macOS slows the Mac down"></td>
</tr>
<tr>
<td><b>Mac.</b> Every sensor on one scale, the fans with their real limits, the load of each core, memory, disk, network and battery.</td>
<td><b>Slowed by macOS.</b> When the system holds the processor back, the sky turns red and the page names the project behind it.</td>
</tr>
</table>

**⌘K** finds a page, a mode, a sensor or a port. The picture and the fan curves also follow the arrow keys. MacFan speaks English and French.

## Fan control

MacFan is a complete monitor without it. Control is optional, experimental, and off until you install the helper from **Settings**, which asks for your password once.

| Mode | What it does |
| --- | --- |
| **Auto** | Leaves the fans to macOS. This is the default. |
| **Smart** | Starts them earlier, when the processor crosses your threshold, and lets go once it has settled. |
| **Max** | Asks for full speed. **Cool for 10 min** does it for ten minutes. |
| **Manual** | Sets a speed or a curve for each fan. From 90 °C it runs them at full speed until the Mac has cooled. |

Fans are not a toy, so the rules are strict:

- **A mode is shown as active only once the hardware confirms it.** What you read is what the fans were told, read back from them.
- **Every override expires.** If MacFan quits, crashes, sleeps, loses its sensor or stops answering for 12 seconds, a small root helper returns the fans to macOS.
- **The helper is narrow.** It accepts a handful of fixed orders, clamps every speed to the limits of your fans, and answers only the exact build it was installed with.
- **It checks before it promises.** Before the first command, the helper verifies that the fans obey. That runs them at full speed for a few seconds, so MacFan waits for heat, or for you to choose a mode.

Every mode, a normal quit and a forced quit at full speed were tested on real fans, on a MacBook Pro with an M3 Pro. Other models are not verified yet: [say how it went on yours](https://github.com/ivxnszn/MacFan/issues).

> Fan writes use private Apple Silicon interfaces that Apple does not support. They can stop working after a macOS update. Never run two fan controllers at once.

## Four styles, one truth

![The four styles of MacFan: Horizon, Paper, Pocket and Lines](docs/screenshots/styles.png)

**Horizon** is a landscape. **Paper** is black figures and a field of dots. **Pocket** is a handheld machine with keys that go down. **Lines** is one stepped curve for the temperature and one for the fans. Choose one in **Settings**, and every window follows. The readings and the buttons are the same in all four.

<details>
<summary>What the colours mean</summary>

| Horizon | Paper | Pocket | Lines | It means |
| --- | --- | --- | --- | --- |
| Green dawn | Green | Mint | Blue | CPU under 62 °C |
| Violet dusk | Violet | Yellow | Yellow | CPU from 62 °C |
| Orange sunset | Orange | Apricot | Orange | CPU from 82 °C |
| Red sky | Crimson | Red | Pink | macOS reports thermal pressure, or the CPU reached 97 °C |
| Grey, no sun | Grey | Grey | Grey | No temperature reading |

Colours change with two degrees of slack, so a Mac that hovers around a limit does not flicker.

</details>

## Private and light

**Everything stays on your Mac.** There is no account, no cloud service and no analytics. History is one SQLite file and the current reading one JSON file, both in `~/Library/Application Support/MacFan/`. Raw samples are kept for a day, one-minute summaries for a week, five-minute summaries for 30 days. You can clear them from the app.

**A tool that watches heat must not make any.** Continuous integration measures MacFan on every pull request, and refuses a change that takes more than 1% of one core at rest, 3% with the popover open, or 4% with the window open. Pictures move at ten frames a second, only while something in them moves and you can see it, and stand still when Reduce Motion or Low Power Mode is on. Measure your own with `zsh Scripts/measure-footprint.sh`.

## Build and test

MacFan is written in Swift 6 and SwiftUI, with no third-party package. You need Xcode 16 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
zsh Scripts/install-local.sh    # builds this folder and installs it like a download

xcodegen generate
swift test                      # portable rules, also on Linux
xcodebuild -project MacFan.xcodeproj -scheme MacFan \
  -destination 'platform=macOS,arch=arm64' test
```

Continuous integration runs the portable rules on Linux, the unit tests on macOS 15, macOS 26 and Xcode 27, and UI tests that photograph every screen in every state, in English and French. It also builds the file people download, then installs, updates and removes it on a clean Mac.

Those machines have no fans and no thermal sensors, so a green run does not prove fan control. The checks that need a real Mac are in [docs/OWNER_CHECKLIST.md](docs/OWNER_CHECKLIST.md). The pictures on this page show the fixed sample readings of the tests.

## Help

The most useful thing you can send takes no code: [the names of your Mac's sensors](Profiles/README.md). Apple documents none of them, and every model has its own. [CONTRIBUTING.md](CONTRIBUTING.md) lists other places to start, and explains how the code is laid out.

## More

[Quick start](docs/QUICKSTART.md) · [Name your Mac's sensors](Profiles/README.md) · [Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [Third-party notices](THIRD_PARTY_NOTICES.md)

MacFan is released under the [MIT License](LICENSE).
