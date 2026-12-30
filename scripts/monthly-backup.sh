#!/bin/bash
# Makes a new backup of all open reminders, checks it, replaces the old one in backups/, and pushes to GitHub.
#
#   scripts/monthly-backup.sh           Normal run
#   scripts/monthly-backup.sh --force   Also accept a backup much smaller than the last one
#
# The old backup is removed only after the new one passes every check.
# Older versions stay available in the git history.
set -euo pipefail
cd "$(dirname "$0")/.."
force=no; [ "${1:-}" = "--force" ] && force=yes
fail() { echo "FAILED: $*" >&2; echo "The old backup was kept." >&2; exit 1; }

[ "$(git branch --show-current)" = main ] || fail "not on the main branch"
[ -z "$(git status --porcelain -- backups)" ] || fail "backups/ has uncommitted changes"
git diff --cached --quiet || fail "there are staged changes"
# Backups are personal, so never push them to a repository that anyone can open.
url=$(git remote get-url origin) || fail "there is no origin remote"
url=${url%/}
if [[ "$url" =~ github\.com[:/]+([^/]+/[^/]+)$ ]]; then
  slug=${BASH_REMATCH[1]%.git}
  status=$(curl -s -o /dev/null -m 30 -w '%{http_code}' "https://github.com/$slug" || true)
  [ "$status" != 200 ] || fail "$slug is public. Make it private first."
  [ "$status" = 404 ] || fail "could not confirm that $slug is private (HTTP $status)"
fi

git pull -q --ff-only || fail "could not get the latest version from GitHub"

today=$(date +%F)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
new="$tmp/$today"
swift scripts/export-reminders.swift --out "$new" || fail "export did not finish"

count() { /usr/bin/python3 -I - "$1" <<'PY'
import csv, glob, json, sys
d = sys.argv[1]
r = [x for l in json.load(open(d + "/reminders-backup.json"))["lists"] for x in l["reminders"]]
n = len(r)
c = len(list(csv.DictReader(open(d + "/reminders-backup.csv", encoding="utf-8-sig", newline=""))))
i = sum(open(f, encoding="utf-8", newline="").read().count("BEGIN:VTODO") for f in glob.glob(glob.escape(d) + "/calendar-files/*.ics"))
if not n == c == i: sys.exit(f"file counts differ: json {n}, csv {c}, ics {i}")
# Only open ones are counted, so older backups that include completed ones compare fairly.
print(sum(not x["completed"] for x in r))
PY
}
total=$(count "$new") || fail "the new backup is incomplete"
[ "$total" -gt 0 ] || fail "the new backup is empty"

# Guards against iCloud being signed out or still syncing.
old=$(ls backups 2>/dev/null | grep -E '^[0-9]{4}-[0-9]{2}-[0-9]{2}' | sort | tail -1 || true)
if [ -n "$old" ] && [ "$force" = no ]; then
  before=$(count "backups/$old") || fail "cannot read the old backup"
  [ $((total * 100)) -ge $((before * 80)) ] || fail "only $total open reminders, last time $before. Check Reminders, then use --force if this is right."
fi

preview=$(swift scripts/restore-reminders.swift --file "$new/reminders-backup.json" --suffix " (Check)") || fail "restore preview did not run"
grep -q "Check against backup: OK" <<<"$preview" || fail "the restore preview found problems"

find backups -name .DS_Store -delete 2>/dev/null || true
[ -z "$(git ls-files --others -- backups)" ] || fail "backups/ holds files that git doesn't know about"

# Only dated folders tracked by git are removed, so all of them can be recovered.
git ls-files -z backups | tr '\0' '\n' | cut -d/ -f2 | { grep -E '^[0-9]{4}-[0-9]{2}-[0-9]{2}' || true; } | sort -u | while read -r d; do
  git rm -rq -- "backups/$d"
done
mkdir -p backups
mv "$new" "backups/$today"
git add -- "backups/$today"
git commit -q -m "Reminders backup $today ($total open reminders)"
git push -q origin main || { echo "FAILED: backup committed on this Mac but not pushed. Run: git push" >&2; exit 1; }
[ "$(git rev-parse HEAD)" = "$(git ls-remote origin refs/heads/main | cut -f1)" ] || { echo "FAILED: GitHub does not have the new backup" >&2; exit 1; }
echo "OK: $total open reminders backed up to backups/$today and pushed. Replaced: ${old:-none}"
