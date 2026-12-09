#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
swift build --configuration release --product ClearDesk
bin_dir=$(swift build --configuration release --show-bin-path)
app="dist/Clear Desk.app"
mkdir -p "$app/Contents/MacOS"
/usr/bin/install -m 755 "$bin_dir/ClearDesk" "$app/Contents/MacOS/ClearDesk"
/usr/bin/install -m 644 Packaging/Info.plist "$app/Contents/Info.plist"
/usr/bin/plutil -lint "$app/Contents/Info.plist"
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify --strict "$app"
printf 'Built %s\n' "$app"
