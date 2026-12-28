# Changelog

All notable changes to MacFan are documented here.

## [0.10.0] — 2026-12-28

The whole app, drawn again from the pixels up. The window is now a picture, one page, and one row that changes the fans.

This is also the first version whose fan control was tested on real fans: every mode, a normal quit and a forced quit at full speed, on a MacBook Pro with an M3 Pro. If you have another model, please [say how it went](https://github.com/ivxnszn/MacFan/issues).

If you installed fan control with an earlier version, run the install line again. It updates the helper too, and asks for your password.

### The window

- The picture at the top is the reading: 90 minutes of temperature and fan speed, edge to edge, in the style you chose.
- Point at the picture and every number on the page becomes the one of that moment: the temperature, the load, and which project was heating. Click to keep it, use the arrow keys to walk through it, press Escape to come back.
- Two sentences say how the Mac is and why, in plain words.
- Fan control never leaves the window. Point at a mode to read what it would do before you choose it; Smart and Manual open their settings above the row.
- Four pages: Now, History, Projects and Mac, on ⌘1 to ⌘4.
- ⌘K finds a page, a mode, a sensor, a port, a range or a setting.

### History

- A month on one sheet: one line for each day, one square for each five minutes. Click a day to open it.
- What stood out: builds, hot spells and slowdowns, newest first. Point at one to see it on the picture.
- Who was heating is written down every minute and kept for 30 days, on this Mac only. Builds are kept too.

### Projects and Mac

- What heats, what listens and what was built share one page.
- Each fan shows its speed, its limits, and what macOS or MacFan asked of it.
- Every sensor sits on one scale, with its lowest and highest reading since MacFan started. Open one to see its curve, or pin it to compare.

### Popover

- The same picture as the window, with the same pointer, then the answer, the button and the four modes.

### Fixed

- Fan control reaches the fans. The helper was signed under a made-up name, so the app refused its answers and stayed on “Reading only” even after the installer had said that everything was fine. The installer now checks the name first.
- Leaving a Manual curve for Smart or Max could let one last order of the curve through after the change. The fans then held a speed that the screen did not show. The mode that is leaving no longer sends anything.
- The first Manual curve no longer copies the speed the fans have at that moment. Opened while they were at full speed, it asked for the maximum from 60 °C on.
- Manual keeps the fans when the Mac gets very hot. Above 92 °C the helper used to give them back to macOS, which stopped them first: on a busy Mac the temperature went on to 100 °C. Manual now runs them at full speed from 90 °C, says so, and returns to your speed once the Mac has cooled.
- A Manual curve no longer answers every jump of one core. It follows a smoothed temperature below 82 °C, so the fans stop hunting, and the reading itself from there on.
- A speed set for one fan while another was being applied is no longer lost. It goes out next.
- Auto stays on screen while MacFan holds the fans, even if their readings disappear.
- The first-use warning, that the fans run at full speed for a moment, now shows for every mode you point at.
- Only the time that was really recorded counts in an average, and the page says how much that is.
- The fans are no longer called slow when the samples are too far apart to tell.
- A build and the heat it caused are told once, on both days if it crossed midnight.
- A fan that is read for the first time after Manual was unlocked gets its own curve. It no longer keeps one speed while the other follows the temperature.
- Points of a fan curve move with the arrow keys and with VoiceOver, in temperature too.
- Clearing the history says everything it removes.

## [0.9.0] — 2026-12-25

The first version anyone can download.

This build was tested on hosted Macs, which have no fans, no temperature sensors and no battery. Monitoring is safe to try: it only reads. Fan control is optional, off until you install it, and experimental in this version. If you try it, please [say how it went](https://github.com/ivxnszn/MacFan/issues), with your Mac model.

### Install

- One line installs MacFan from its latest release, without Xcode or a password. The same line updates it.
- The app carries its fan helper, its installer and its uninstaller. Settings installs fan control from a downloaded copy.
- On a Mac without fans, the installer says so and leaves nothing behind.
- Releases are built in public and can be verified. CI installs, updates and removes the exact file that people download.
- The first launch opens the popover, so you can see where MacFan lives.

### Four styles

- Horizon, Paper, Pocket and Lines: four complete looks, chosen in Settings or in the menu of the popover. Each has its own layout, figures, buttons and colours, in the popover, the dashboard and the settings. All of them show the same readings.
- The temperature is the largest thing on the screen, and colour means one thing only: how hot the processor is.
- The trend says how the temperature moved in ten minutes, or since the click that asked for cooling.
- Point at a curve to read the time and the temperature.
- When a reading is missing, the picture goes grey instead of guessing.
- A few secrets. None of them ever covers a live temperature.

### Fans

- One large button cools the Mac for ten minutes, then becomes the button to stop.
- Once Manual is unlocked, a gauge in the popover sets the speed of every fan at once.
- MacFan no longer runs the fans at full speed on a cool Mac. The hardware check waits for heat, or for you to choose a mode.
- The helper answers only the exact build it was installed with, and Release builds refuse debuggers.
- The ten-minute shortcut asks for authentication.
- Smart and Keep cool start on a Mac that is already hot. The hardware check refused to run from 80 °C, just when they were needed; the first verified full speed now counts as the check.
- The last speed you choose is the one the fans get, even if you change your mind while the previous one is being applied.

### For coders

- Energy is measured in watts per project.
- Recent builds, a journal of macOS slowdowns, and listening ports you can open or stop.
- The `macfan` command and its read-only MCP server ship inside the app. The dashboard shows the command that connects Claude Code.

### Fixed

- The Memory, Network and Disk pages drew the CPU temperature. Each one now draws its own readings, or its capacity for the disk.
- On the Machine page two sampling loops cut each other off, and on Now none was running. One loop now serves the whole dashboard.
- The 24-hour recap no longer suggests cleaning the vents whenever the Mac gets hot, and its cool share is the real share of recorded time.
- Reading a day of history is about ten times faster.
- History junctions, memory, network counters and battery capacity.
- Network speeds no longer mix kilobytes with a megabyte unit, and disk sizes match the Finder.
- The dashboard window can no longer be made so small that both of its sides are cut.
- The dashboard opens inside the screen, whatever its size, and cards never leave one of them alone on a row.
- Fan control explains itself once, in one sentence, instead of repeating its status three times.
- After you stopped a server from the ports list, the confirmation stayed on screen until the next action. It now leaves by itself.
- The popover was rebuilt from scratch whenever any setting changed, which closed what was open in it. Only a change of language does that now.
- Deleting the history now removes it from the disk, not only from the lists.
- A discharging battery that macOS reports as an unsigned number no longer loses its power reading.

### Weight

- MacFan is written in Swift 6: the compiler checks that no value is shared between threads by accident. Its views use Observation, so each part of the screen redraws only when a value it shows has changed.
- Recording the history costs a third of what it did, and the settings window costs nothing once closed.
- Digits change at once, like on the display they imitate, instead of rolling at every reading.
- The open dashboard went from 4.3% to under 2% of one core in CI, and from 45 to 40 MB.
- Pictures move only while something in them does. A quiet Mac is drawn once.
- One walk over the processes now finds both the energy per project and the listening ports. There were two.
- `Scripts/measure-footprint.sh` reports what MacFan costs in processor time and memory. CI runs it on every pull request and fails above 1% of one core at rest, 3% with the popover open, or 4% with the dashboard open.

### Contribute

- A profile in `Profiles/` names the sensors of one Mac model, and MacFan uses it. **Machine → Name this Mac's sensors** prepares one.
- A Claude Code plugin with the read-only server and a skill that checks the Mac before a heavy build.

### Languages

- English and French everywhere, including alerts, units, times and decimal separators, switchable without a restart.

## [0.1.2] — 2026-07-15

This release is a focused UX, performance, and telemetry-quality pass. It keeps MacFan compact and responsive while making the Battery workspace and menu-bar popover more useful at a glance.

### What changed

- **Reduced UI clunkiness:** page changes no longer animate or relayout the full dashboard, chart work is isolated, navigation selection glides inside its own control, and the dashboard hierarchy is reused instead of rebuilt.
- **Paused hidden work:** Overview, Insights, Battery, and live metric detail samplers stop when their page or dashboard is not visible; charging motion also stops when it cannot be seen.
- **Improved Battery workspace:** large live charge visualization, real cell-side power flow, capacity-backed health, temperature, cycle context, progressive detail panels, and explicit Done/Escape exits.
- **Made battery telemetry truthful:** charging, discharging, connected-idle, and unknown states are distinct; time estimates follow only a confirmed direction; contradictory idle wattage and missing adapter state are not invented.
- **Improved battery history:** samples are deduplicated at the hardware cadence and sessions split cleanly after visibility gaps or an energy-direction change. The chart now exposes its scale, time range, signed power flow, and VoiceOver summary.
- **Refined the menu-bar popover:** CPU/GPU/memory/battery vitals are equatable and lightweight, long verdicts fall back to a two-row layout, and vital cells deep-link to the relevant dashboard page.
- **Polished interaction details:** reduced repeated symbol motion, respected Reduce Motion, added responsive tab fallbacks, dynamic battery icons, scoped toast animation, and clearer compact status language.
- **Kept live drill-down live:** CPU, memory, network, and disk detail pages now own a visibility-gated session sampler without invalidating the dashboard root.
- **Documented the work:** added `UX_PERFORMANCE_PROGRESS.md` as a resumable implementation and validation record.

### Validation

- 111 unit tests pass.
- 3 UI tests pass, including every dashboard tab, Battery detail disclosure, and compact popover controls.
- arm64 Debug and Release builds pass with whole-module optimization.
- Visual inspection completed on live M3 Pro telemetry.
- No personal paths, credentials, telemetry databases, signing identities, or machine-specific configuration were added.

## [0.1.1] — 2026-07-14

This patch restores the dedicated battery workspace from the premium MacFan design pass and keeps battery information useful without adding generic dashboard noise.

### What changed

- **Restored the Battery tab** with a large live charge graphic, percentage, battery state, remaining time, cell power, health, and temperature at a glance.
- **Added progressive battery detail** for current, voltage, cycle count, and a discharge-history chart without overwhelming the compact view.
- **Clarified power semantics**: MacFan labels cell-side power as an estimate from current × voltage and does not present the adapter rating as battery consumption.
- **Moved battery analysis out of the generic metric grid** so the Overview stays focused on thermal and fan behavior while the Battery tab gets the space it needs.
- **Added accessible Battery controls** with stable identifiers and spoken labels for charge, electrical details, and history disclosures.
- **Refined release metadata** to version 0.1.1 and removed internal terminology from the Battery tab subtitle.

### Validation

- arm64 Debug and Release builds pass.
- 103 unit tests pass.
- Battery tab, electrical disclosure, and discharge-history interaction verified on the target Mac.

## [0.1.0] — 2026-07-13

This is the first complete public release of MacFan: a local-first thermal monitor with carefully guarded, experimental fan control for Apple Silicon Macs.

### What’s new

- **A focused dashboard** with Overview, Insights, Sensors, and System areas instead of generic system-monitor clutter.
- **CPU temperature as the headline signal**, with a live trend, peak temperature, thermal state, and plain-language explanations.
- **Compact menu-bar popover** with fast Auto, Smart, Max, and Manual actions, live fan status, and a route to the full dashboard.
- **Per-fan controls** that let you select a discovered fan and tune its target when hardware control is available.
- **Smart Boost and Max modes** with clear control-state feedback, bounded targets, and automatic return to macOS control when safety conditions require it.
- **Thermal history and insights** with linked temperature/RPM charts, selectable ranges, peak annotations, thermal episodes, and evidence-based summaries.
- **Sensor investigation tools** with search, categories, sensor comparison, technical details, and per-sensor statistics.
- **System information** for CPU cores, memory, GPU, battery, disk, network activity, and hardware identity—shown progressively so the app stays compact.
- **A refined dark indigo interface** with consistent typography, calmer cards, accessible labels, responsive controls, and reduced redraw work while scrolling or sampling.
- **Local-only operation** with no account, cloud service, analytics, or telemetry upload.
- **A guarded helper architecture** that accepts semantic fan operations only, validates callers and limits, requires a heartbeat, and restores System control on app/helper failure, sleep/wake, invalid telemetry, or expiry.

### Reliability and quality

- 103 deterministic unit tests covering fan limits, Smart Boost hysteresis, expert curves, history retention, rollups, sensor statistics, insights, and safety behavior.
- UI coverage for dashboard launch, progressive disclosure, every main tab, compact popover controls, and both-fan visibility.
- arm64-native Release build validated on macOS.
- No personal paths, credentials, telemetry databases, signing identities, or machine-specific configuration included in the repository.

### Important limitations

Fan writes use private Apple Silicon interfaces and are not supported by Apple. Monitoring and history work without the helper; direct control is enabled only after the local helper verifies that the hardware responds. Another fan controller or a future macOS/firmware update may limit or reject control requests.
