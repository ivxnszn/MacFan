#!/bin/zsh
# Installs MacFan from its latest release. No Xcode, no password.
#
#   curl -fsSL https://raw.githubusercontent.com/ivxnszn/MacFan/main/Scripts/install.sh | zsh
#   ... | zsh -s -- --with-fan-control   # also installs the helper, asks for your password
#
# Everything runs inside main, so a download cut short runs nothing.
set -euo pipefail

usage() {
  print "Usage: install.sh [--with-fan-control] [--version 0.10.0] [--no-open]"
  print "                  [--from path/to/MacFan.app] [--replace-macs-fan-control]"
}

fail() {
  print -u2 "$1"
  exit 1
}

quit_running_app() {
  /usr/bin/pgrep -x MacFan >/dev/null || return 0
  /usr/bin/osascript -e 'tell application id "local.macfan" to quit' >/dev/null 2>&1 || true
  for _ in {1..20}; do
    /usr/bin/pgrep -x MacFan >/dev/null || return 0
    sleep 0.5
  done
  fail "MacFan is still open. Quit it from its menu, then run this again."
}

main() {
  local source="" version="" fan_control=0 open_app=1
  local -a helper_arguments=()
  while (( $# )); do
    case "$1" in
      --with-fan-control) fan_control=1 ;;
      --replace-macs-fan-control) fan_control=1; helper_arguments+=("$1") ;;
      --version) version="${2:?--version needs a number}"; shift ;;
      --from) source="${2:?--from needs a path}"; shift ;;
      --no-open) open_app=0 ;;
      --help) usage; return 0 ;;
      *) usage >&2; fail "Unknown option: $1" ;;
    esac
    shift
  done

  (( EUID != 0 )) || fail "Run this as your normal user, not with sudo."
  [[ "$(/usr/sbin/sysctl -n hw.optional.arm64 2>/dev/null || true)" == 1 ]] || fail "MacFan needs a Mac with Apple Silicon."
  local macos="$(/usr/bin/sw_vers -productVersion)"
  (( ${macos%%.*} >= 14 )) || fail "MacFan needs macOS 14 or later. This Mac runs $macos."

  if [[ -z "$source" ]]; then
    work="$(/usr/bin/mktemp -d)"
    trap '/bin/rm -rf "$work"' EXIT
    local base="https://github.com/ivxnszn/MacFan/releases"
    if [[ -n "$version" ]]; then base+="/download/v${version#v}"; else base+="/latest/download"; fi
    base="${MACFAN_DOWNLOAD_BASE:-$base}"
    print "Downloading MacFan..."
    for file in MacFan.zip MacFan.zip.sha256; do
      /usr/bin/curl -fsSL --retry 3 -o "$work/$file" "$base/$file" || fail "Could not download $base/$file"
    done
    (cd "$work" && /usr/bin/shasum -a 256 -c MacFan.zip.sha256 >/dev/null) || fail "The download is damaged. Run this again."
    /usr/bin/ditto -x -k "$work/MacFan.zip" "$work"
    source="$work/MacFan.app"
  fi

  [[ -d "$source" ]] || fail "MacFan.app was not found at $source"
  /usr/bin/codesign --verify --deep --strict "$source" || fail "This copy of MacFan was modified after it was built. Nothing was installed."

  local folder="${MACFAN_INSTALL_DIR:-/Applications}"
  if [[ -z "${MACFAN_INSTALL_DIR:-}" && ! -w "$folder" ]]; then folder="$HOME/Applications"; fi
  /bin/mkdir -p "$folder"
  local target="$folder/MacFan.app"

  # An installed helper trusts the current executable only. If authorization
  # is cancelled, leave that working pair in place and the app running.
  if [[ -e "/Library/PrivilegedHelperTools/local.macfan.helper" ]]; then
    fan_control=1
    print "Updating fan control requires administrator access."
    /usr/bin/sudo -v </dev/null || fail "Could not authorize fan control. Nothing was replaced."
  fi

  quit_running_app
  # Outside Applications and without the .app suffix, so Spotlight only ever
  # finds one MacFan. The helper answers one path, so no second copy may stay.
  local -aU installed=("$target" "$HOME/Applications/MacFan.app")
  local backup="$HOME/Library/Application Support/MacFan/Backups/MacFan-$(/bin/date +%Y%m%d-%H%M%S)"
  local copy
  for copy in "${installed[@]}"; do
    [[ -d "$copy" ]] || continue
    while [[ -e "$backup" ]]; do backup+="-2"; done
    /bin/mkdir -p "${backup:h}"
    /bin/mv "$copy" "$backup"
    print "The previous version is kept in $backup"
  done
  /usr/bin/ditto "$source" "$target"
  print "MacFan is installed in $folder"

  # The helper answers one exact build. An update has to introduce the new one.
  if (( fan_control )); then
    /bin/zsh "$target/Contents/Resources/Installer/install-helper.sh" "${helper_arguments[@]}" </dev/null
  fi

  if (( open_app )); then
    /usr/bin/open "$target"
    print "MacFan is open. Look for the fan in your menu bar."
  fi
}

main "$@"
