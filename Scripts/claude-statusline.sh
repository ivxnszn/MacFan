#!/bin/zsh
# Read-only Claude Code status line. It never changes fan control.
# Point Claude Code at this script, or run: macfan
set -euo pipefail
if command -v macfan >/dev/null 2>&1; then
  macfan
else
  echo "MacFan —"
fi
