#!/bin/bash
# Backs up Apple Reminders to a folder on this Mac. Nothing is uploaded.
#
#   scripts/backup.sh /path/to/folder [options]
#
# Each run adds a dated folder, such as /path/to/folder/2026-01-31, after checking it.
#
#   --keep N               Keep only the newest N backups and permanently delete older ones.
#                          Without this, every backup is kept.
#   --include-completed    Also back up completed reminders
#   --full                 Keep passwords instead of blanking them
#   --force                Accept a backup much smaller than the last one
set -euo pipefail
usage() { sed -n '2,13s/^# \{0,1\}//p' "$0"; }
fail() { echo "FAILED: $*" >&2; echo "Earlier backups were not changed." >&2; exit 1; }

dest="" keep="" force=no; opts=()
while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --keep) keep=${2:-}; [[ "$keep" =~ ^[1-9][0-9]*$ ]] || fail "--keep needs a number, 1 or more"; shift ;;
    --include-completed|--full) opts+=("$1") ;;
    --force) force=yes ;;
    -*) fail "unknown option $1" ;;
    *) [ -z "$dest" ] || fail "give only one folder. Put quotes around a path with spaces."; dest=$1 ;;
  esac
  shift
done
[ -n "$dest" ] || { usage >&2; exit 2; }

# Only the last folder is created, so a typo or an unplugged drive doesn't go unnoticed.
[ -d "$dest" ] || mkdir "$dest" 2>/dev/null || fail "cannot create $dest. Check that the folder above it exists."
dest=$(cd "$dest" && pwd)
scripts=$(cd "$(dirname "$0")" && pwd)

pattern='^[0-9]{4}-[0-9]{2}-[0-9]{2}(-[0-9]{6})?$'
backups() { # Oldest first
  local d
  for d in "$dest"/*/; do
    d=$(basename "$d")
    if [[ "$d" =~ $pattern ]] && [ -f "$dest/$d/reminders-backup.json" ]; then echo "$d"; fi
  done | sort
}
count() { /usr/bin/python3 -I - "$1" <<'PY'
import csv, glob, json, sys
d = sys.argv[1]
r = [x for l in json.load(open(d + "/reminders-backup.json"))["lists"] for x in l["reminders"]]
n = len(r)
c = len(list(csv.DictReader(open(d + "/reminders-backup.csv", encoding="utf-8-sig", newline=""))))
i = sum(open(f, encoding="utf-8", newline="").read().count("BEGIN:VTODO") for f in glob.glob(glob.escape(d) + "/calendar-files/*.ics"))
if not n == c == i: sys.exit(f"file counts differ: json {n}, csv {c}, ics {i}")
# Only open ones are counted, so backups with and without completed ones compare fairly.
print(sum(not x["completed"] for x in r))
PY
}

name=$(date +%F)
[ ! -e "$dest/$name" ] || name=$(date +%F-%H%M%S)
# Built next to the final place, so it only appears under its real name when it is complete.
tmp=$(mktemp -d "$dest/.partial-XXXXXX") || fail "cannot write to $dest"
trap 'rm -rf "$tmp"' EXIT
new="$tmp/$name"
swift "$scripts/export-reminders.swift" --out "$new" ${opts[@]+"${opts[@]}"} || fail "export did not finish"
total=$(count "$new") || fail "the new backup is incomplete"
[ "$total" -gt 0 ] || fail "the new backup has no open reminders"

# Guards against iCloud being signed out or still syncing.
last=$(backups | tail -1)
if [ -n "$last" ] && [ "$force" = no ]; then
  before=$(count "$dest/$last") || fail "cannot read the last backup, $last"
  [ $((total * 100)) -ge $((before * 80)) ] || fail "only $total open reminders, last time $before. Check Reminders, then use --force if this is right."
fi
preview=$(swift "$scripts/restore-reminders.swift" --from "$new" --suffix " (Check)") || fail "restore preview did not run"
grep -q "Check against backup: OK" <<<"$preview" || fail "the restore preview found problems"

mv "$new" "$dest/$name" || fail "could not save the backup to $dest"
echo "OK: $total open reminders backed up to $dest/$name"

if [ -n "$keep" ]; then
  extra=$(( $(backups | wc -l) - keep ))
  if [ "$extra" -gt 0 ]; then
    backups | head -n "$extra" | while read -r d; do
      # Deletes only the files this tool makes. A folder holding anything else stays.
      rm -f "$dest/$d"/reminders-backup.{json,csv} "$dest/$d"/calendar-files/*.ics "$dest/$d/.DS_Store" "$dest/$d/calendar-files/.DS_Store"
      rmdir "$dest/$d/calendar-files" 2>/dev/null || true
      if rmdir "$dest/$d" 2>/dev/null; then echo "Deleted old backup $d"; else echo "Deleted old backup $d, but kept its folder because it holds other files"; fi
    done
  fi
fi
