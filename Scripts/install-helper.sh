#!/bin/zsh
# Installs the root helper that changes fan speeds, from inside an installed
# MacFan.app. Settings opens this script in Terminal, so the whole log is
# visible and macOS itself asks for the administrator password.
set -euo pipefail

INSTALLER="${0:A:h}"
APP="${INSTALLER:h:h:h}"
APP_BINARY="$APP/Contents/MacOS/MacFan"
CLI="$APP/Contents/Helpers/macfan"
HELPER_SOURCE="$APP/Contents/Helpers/MacFanHelper"

HELPER="/Library/PrivilegedHelperTools/local.macfan.helper"
PLIST="/Library/LaunchDaemons/local.macfan.helper.plist"
SUPPORT_DIR="/Library/Application Support/MacFan"
JOB="system/local.macfan.helper"

REPLACE_MACS_FAN_CONTROL=0
for argument in "$@"; do
  case "$argument" in
    --replace-macs-fan-control) REPLACE_MACS_FAN_CONTROL=1 ;;
    --help) print "Usage: install-helper.sh [--replace-macs-fan-control]"; exit 0 ;;
    *) print -u2 "Unknown option: $argument"; exit 2 ;;
  esac
done

fail() {
  print -u2 "$1"
  exit 1
}

[[ "$EUID" -ne 0 ]] || fail "Run this as your normal user, not with sudo. It asks for your password once."
[[ "${APP:t}" == "MacFan.app" && -x "$APP_BINARY" ]] || fail "Run the copy of this script that is inside MacFan.app."
[[ "${APP:h}" == "/Applications" || "${APP:h}" == "$HOME/Applications" ]] || fail "Move MacFan to your Applications folder first, then try again."

MFC_HELPER="/Library/PrivilegedHelperTools/com.crystalidea.macsfancontrol.smcwrite"
MFC_PLIST="/Library/LaunchDaemons/com.crystalidea.macsfancontrol.smcwrite.plist"
MFC_APP="/Applications/Macs Fan Control.app"
OTHER_CONTROLLER=0
if [[ -e "$MFC_HELPER" || -e "$MFC_PLIST" || -e "$MFC_APP" ]]; then OTHER_CONTROLLER=1; fi
if (( OTHER_CONTROLLER && ! REPLACE_MACS_FAN_CONTROL )); then
  print -u2 "Macs Fan Control is still installed. Two fan controllers must not run together."
  fail "Run this again with --replace-macs-fan-control to back it up, unload it, and install MacFan's helper."
fi

/usr/bin/codesign --verify --deep --strict "$APP" || fail "This copy of MacFan was modified after it was built. The helper was not installed."
/bin/zsh "$INSTALLER/check-signing.sh" "$APP" "$HELPER_SOURCE" "$CLI"

APP_DIGEST="$(/usr/bin/shasum -a 256 "$APP_BINARY" | /usr/bin/awk '{print $1}')"
APP_CDHASH="$(/usr/bin/codesign -dvvv "$APP" 2>&1 | /usr/bin/awk -F= '/^CDHash=/{print $2}')"
[[ "$APP_CDHASH" =~ '^[0-9a-f]{40}$' ]] || fail "The installed app has no readable code signature. The helper was not installed."

print "Administrator access is needed once, to install the helper that changes fan speeds."
/usr/bin/sudo -v

unload() {
  /usr/bin/sudo /bin/launchctl print "$1" >/dev/null 2>&1 || return 0
  /usr/bin/sudo /bin/launchctl kill SIGTERM "$1" >/dev/null 2>&1 || true
  sleep 1
  /usr/bin/sudo /bin/launchctl bootout "$1" >/dev/null 2>&1 || true
  ! /usr/bin/sudo /bin/launchctl print "$1" >/dev/null 2>&1
}

if (( OTHER_CONTROLLER )); then
  /usr/bin/osascript -e 'tell application "Macs Fan Control" to quit' >/dev/null 2>&1 || true
  unload system/com.crystalidea.macsfancontrol.smcwrite \
    || fail "Macs Fan Control's daemon is still loaded. Nothing was moved; restart the Mac and try again."
  MFC_BACKUP="$SUPPORT_DIR/Backups/MacsFanControl-$(/bin/date +%Y%m%d-%H%M%S)"
  /usr/bin/sudo /bin/mkdir -p "$MFC_BACKUP"
  for item in "$MFC_HELPER" "$MFC_PLIST" "$MFC_APP"; do
    [[ ! -e "$item" ]] || /usr/bin/sudo /bin/mv "$item" "$MFC_BACKUP/"
  done
  print "Macs Fan Control was unloaded and preserved at $MFC_BACKUP"
fi

if [[ -x "$HELPER" ]]; then
  /usr/bin/sudo "$HELPER" --restore-system \
    || fail "The existing MacFan helper could not confirm Auto. It was preserved for recovery."
fi
unload "$JOB" || fail "The existing MacFan helper could not be unloaded. Its files were not replaced."

CONFIG_TMP="$(/usr/bin/mktemp -t macfan-helper-config)"
trap '/bin/rm -f "$CONFIG_TMP"' EXIT
/usr/bin/plutil -create xml1 "$CONFIG_TMP"
/usr/bin/plutil -insert AllowedUID -integer "$UID" "$CONFIG_TMP"
/usr/bin/plutil -insert ExecutableSHA256 -string "$APP_DIGEST" "$CONFIG_TMP"
/usr/bin/plutil -insert AppCDHash -string "$APP_CDHASH" "$CONFIG_TMP"
/usr/bin/plutil -insert AppExecutablePath -string "$APP_BINARY" "$CONFIG_TMP"
/usr/bin/plutil -insert ProtocolVersion -integer 1 "$CONFIG_TMP"

/usr/bin/sudo /bin/mkdir -p "${HELPER:h}" "$SUPPORT_DIR"
/usr/bin/sudo /usr/sbin/chown root:wheel "$SUPPORT_DIR"
/usr/bin/sudo /bin/chmod 755 "$SUPPORT_DIR"
/usr/bin/sudo /usr/bin/install -o root -g wheel -m 755 "$HELPER_SOURCE" "$HELPER"
/usr/bin/sudo /usr/bin/install -o root -g wheel -m 600 "$CONFIG_TMP" "$SUPPORT_DIR/helper-config.plist"
/usr/bin/sudo /usr/bin/install -o root -g wheel -m 644 "$INSTALLER/local.macfan.helper.plist" "$PLIST"
# A helper copied out of a browser download may carry its quarantine mark,
# and macOS would refuse to start it. The password above is the consent.
/usr/bin/sudo /usr/bin/xattr -d com.apple.quarantine "$HELPER" 2>/dev/null || true
/usr/bin/sudo /usr/bin/codesign --verify --strict "$HELPER"

# Read-only. Status 69 means that there is no fan to control: the helper never
# starts on such a Mac, and nothing of it stays.
probe=0
/usr/bin/sudo "$HELPER" --check >/dev/null 2>&1 || probe=$?
if (( probe == 69 )); then
  /usr/bin/sudo /bin/rm -f "$HELPER" "$PLIST" "$SUPPORT_DIR/helper-config.plist"
  fail "This Mac has no fan that MacFan can control, so the helper was removed again. Monitoring works without it."
fi

/usr/bin/sudo /bin/launchctl enable "$JOB"
/usr/bin/sudo /bin/launchctl bootstrap system "$PLIST"
/usr/bin/sudo /bin/launchctl kickstart -k "$JOB"
sleep 1
/usr/bin/sudo /bin/launchctl print "$JOB" >/dev/null 2>&1 \
  || fail "The new helper did not remain loaded. Its files were preserved for diagnosis."
if ! /usr/bin/sudo "$HELPER" --check; then
  unload "$JOB" || true
  fail "The read-only hardware check failed. The helper was unloaded without attempting control."
fi

# A link puts the tool on the default PATH. A file that is not our link is left alone.
CLI_LINK="/usr/local/bin/macfan"
if [[ -L "$CLI_LINK" || ! -e "$CLI_LINK" ]]; then
  /usr/bin/sudo /bin/mkdir -p "${CLI_LINK:h}"
  /usr/bin/sudo /bin/ln -sfn "$CLI" "$CLI_LINK"
  print "Command-line tool ready: macfan --help"
fi

print "Fan control is installed. It starts in Auto, and returns to Auto on disconnect, sleep, or 12 seconds of silence."
