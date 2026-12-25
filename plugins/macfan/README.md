# MacFan for Claude Code

A hot Mac builds slowly, and nothing in the build log says so. With this plugin, Claude can look at the temperature of your Mac before it starts a heavy build, and tell a machine slowed down by macOS from a real regression in your code.

## You need

[MacFan](https://github.com/ivxnszn/MacFan) installed in `/Applications` and running, on an Apple Silicon Mac. Without it, the server does not start and the plugin does nothing.

## What it adds

- **An MCP server**, `macfan`, with one tool, `thermal_status`: processor temperature, fan speed, power in watts, whether macOS is slowing the machine down, the projects that use the most energy, and the local servers that are running.
- **A skill**, `before-a-build`, that tells Claude when to ask, and what to do with the answer.

## What it runs, reads and sends

The server is the `macfan` tool inside MacFan.app. It reads one file that MacFan writes on your Mac, `~/Library/Application Support/MacFan/status.json`. It opens no network connection, needs no account or key, and has no way to change a fan. The reading goes to Claude as part of your conversation, and it includes the folder names of the projects that heat the Mac and the names and ports of your local servers.

## Install

```
/plugin marketplace add ivxnszn/MacFan
/plugin install macfan@macfan
```
