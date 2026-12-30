# Guide for coding agents

Two standalone Swift scripts using EventKit, and a shell script that ties them together. No package, no dependencies. See `README.md` for usage.

- `scripts/export-reminders.swift`: Reminders to JSON, CSV and .ics. Open reminders only, unless `--include-completed`.
- `scripts/restore-reminders.swift`: JSON to Reminders
- `scripts/backup.sh`: export to a folder the user names, check it, then optionally delete older backups
- `app/`: the SwiftUI Mac app. `Engine.swift` is the only file that touches Reminders, and `Files.swift` the only one that writes backups. `build.sh` builds it without Xcode.
- `skills/setup-reminders-backup/`: the skill agents follow to install and set up the app. `.claude/skills/` links to it. Update it when the install steps, settings or status messages change. To test `status.sh` on the test build, set `REMINDERS_BACKUP_ID` and `REMINDERS_BACKUP_APP`.
- `site/`: the landing page, a Cloudflare Worker shown at https://mohansha.com/apps/reminders-backup. The mohansha-website project fetches it from this Worker and rewrites its workers.dev links, so keep those in the HTML. `site/src/worker.js` redirects visitors of the old workers.dev address there. A new page also needs adding to `runWorkerFirst` in `cloudflare.config.ts`. Run `npm install`, then `npm run dev` there. A push to `main` that changes `site/` goes live by itself in about a minute: Cloudflare builds it with root directory `site` and deploy command `npx cf deploy` (dashboard > `reminders-backup` > Settings > Builds). Don't also deploy by hand. After a release, change `VERSION` in `site/src/main.js` and push, but only once the release is public, or the download button points to nothing. Only describe features that are in the released version. The sitemap and structured data are made from the page at build time. `site/recover-deleted-reminders.html` is the recovery guide. Check its steps against the Apple pages it links to, then change its date. `site/public/llms.txt` is written by hand, so update it when features, limits or defaults change. The headline is also in the social preview (`DemoMedia.swift`); copy a new `docs/social-preview.png` to `site/public/img/og.png` and raise the `?v=` number in `index.html`, or sites keep showing the old picture.
- `examples/sample-backup.json`: made-up data for tests

This project holds code only. Backups are saved outside it.

## Rules

1. **Reminders on this Mac are someone's real data.** Never run `--apply`, or delete or edit reminders or lists, unless the user asks for it in that request.
2. Backups stay local. Don't add uploading, syncing or Git steps to the scripts. Never commit a backup, or paste its contents into issues, logs or other services.
3. Export must stay read-only. Restore must stay add-only, preview by default, with the typed `RESTORE` confirmation.
4. Deleting old backups is permanent. Do it only with `--keep` (or the app's **Backups to keep**, 10 by default), only after the new backup passed every check, and only for files this tool makes.
5. Changes to the JSON must stay readable by the restore script, including for old backups. Add optional keys rather than renaming.

## Checks after a change

```bash
bash -n scripts/backup.sh
swiftc -typecheck scripts/export-reminders.swift
swiftc -typecheck scripts/restore-reminders.swift
swift scripts/restore-reminders.swift --file examples/sample-backup.json
T=$(mktemp -d) && scripts/backup.sh "$T" && swift scripts/restore-reminders.swift --from "$T" --suffix " (Restored)"
```

- The number of reminders must match across JSON, CSV rows and `BEGIN:VTODO` in the .ics files.
- Both restore commands build each reminder in memory and compare it with the backup, so they must print `Check against backup: OK`.
- Also test `backup.sh` with: a path with spaces, a relative path, a missing parent folder, two runs on one day, `--keep`, a much larger last backup, and extra files in an old backup.
- For a real round trip (only with the user's OK): create a uniquely named list, export with `--out`, delete that list by its ID, restore with `--file` and `--list`, and compare. Export before and after to show the real lists didn't change.

### The app

The app and the scripts have separate code for the same format, so change both together.

```bash
app/build.sh --testing
X="app/build/testing/Reminders Backup.app/Contents/MacOS/RemindersBackup"
"$X" --engine-test "$(mktemp -d)"                     # Two real backups, a prune and restore previews
"$X" --demo overview dark shot.png                    # Made-up data. Also: backup, restore, welcome, settings; light
```

- `--schedule-test` checks when backups are due. `--scheduled` is what macOS runs every hour: it backs up if one is due, then quits.
- `--folder-test <folder>` chooses a folder as the app would, and prints the backup limit before and after. Use a folder of made-up backups.
- `Updates.swift` makes the app's only network request. Keep it off until the user turns it on, and never send anything about them. To test it, start a local server and set `UPDATE_URL`.
- `MenuBar.swift` has the menu bar icon. While it shows, closing the window leaves the app running without a Dock icon (`AppModel.staysRunning`). A second LaunchAgent opens it at login with `--menu-bar` and no window. Only its file is written, because loading it at once would open a second copy.
- `--tray-test <empty folder> --agent-test` closes the window, backs up and switches the icon off and on. Add `--open-menu` to `--menu-bar` to open the menu for a picture.
- `--alerts` lists the test app's notifications. They are quiet and don't ask for permission. To cause one, set the test app's `folder` to a missing path and `lastBackup` to over a week ago with `defaults write`, then run `--scheduled`.
- The hourly check quits as soon as it's done, so wait for anything macOS does in the background, such as removing a notification.
- `--agent-test <empty folder>` turns the background item on and off. The test app has no Reminders permission of its own there, so "doesn't have access" is the expected report.
- The background item is a plain LaunchAgent. Don't move it to `SMAppService.agent`: without an Apple certificate, macOS stops starting it after every rebuild.
- `--restore-test <empty folder> <picture>` does a real restore with a temporary list, then deletes that list. It changes Reminders, so ask the user first. The folder holds a full backup of real data, so delete it afterwards.
- Compare the `--engine-test` backup with `export-reminders.swift --include-completed`. Lists and reminders must be identical.
- Check every screen in light and dark. Use system colors and text styles. List colors are the only custom ones.
- `--live <folder> <picture>` runs a real backup through the interface. Its picture shows real data, so never commit it.
- `--media <folder>` makes every picture in `docs/`, including `demo.gif` and `social-preview.png`, from made-up data. Don't use other apps while it runs (about 30 seconds). Rename `sheet-*.png` to `restore-*.png`. The social preview is uploaded by hand in the repository's settings.
- The license is PolyForm Noncommercial from version 1.3.1, so don't call the project open source or MIT.
- To release: set the version in `app/Info.plist` and `CHANGELOG.md`, run `app/build.sh --release`, then attach the `.dmg` and `.zip` to a GitHub release tagged `v<version>`. It isn't notarized, so keep the **Open Anyway** steps in the README and release notes.
- `app/dmg.sh` makes the disk image, and `app/dmg-background.swift` draws its background. The icon positions are in both, so change them together. Finder draws the names in black, also in dark mode, so keep light or mid tones behind them. Its shortcut opens the settings page with **Open Anyway**.
- Target macOS 14. Don't use newer APIs without an availability check.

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
| `FAILED: ... Earlier backups were not changed` | A check in `backup.sh` stopped it. The message says which. Don't use `--force` without asking the owner. |
| Restore stopped midway | Run it again. It skips what was already added. |

## Ideas

- A script to compare two backups
- Subtasks, tags and links, possibly through Shortcuts, as optional JSON keys
- Encrypting backups, for example with `age`
- A round-trip test for completed, all-day and location-alert reminders
