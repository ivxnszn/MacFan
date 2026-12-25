---
name: before-a-build
description: Check the temperature of this Mac before a heavy, parallel or repeated build or test run, or when one takes longer than usual. Use on macOS when the MacFan tools are connected.
---

# Before a heavy build

Call `thermal_status` from the `macfan` server once, before the work starts. It only reads; it cannot change a fan.

- **Calm or warm, not slowed by macOS:** go ahead, and do not mention the temperature.
- **Slowed by macOS:** the build will take longer than usual, and more parallel jobs will not make it faster. Say so in one sentence, name the project that heats the Mac if the reading names one, and offer to run fewer jobs or to build only what changed.
- **Another project is heating the Mac:** tell the user which one. Never stop it yourself.
- **No current reading:** MacFan is closed. Carry on without it, and do not ask the user to open it.

When a build was slower than expected, call the tool again before looking for a cause in the code: a slowdown by macOS explains a slow run without any regression.

Report the numbers the tool gives. Do not estimate a temperature.
