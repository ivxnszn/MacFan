#!/bin/zsh
# Read-only status line for Claude Code. It never changes fan control and
# prints nothing when MacFan is closed.
for tool in {,~}/Applications/MacFan.app/Contents/Helpers/macfan; do
  [[ -x "$tool" ]] && { "$tool" 2>/dev/null; break; }
done
exit 0
