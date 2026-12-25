#!/bin/zsh
# Returns the fans to macOS, then removes the helper, the command and the app.
# --purge-history also removes the history and the settings.
set -euo pipefail

PURGE_HISTORY=0
for argument in "$@"; do
  case "$argument" in
    --purge-history) PURGE_HISTORY=1 ;;
    --help) print "Usage: uninstall.sh [--purge-history]"; exit 0 ;;
    *) print -u2 "Unknown option: $argument"; exit 2 ;;
  esac
done

if [[ "$EUID" -eq 0 ]]; then
  print -u2 "Run this script as your normal user, not with sudo."
  exit 1
fi

HELPER="/Library/PrivilegedHelperTools/local.macfan.helper"
PLIST="/Library/LaunchDaemons/local.macfan.helper.plist"
CONFIG="/Library/Application Support/MacFan/helper-config.plist"
JOB="system/local.macfan.helper"
CLI_LINK="/usr/local/bin/macfan"

/usr/bin/osascript -e 'tell application id "local.macfan" to quit' >/dev/null 2>&1 || true

# Only fan control ever needed the password.
if [[ -e "$HELPER" || -e "$PLIST" || -e "$CONFIG" ]] || /bin/launchctl print "$JOB" >/dev/null 2>&1; then
  /usr/bin/sudo -v
  if [[ -x "$HELPER" ]]; then
    restored=0
    /usr/bin/sudo "$HELPER" --restore-system || restored=$?
    # 69: this Mac has no fan to give back.
    if (( restored != 0 && restored != 69 )); then
      print -u2 "Auto restoration could not be confirmed. The helper is being kept in place for recovery."
      exit 1
    fi
  elif /usr/bin/sudo /bin/launchctl print "$JOB" >/dev/null 2>&1; then
    print -u2 "The helper job is loaded but its recovery executable is missing. Files were not removed."
    exit 1
  fi
  if /usr/bin/sudo /bin/launchctl print "$JOB" >/dev/null 2>&1; then
    /usr/bin/sudo /bin/launchctl kill SIGTERM "$JOB" >/dev/null 2>&1 || true
    sleep 1
    /usr/bin/sudo /bin/launchctl bootout "$JOB" >/dev/null 2>&1 || true
    if /usr/bin/sudo /bin/launchctl print "$JOB" >/dev/null 2>&1; then
      print -u2 "The helper is still loaded. Its recovery files were not removed."
      exit 1
    fi
  fi
  /usr/bin/sudo /bin/rm -f "$HELPER" "$PLIST" "$CONFIG"
  print "The fans are back under macOS control and the helper is gone."
fi

if [[ -L "$CLI_LINK" && "$(/usr/bin/readlink "$CLI_LINK")" == */MacFan.app/* ]]; then
  /usr/bin/sudo /bin/rm -f "$CLI_LINK"
fi
for folder in "${MACFAN_INSTALL_DIR:-/Applications}" "$HOME/Applications"; do
  [[ ! -d "$folder/MacFan.app" ]] || /bin/rm -rf "$folder/MacFan.app"
done

if (( PURGE_HISTORY )); then
  /bin/rm -rf "$HOME/Library/Application Support/MacFan"
  /usr/bin/defaults delete local.macfan >/dev/null 2>&1 || true
  print "MacFan, its history and its settings were removed."
else
  print "MacFan was removed. Your history is still in ~/Library/Application Support/MacFan."
fi
