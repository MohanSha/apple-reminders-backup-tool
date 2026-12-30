#!/bin/bash
# Shows whether Reminders Backup is installed, set up and working. Changes nothing, and never prints reminders.
set -u
export LC_ALL=en_US.UTF-8
# Both can be set to check a test build.
id=${REMINDERS_BACKUP_ID:-io.github.mohansha.reminders-backup}
app=${REMINDERS_BACKUP_APP:-/Applications/Reminders Backup.app}
setting() { defaults read "$id" "$1" 2>/dev/null; }

[ "$(uname)" = Darwin ] || { echo "macOS: no. Reminders Backup only runs on a Mac."; exit 1; }
macos=$(sw_vers -productVersion)
if [ "${macos%%.*}" -ge 14 ]; then echo "macOS: $macos"; else echo "macOS: $macos (needs 14 or later)"; fi

if [ -d "$app" ]; then echo "app: $(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"; else echo "app: not installed"; fi
latest=$(curl -fsS --max-time 10 https://api.github.com/repos/MohanSha/apple-reminders-backup-tool/releases/latest 2>/dev/null |
  sed -nE 's/.*"tag_name": *"v?([^"]+)".*/\1/p' | head -1)
echo "latest: ${latest:-unknown}"

frequency=$(setting frequency || echo weekly)
[ "$frequency" != custom ] || frequency="every $(setting customCount || echo 2) $(setting customUnit || echo weeks)"
echo "schedule: $frequency, keeps $(setting keep || echo 10)"

folder=$(setting folder)
if [ -z "$folder" ]; then
  echo "folder: not chosen"
elif [ ! -d "$folder" ]; then
  echo "folder: $folder (not found)"
else
  echo "folder: $folder"
  newest=$(ls "$folder" 2>/dev/null | grep -E '^[0-9]{4}-[0-9]{2}-[0-9]{2}(-[0-9]{6})?$' | sort | tail -1)
  json="$folder/$newest/reminders-backup.json"
  if [ -n "$newest" ] && [ -f "$json" ]; then
    # Counts only: every reminder has exactly one of these lines.
    echo "last backup: $newest, $(grep -cE '^ *"completed" : false' "$json") open reminders"
  else
    echo "last backup: none"
  fi
fi

job=$(launchctl print "gui/$(id -u)/$id.agent" 2>/dev/null)
if [ -z "$job" ]; then
  echo "background check: off"
elif [ ! -d "$app" ]; then
  echo "background check: left over from a removed app"
elif [ "$(sed -nE 's/^[[:space:]]*last exit code = ([0-9]+).*/\1/p' <<<"$job" | head -1)" = 0 ]; then
  echo "background check: on"
elif grep -q "never exited" <<<"$job"; then
  echo "background check: on, first run not finished"
else
  echo "background check: failing"
fi
problem=$(plutil -extract scheduledProblem raw "$HOME/Library/Preferences/$id.plist" 2>/dev/null) && echo "problem: $problem"
exit 0
