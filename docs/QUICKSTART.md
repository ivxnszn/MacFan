# MacFan quick start

MacFan lives in the menu bar. Click the fan to see how your Mac is doing, or open the dashboard for **Now**, **History**, and **Machine**.

## A safe first run

1. Start in **Auto**. This leaves every fan under macOS control.
2. Let the app collect a few minutes of CPU temperature and RPM history.
3. Open **Now** to inspect the temperature timeline, fan response, and the latest explanation cards.
4. Use **History** for the longer recap, and **Machine** for sensors, battery, and local coder diagnostics.
5. Install the helper from **Settings** only if you want to try Smart, Max, or Manual control.

## Styles

MacFan has four: **Horizon**, **Paper**, **Pocket** and **Lines**. Choose one at the top of **Settings**, or under **Style** in the menu of the popover. It changes every window at once, never what they show.

## Modes

- **Auto** — macOS manages the fans. This is the default and the safest mode.
- **Smart** — requests stronger cooling above the configured threshold and releases it only after the temperature has settled.
- **Max** — requests the discovered hardware maximum for every fan.
- **Manual** — exposes a bounded target for each fan. The slider never exceeds the hardware limits reported by the helper. Once you have unlocked Manual in the dashboard, the gauge of the popover sets every fan at once.

If a mode is dimmed or says setup is required, the app is still monitoring normally; control has simply not passed its hardware check. A helper that has not been asked to run that check yet can still accept an explicit Max, Smart, Manual, or ten-minute request. That check runs the fans at full speed for a few seconds. Checking status only re-reads the helper and does not spin them.

## Reading the charts

The fan chart keeps actual RPM separate from MacFan’s requested target and the macOS target, so a firmware refusal is visible instead of being hidden behind a misleading “active” state.

Click an evidence card, peak, or sensor to reveal the supporting interval and technical detail. Change the range in the upper-right to compare a recent episode with the last day, week, or month.

## Cool for 10 min

Click **Cool for 10 min**, Option-click the menu-bar icon, or use the shortcut of the same name, to run the fans at full speed for ten minutes. The shortcut asks for authentication. The button becomes a countdown that stops it, and Auto is restored automatically when it ends.

## Local tools

Installing the helper also adds the `macfan` command. `macfan --json` reads the status file the app writes, and `macfan mcp` is a read-only stdio server for a coding agent. **Machine → Claude Code** has the command that connects it. None of these can change fan speeds.

## Troubleshooting

If the helper is unavailable, for example after you replaced the app, open **Settings**, choose **Install or repair helper** and allow the administrator prompt. Quit other fan controllers before retrying. If control still cannot be verified, leave MacFan in Auto: monitoring and history do not depend on the helper.
