#!/bin/bash
# Builds "Reminders Backup.app" with Apple's command line tools. Xcode isn't needed.
#
#   app/build.sh             Build into app/build/
#   app/build.sh --install   Build, then copy to /Applications
#   app/build.sh --testing   Build with made-up demo data and an engine check (see AGENTS.md)
set -euo pipefail
cd "$(dirname "$0")"
flags=(-O) out=build install=no
case "${1:-}" in
  "") ;;
  --install) install=yes ;;
  --testing) flags=(-Onone -D TESTING); out=build/testing ;;
  *) echo "Unknown option $1" >&2; exit 2 ;;
esac
app="$out/Reminders Backup.app"
rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
# A separate ID, so test runs never touch the real app's settings.
id=io.github.mohansha.reminders-backup; [ "$out" = build ] || id=$id.testing
plutil -replace CFBundleIdentifier -string "$id" "$app/Contents/Info.plist"
swiftc "${flags[@]}" -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos14.0" Sources/*.swift -o "$app/Contents/MacOS/RemindersBackup" &
build=$!
swift icon.swift "$out/AppIcon.iconset" && iconutil -c icns "$out/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
wait $build
# Signed for this Mac only. Sharing the app needs an Apple Developer certificate.
codesign --force --sign - "$app"
echo "Built $app"
if [ "$install" = yes ]; then
  target="/Applications/Reminders Backup.app"
  if pgrep -qf "$target/Contents/MacOS/"; then echo "Quit Reminders Backup first, then run this again." >&2; exit 1; fi
  rm -rf "$target"; ditto "$app" "$target"
  echo "Installed $target"
fi
