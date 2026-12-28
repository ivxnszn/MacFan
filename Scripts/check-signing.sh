#!/bin/zsh
# Refuses a build that another process of the same user could attach to, and a
# helper that the app would not recognise.
# Usage: zsh Scripts/check-signing.sh <signed file>...
set -euo pipefail

for binary in "$@"; do
  signature="$(/usr/bin/codesign -dv "$binary" 2>&1)"
  entitlements="$(/usr/bin/codesign -d --entitlements - --xml "$binary" 2>/dev/null || true)"
  if [[ "$signature" != *flags=*runtime* ]]; then
    print -u2 "$binary is not signed with the hardened runtime. Build the Release configuration."
    exit 1
  fi
  if [[ "$entitlements" == *get-task-allow* ]]; then
    print -u2 "$binary allows debuggers to attach. Build the Release configuration."
    exit 1
  fi
  if [[ "${binary:t}" == MacFanHelper ]] \
    && ! /usr/bin/codesign --verify -R='identifier "local.macfan.helper"' "$binary" 2>/dev/null; then
    print -u2 "$binary is not signed as local.macfan.helper. MacFan would refuse its answers and never reach the fans."
    exit 1
  fi
done
print "Signatures checked: hardened runtime, no debugger access, helper name."
