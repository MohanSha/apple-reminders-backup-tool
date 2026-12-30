#!/bin/bash
# Builds "Reminders Backup.app" with Apple's command line tools. Xcode isn't needed.
#
#   app/build.sh             Build into app/build/
#   app/build.sh --install   Build, then copy to /Applications
#   app/build.sh --release   Build for Apple silicon and Intel, then make the .dmg and .zip for a GitHub release
#   app/build.sh --testing   Build with made-up demo data and an engine check (see AGENTS.md)
set -euo pipefail
cd "$(dirname "$0")"
flags=(-O) out=build install=no archs=($(uname -m))
case "${1:-}" in
  "") ;;
  --install) install=yes ;;
  --release) out=build/release; archs=(arm64 x86_64) ;;
  --testing) flags=(-Onone -D TESTING); out=build/testing ;;
  *) echo "Unknown option $1" >&2; exit 2 ;;
esac
app="$out/Reminders Backup.app"
rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
cp ../LICENSE "$app/Contents/Resources/LICENSE.txt"  # The license asks that everyone who gets the app gets its terms.
# A separate ID, so test runs never touch the real app's settings.
id=io.github.mohansha.reminders-backup; [ "$out" != build/testing ] || id=$id.testing
plutil -replace CFBundleIdentifier -string "$id" "$app/Contents/Info.plist"
jobs=() parts=()
for arch in "${archs[@]}"; do
  swiftc "${flags[@]}" -swift-version 5 -parse-as-library -target "$arch-apple-macos14.0" Sources/*.swift -o "$out/RemindersBackup-$arch" &
  jobs+=($!) parts+=("$out/RemindersBackup-$arch")
done
swift icon.swift "$out/AppIcon.iconset" && iconutil -c icns "$out/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
for job in "${jobs[@]}"; do wait "$job"; done
lipo -create "${parts[@]}" -output "$app/Contents/MacOS/RemindersBackup"; rm "${parts[@]}"
# Signed for this Mac only. Sharing the app needs an Apple Developer certificate.
codesign --force --sign - "$app"
echo "Built $app"
if [ "$out" = build/testing ]; then
  # macOS only lets apps it knows about send notifications, and takes a while to notice a new build by itself.
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$app"
fi
if [ "$out" = build/release ]; then
  zip="$out/Reminders-Backup-$(plutil -extract CFBundleShortVersionString raw Info.plist).zip"
  rm -f "$zip"; ditto -c -k --norsrc --keepParent "$app" "$zip"
  ./dmg.sh "$app" "${zip%.zip}.dmg"
  (cd "$out" && shasum -a 256 *.zip *.dmg)
fi
if [ "$install" = yes ]; then
  target="/Applications/Reminders Backup.app"
  if pgrep -qf "$target/Contents/MacOS/"; then echo "Quit Reminders Backup first, then run this again." >&2; exit 1; fi
  rm -rf "$target"; ditto "$app" "$target"
  echo "Installed $target"
fi
