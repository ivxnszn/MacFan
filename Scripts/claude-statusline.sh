#!/bin/zsh
# Read-only status line for Claude Code. It never changes fan control and
# prints nothing when MacFan is closed.
command -v macfan >/dev/null 2>&1 && macfan 2>/dev/null
exit 0
