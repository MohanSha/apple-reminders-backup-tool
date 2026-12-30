#!/bin/bash
# Puts the app in a disk image with a background that shows where to drag it.
#   app/dmg.sh "path/to/Reminders Backup.app" out.dmg
# Finder arranges the window, so this needs a signed-in Mac. macOS may ask to let your terminal control Finder.
set -euo pipefail
app=$(cd "$1" && pwd); out=$(cd "$(dirname "$2")" && pwd)/$(basename "$2")
here=$(cd "$(dirname "$0")" && pwd)
name="Reminders Backup"; volume="/Volumes/$name"
[ ! -e "$volume" ] || { echo "Eject \"$name\" in Finder first, then run this again." >&2; exit 1; }
work=$(mktemp -d)
cleanup() { [ ! -d "$volume/.background" ] || hdiutil detach "$volume" -quiet -force || true; rm -rf "${work:?}"; }
trap cleanup EXIT

mkdir -p "$work/image/.background"
ditto "$app" "$work/image/$name.app"
ln -s /Applications "$work/image/Applications"
swift "$here/dmg-background.swift" "$work"
# One file with both sizes, so it's sharp on every display.
tiffutil -cathidpicheck "$work/background.png" "$work/background@2x.png" -out "$work/image/.background/background.tiff" 2>/dev/null

hdiutil create -quiet -volname "$name" -srcfolder "$work/image" -fs HFS+ -format UDRW -size 40m "$work/edit.dmg"
hdiutil attach "$work/edit.dmg" -quiet -noautoopen -mountpoint "$volume"
# Icon positions match the drawing in dmg-background.swift. The window is 28 points taller for its title bar.
osascript >/dev/null <<A
with timeout of 60 seconds
tell application "Finder"
  tell disk "$name"
    open
    set w to container window
    set current view of w to icon view
    set toolbar visible of w to false
    set statusbar visible of w to false
    set pathbar visible of w to false
    set bounds of w to {300, 200, 980, 668}
    set o to icon view options of w
    set arrangement of o to not arranged
    set icon size of o to 120
    set text size of o to 13
    set background picture of o to file ".background:background.tiff"
    set extension hidden of item "$name.app" to true
    set position of item "$name.app" to {170, 225}
    set position of item "Applications" to {510, 225}
    update without registering applications
    delay 1
    close
    open
    delay 1
    close
  end tell
end tell
end timeout
A
for _ in $(seq 20); do [ -s "$volume/.DS_Store" ] && break; sleep 0.5; done
[ -s "$volume/.DS_Store" ] || { echo "Finder didn't save the window's layout." >&2; exit 1; }
# Shows the app's icon for the disk. Added last, because hdiutil and Finder drop it if it's there earlier.
cp "$app/Contents/Resources/AppIcon.icns" "$volume/.VolumeIcon.icns"
SetFile -a C "$volume"
rm -rf "$volume/.fseventsd" "$volume/.Trashes"
sync
for _ in 1 2 3 4 5; do hdiutil detach "$volume" -quiet && break; sleep 1; done
rm -f "$out"
hdiutil convert "$work/edit.dmg" -quiet -format UDZO -imagekey zlib-level=9 -o "$out"
hdiutil verify "$out" -quiet
echo "Built $out"
