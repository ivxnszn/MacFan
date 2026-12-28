# MacFan quick start

MacFan lives in the menu bar. Click the fan to see how your Mac is doing, or open the window for **Now**, **History**, **Projects** and **Mac**.

## A safe first run

1. Start in **Auto**. This leaves every fan under macOS control.
2. Let the app collect a few minutes of CPU temperature and RPM history.
3. Open **Now** and point at the picture: every number becomes the one of that moment.
4. Use **History** for a day, a week or a month, **Projects** for what heats, builds and listens, and **Mac** for the sensors, the cores and the battery.
5. Install the helper from **Settings** only if you want to try Smart, Max, or Manual control.

## Styles

MacFan has four: **Horizon**, **Paper**, **Pocket** and **Lines**. Choose one at the top of **Settings**, or under **Style** in the menu of the popover. It changes every window at once, never what they show.

## Modes

- **Auto** — macOS manages the fans. This is the default and the safest mode.
- **Smart** — requests stronger cooling above the configured threshold and releases it only after the temperature has settled.
- **Max** — requests the discovered hardware maximum for every fan.
- **Manual** — exposes a bounded target for each fan. The slider never exceeds the hardware limits reported by the helper. Once you have unlocked it, the gauge under the modes sets every fan at once, in the window and in the popover. From 90 °C, Manual runs the fans at full speed until the Mac has cooled.

If a mode is dimmed or says setup is required, the app is still monitoring normally; control has simply not passed its hardware check. A helper that has not been asked to run that check yet can still accept an explicit Max, Smart, Manual, or ten-minute request. That check runs the fans at full speed for a few seconds. Checking status only re-reads the helper and does not spin them.

Point at a mode to read what it would do.

## Reading the picture

The high line is the temperature of the processor, the second one the speed of the fans. In Horizon they are the two ridges. Point to read a moment, click to keep it, walk with the arrow keys, and press Escape to come back to now.

In **History**, the sheet under the picture holds 30 days, one line for each day. Click a day to open it. Point at a line of **What stood out** to see it on the picture.

## Cool for 10 min

Click **Cool for 10 min**, Option-click the menu-bar icon, or use the shortcut of the same name, to run the fans at full speed for ten minutes. The shortcut asks for authentication. The button becomes a countdown that stops it, and Auto is restored automatically when it ends.

## Local tools

Installing the helper also adds the `macfan` command. `macfan --json` reads the status file the app writes, and `macfan mcp` is a read-only stdio server for a coding agent. **Projects → Claude Code** has the command that connects it. None of these can change fan speeds.

## Troubleshooting

If the helper is unavailable, for example after you replaced the app, open **Settings**, choose **Install or repair helper** and allow the administrator prompt. Quit other fan controllers before retrying. If control still cannot be verified, leave MacFan in Auto: monitoring and history do not depend on the helper.
