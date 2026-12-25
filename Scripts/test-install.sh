#!/bin/zsh
# Follows a download through its whole life on a Mac that never saw MacFan:
# install, launch, update, fan control, damaged copies, removal.
#
#   zsh Scripts/test-install.sh <folder with MacFan.zip and MacFan.zip.sha256>
#
# It installs and removes MacFan for real, so only CI runs it, on a machine
# that is thrown away.
set -euo pipefail
[[ -n "${CI:-}" ]] || { print -u2 "This replaces the MacFan of the Mac it runs on. It is meant for CI."; exit 1; }

release="${1:?folder with MacFan.zip}"
app="/Applications/MacFan.app"
tool="$app/Contents/Helpers/macfan"
helper_files=(/Library/PrivilegedHelperTools/local.macfan.helper /Library/LaunchDaemons/local.macfan.helper.plist "/Library/Application Support/MacFan/helper-config.plist")
scratch="$(/usr/bin/mktemp -d)"

fail() { print -u2 "FAILED: $1"; exit 1; }
step() { print "\n--- $1"; }
refuses() { # refuses <message> <command...>
  local message="$1" output; shift
  if output="$("$@" 2>&1)"; then print "$output"; fail "this should have been refused: $*"; fi
  print "$output"
  [[ "$output" == *"$message"* ]] || fail "expected \"$message\""
}
within() { # within <seconds> <command...>
  local deadline=$(( SECONDS + $1 )); shift
  until "$@" >/dev/null 2>&1; do
    (( SECONDS < deadline )) || return 1
    sleep 1
  done
}

/usr/bin/python3 -m http.server 8765 --bind 127.0.0.1 --directory "$release" >/dev/null 2>&1 &
server=$!
trap 'kill $server 2>/dev/null || true' EXIT
export MACFAN_DOWNLOAD_BASE=http://127.0.0.1:8765
within 10 /usr/bin/curl -fsS "$MACFAN_DOWNLOAD_BASE/MacFan.zip.sha256" || fail "the download server did not start"

step "The one-line install, as the README gives it"
/bin/cat Scripts/install.sh | zsh
within 15 /usr/bin/pgrep -x MacFan || fail "MacFan did not open"
sleep 3
/usr/sbin/screencapture -x "$release/first-launch.png" || true
within 45 "$tool" || fail "the macfan command has no reading: $("$tool" 2>&1 || true)"
"$tool"
"$tool" --version
"$tool" --profile
print '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}' | "$tool" mcp | /usr/bin/grep '"name":"macfan"'

step "An update keeps the previous version aside"
/bin/cat Scripts/install.sh | zsh -s -- --no-open
backups=("$HOME/Library/Application Support/MacFan/Backups/"MacFan-*(N/))
(( ${#backups} == 1 )) || fail "expected one kept version, found ${#backups}"

step "Fan control, from the app alone, on a Mac without fans"
refuses "no fan that MacFan can control" zsh "$app/Contents/Resources/Installer/install-helper.sh"
for file in "${helper_files[@]}"; do [[ ! -e "$file" ]] || fail "$file was left behind"; done
! sudo launchctl print system/local.macfan.helper >/dev/null 2>&1 || fail "the helper is still loaded"

step "A modified app and a damaged download are refused"
/usr/bin/ditto "$app" "$scratch/MacFan.app"
print "changed" >> "$scratch/MacFan.app/Contents/Resources/Installer/install-helper.sh"
refuses "modified after it was built" zsh Scripts/install.sh --no-open --from "$scratch/MacFan.app"
/usr/bin/head -c 100000 "$release/MacFan.zip" > "$scratch/MacFan.zip"
/bin/cp "$release/MacFan.zip.sha256" "$scratch/"
refuses "download is damaged" env MACFAN_DOWNLOAD_BASE="file://$scratch" zsh Scripts/install.sh --no-open
/usr/bin/codesign --verify --deep --strict "$app" || fail "the installed app was touched"

step "Removal, from the app alone"
zsh "$app/Contents/Resources/Installer/uninstall.sh" --purge-history
[[ ! -e "$app" ]] || fail "the app is still there"
[[ ! -e "$HOME/Library/Application Support/MacFan" ]] || fail "the history is still there"
! /usr/bin/defaults read local.macfan >/dev/null 2>&1 || fail "the settings are still there"

print "\nInstalled, updated, refused and removed as documented."
