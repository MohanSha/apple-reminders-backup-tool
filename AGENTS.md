# Guide for coding agents

Two standalone Swift scripts using EventKit, and a shell script that runs them monthly. No package, no dependencies. See `README.md` for usage.

- `scripts/export-reminders.swift`: Reminders to JSON, CSV and .ics. Open reminders only, unless `--include-completed`.
- `scripts/restore-reminders.swift`: JSON to Reminders
- `scripts/monthly-backup.sh`: export, check, replace the old backup, commit and push.
- `backups/<yyyy-mm-dd>/`: only the newest backup, passwords blanked. Older ones are in the git history.
- `full-backups/`: uncensored, ignored by git
- `examples/sample-backup.json`: made-up data for tests

This project holds code only. People copy it into their own private repository, where `backups/` is committed.

## Rules

1. **Reminders on this Mac are someone's real data.** Never run `--apply`, or delete or edit reminders or lists, unless the user asks for it in that request.
2. Never commit `full-backups/`, and never commit `backups/` to the public project. Never make a repository that holds backups public, not even after deleting them, because they stay in its history. Never paste backup contents into issues, logs or other services.
3. Export must stay read-only. Restore must stay add-only, preview by default, with the typed `RESTORE` confirmation.
4. Don't edit committed backups by hand. `monthly-backup.sh` replaces them, and must only remove the old one after the new one passes every check. Never rewrite git history: it holds the older backups.
5. Changes to the JSON must stay readable by the restore script, including for old backups. Add optional keys rather than renaming.

## Checks after a change

```bash
bash -n scripts/monthly-backup.sh
swiftc -typecheck scripts/export-reminders.swift
swiftc -typecheck scripts/restore-reminders.swift
swift scripts/export-reminders.swift --out "$(mktemp -d)"
swift scripts/restore-reminders.swift --file examples/sample-backup.json
swift scripts/restore-reminders.swift --suffix " (Restored)"
```

- The number of reminders must match across JSON, CSV rows and `BEGIN:VTODO` in the .ics files.
- The last command needs a backup in `backups/`. It previews every reminder as new. Both restore commands build each reminder in memory and compare it with the backup, so they must print `Check against backup: OK`.
- Test `monthly-backup.sh` in a clone whose `origin` is a local bare repo, never against GitHub. Cover a normal run, a second run on the same day, an old backup that includes completed reminders, a much larger old backup, a rejected push, and a stray file in `backups/`.
- For a real round trip (only with the user's OK): create a uniquely named list, export with `--out`, delete that list by its ID, restore with `--file` and `--list`, and compare. Export before and after to show the real lists didn't change.

## JSON format

Top level: `exportedAt`, `timeZone`, `redactedValues`, `includesCompleted` (missing in the oldest backups, which include them), `lists[]`.

List: `name`, `id`, `account`, `color` (`#RRGGBB`), `reminders[]`.

Reminder:

| Key | Notes |
|---|---|
| `id`, `externalId`, `title`, `completed`, `priority` | Always present. Priority: 0 none, 1 high, 5 medium, 9 low |
| `due`, `start` | `yyyy-MM-dd` if all-day, else `yyyy-MM-ddTHH:mm:ss` local time |
| `dueAllDay`, `dueTimeZone` | Time zone is missing for floating times |
| `repeatRules[]` | iCalendar RRULE text without the `RRULE:` prefix |
| `alarms[]` | `at`, or `offsetSeconds`, or `location` with `latitude`, `longitude`, `radiusMeters`, `trigger` |
| `notes`, `url`, `location`, `completedOn`, `created`, `modified` | Only when set |

## Things that will trip you up

- **AppleScript/JXA is not a substitute for EventKit here.** It can miss lists (probably those inside groups) and reminders (probably subtasks), and has no repeat rules.
- **Setting `dueDateComponents` also sets `startDateComponents`.** Restore sets or clears the start date after the due date.
- **`firstDayOfTheWeek` (WKST) can't be set** on `EKRecurrenceRule`, so comparisons ignore it. It could matter for rules that repeat every 2 or more weeks.
- **macOS rewrites some rules.** Monthly on the 30th becomes `BYMONTHDAY=28,29,30;BYSETPOS=-1`. Compare with an export, not with what you set.
- **Completing a repeating reminder can create the next one**, so restore drops the rule on completed reminders.
- **IDs change on restore.** Without `--suffix`, restore matches by ID first, then by title, due date, completed state and notes. Because of the second step, blanked notes don't match the originals once IDs differ.
- **Swift's type checker times out** on long array or string expressions. Split them up.
- **Apple's Reminders database** (`~/Library/Group Containers/group.com.apple.reminders`) is blocked by macOS without Full Disk Access. Don't work around that.

## Common problems

| Symptom | Cause |
|---|---|
| `no access` | Permission is given per app (Terminal, iTerm, editor). Allow the one running the script. |
| `Check against backup: N problems` | A field didn't survive conversion. The restore refuses to run. Fix `build()`. |
| `a backup already exists` | Intended. Use `--out`. |
| `FAILED: ... The old backup was kept` | A check in `monthly-backup.sh` stopped it. The message says which. Don't use `--force` without asking the owner. |
| `... is public` | Working as intended. Backups must go to a private repository. |
| `committed on this Mac but not pushed` | Network or GitHub sign-in. Run `git push`. |
| Restore stopped midway | Run it again. It skips what was already added. |

## Ideas

- A script to compare two backups
- Subtasks, tags and links, possibly through Shortcuts, as optional JSON keys
- Encrypting backups, for example with `age`
- A round-trip test for completed, all-day and location-alert reminders
