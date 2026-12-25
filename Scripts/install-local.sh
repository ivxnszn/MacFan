#!/bin/zsh
# Builds MacFan from this folder, then installs it the way a download is.
set -euo pipefail

ROOT="${0:A:h:h}"
PRODUCTS="$ROOT/build/DerivedData/Build/Products/Release"
FAN_CONTROL=(--with-fan-control)
FORWARDED=()

for argument in "$@"; do
  case "$argument" in
    --app-only) FAN_CONTROL=() ;;
    --replace-macs-fan-control | --no-open) FORWARDED+=("$argument") ;;
    --help)
      print "Usage: zsh Scripts/install-local.sh [--app-only] [--replace-macs-fan-control] [--no-open]"
      exit 0
      ;;
    *) print -u2 "Unknown option: $argument"; exit 2 ;;
  esac
done

command -v xcodegen >/dev/null || { print -u2 "XcodeGen is required (for example: brew install xcodegen)."; exit 1; }
command -v xcodebuild >/dev/null || { print -u2 "Xcode is required to build MacFan. Open Xcode once and try again."; exit 1; }

cd "$ROOT"
xcodegen generate
xcodebuild -project MacFan.xcodeproj -scheme MacFan -configuration Release \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData build

zsh Scripts/check-signing.sh "$PRODUCTS/MacFan.app" "$PRODUCTS/MacFan.app/Contents/Helpers/"{macfan,MacFanHelper}
zsh Scripts/install.sh --from "$PRODUCTS/MacFan.app" "${FAN_CONTROL[@]}" "${FORWARDED[@]}"
