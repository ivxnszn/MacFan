# Owner checklist

These checks need the owner's Apple Silicon Mac. Hosted CI has no fans, no battery, and no sleep cycle. Nothing here is a release, and nothing should be merged to `main` without owner approval.

## First commands

```sh
sw_vers -productVersion
ioreg -rn AppleSmartBattery | grep -oE '"(Temperature|VirtualTemperature|CycleCount|DesignCapacity)" ?= ?[0-9]+'
```

A battery temperature near 20 °C should read about 2930 if MacFan's scaling is right. About 2000 would match the Stats conversion. Do not change the conversion without that measurement.

## Download

CI installs and removes the download on a Mac without fans. What it cannot show:

- Install with the line from the README on a Mac that never had MacFan. The popover must open by itself, with a real temperature.
- **Settings → Install or repair helper** must work from that downloaded copy, then Max must move the fans.
- Download `MacFan.zip` with a browser. **Open Anyway** must be enough to open it, and Settings must still be able to install the helper.
- Run the install line again with fan control installed. Control must still work after the update.

## Hardware

- With the helper installed and Keep cool on, open MacFan on a cool Mac. The fans must stay at rest: the hardware check waits for heat or for a mode you choose.
- Rebuild the app without running the installer. The helper must refuse it, and MacFan must say that control needs the installer.
- Keep-cool re-arms after sleep and wake.
- Settings opens in its own window.
- Battery health appears on this macOS version, including the `BatteryData.DesignCapacity` fallback.
- App Nap does not stall the 2-second control heartbeat past the 12-second lease.
- The installer enables the helper before bootstrapping it.

## Coder tools

- Start a real build (`xcodebuild`, `swift build`, or `cargo build`) and confirm Projects shows that project, the build under Recent builds, and any thermal slowdown.
- Confirm `macfan --json` matches the running app, from a new Terminal window.
- Run the command from **Projects → Claude Code**, then ask Claude Code for the temperature.
- Confirm `macfan mcp` answers `thermal_status` and never offers fan control.
- Run the **Cool for 10 minutes** shortcut once. It should ask for authentication, then start the burst in the running app. A `defaults write` of `macfan.coolBurstRequestedAt` must not start a burst.
- Stop a local development server from Projects only after the confirmation dialog.

## 1.0 measurements

`zsh Scripts/measure-footprint.sh` prints the first three figures below. CI runs it on every pull request, on a virtual machine without sensors, so a real Mac has the last word.

- Popover closed: under 0.5% CPU and under 60 MB.
- Popover open with the picture moving, in every style: under 3% CPU.
- Dashboard open: under 4% CPU.
- 48 hours with sleep and wake, no crash.
- Without helper, without fans, without a battery, or with a silent sensor, the copy stays clear.

## Styles

- Choose each of the four styles in Settings with the popover and the dashboard open. Every window must follow at once, without a flash of the old colours.
- In Manual, drag the gauge of the popover. Every fan must reach the chosen share of its range, and never stop.
- On a Mac above 80 °C whose fans have not been checked since the start, choose Smart. The fans must go to full speed, without a first refusal.
- In Horizon, the wind and the fan of the menu bar must stand still when the real fans do. So must the fan in Pocket.

## Secrets

- In Horizon, click the salamander.
- Type `salamander`. The caption should appear once, even if the picture is not focused.
- At 11:11, nothing covers the temperature.
