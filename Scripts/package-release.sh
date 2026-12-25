#!/bin/zsh
# Turns a Release build into the two files a release offers for download.
# Usage: zsh Scripts/package-release.sh <folder with MacFan.app> <output folder>
set -euo pipefail

APP="${1:?folder with MacFan.app}/MacFan.app"
OUTPUT="${2:?output folder}"

/usr/bin/codesign --verify --deep --strict --verbose=2 "$APP"
zsh "${0:A:h}/check-signing.sh" "$APP" "$APP/Contents/Helpers/"{macfan,MacFanHelper}
for file in install-helper.sh uninstall.sh check-signing.sh local.macfan.helper.plist; do
  [[ -f "$APP/Contents/Resources/Installer/$file" ]] || { print -u2 "$file is missing from the app."; exit 1; }
done

/bin/mkdir -p "$OUTPUT"
/usr/bin/ditto -c -k --keepParent "$APP" "$OUTPUT/MacFan.zip"
cd "$OUTPUT"
/usr/bin/shasum -a 256 MacFan.zip | tee MacFan.zip.sha256
/usr/bin/du -h MacFan.zip
