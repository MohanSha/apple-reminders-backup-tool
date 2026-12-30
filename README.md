# Apple Reminders Backup

[![Latest release](https://img.shields.io/github/v/release/MohanSha/apple-reminders-backup-tool?label=release)](https://github.com/MohanSha/apple-reminders-backup-tool/releases/latest)
[![Checks](https://github.com/MohanSha/apple-reminders-backup-tool/actions/workflows/checks.yml/badge.svg?branch=main)](https://github.com/MohanSha/apple-reminders-backup-tool/actions/workflows/checks.yml)
![macOS 14 or later](https://img.shields.io/badge/macOS-14%2B-blue)
[![MIT license](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

Back up Apple Reminders to a folder on your Mac as plain JSON, CSV and calendar files, and restore them. Use the Mac app or the scripts: both make the same backups.

<img src="docs/demo.gif" alt="Demo: backing up with one click, looking through a list in the new backup, then restoring 18 missing reminders" width="820">

- **Local only:** backups are saved where you choose, and nothing is ever uploaded
- **Full detail:** lists, notes, due dates, repeat schedules, priorities and alerts, including location alerts
- **Safe by default:** export only reads, and restore only adds, after a preview and a typed confirmation
- **Password blanking:** values on lines such as `Password: ...` are replaced with `[REDACTED]`

## Install the Mac app

You need macOS 14 or later, on Apple silicon or Intel.

1. Download the `.dmg` file from the [latest release](https://github.com/MohanSha/apple-reminders-backup-tool/releases/latest) and open it.
2. Drag **Reminders Backup** to the Applications folder in the same window.
3. Open it from your Applications folder. macOS says it was "Not Opened", because the app isn't signed with a paid Apple Developer certificate or checked by Apple. Click **Done**.
4. Double-click **Privacy & Security** in the disk image's window, or go to System Settings > Privacy & Security and scroll down. Click **Open Anyway**, then confirm. You only do this once per version.
5. Choose a backup folder and allow access to Reminders.

If you'd rather not allow a downloaded app, [build it yourself](#build-it-yourself).

## What the app does

<table>
  <tr>
    <td width="60%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/restore-dark.png">
        <img src="docs/restore-light.png" alt="The restore window, listing how many reminders would be added to each list">
      </picture>
    </td>
    <td width="40%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/settings-dark.png">
        <img src="docs/settings-light.png" alt="Settings: appearance, backup folder, schedule, number of backups to keep, completed reminders and passwords">
      </picture>
    </td>
  </tr>
  <tr>
    <td>See what would be added before you restore</td>
    <td>Choose the schedule and how many backups to keep</td>
  </tr>
</table>

- Back up with one click, and look through or search earlier backups
- Restore the lists you choose, after seeing what would be added
- Automatic backups: every week, or daily, monthly or a custom interval, even when the app is closed
- In Settings: light, dark or system appearance, backup folder, schedule, how many backups to keep, completed reminders and password blanking

The app keeps the newest 10 backups and **permanently deletes** older ones after each new backup. Change the number in Settings.

For automatic backups, the app adds a background item that checks once an hour whether a backup is due. It appears in System Settings > General > Login Items. If a backup can't run, the app's main screen says why. Before you delete the app, set **Back up automatically** to **Off** to remove the item.

To update, quit the app and replace it with the new version. macOS may ask for Reminders access again.

## Build it yourself

You need Apple's command line tools (`xcode-select --install`), not Xcode. The scripts below need them too.

```bash
git clone https://github.com/MohanSha/apple-reminders-backup-tool.git
cd apple-reminders-backup-tool
app/build.sh --install
```

This builds the app and puts it in your Applications folder.

## Back up with the script

Give the folder where backups should be saved:

```bash
scripts/backup.sh ~/Documents/RemindersBackup
```

macOS asks for access to Reminders the first time. If you missed it, turn it on in System Settings > Privacy & Security > Reminders for the app you ran the script from.

Each run adds a dated folder, such as `2026-01-31`. The backup is checked before it is saved, and earlier backups are never overwritten. If the folder you name doesn't exist, it is created, but the folder above it must exist. Put quotes around a path with spaces, such as `"/Volumes/My Drive/Reminders"`.

| Option | What it does |
|---|---|
| `--keep 12` | Keeps the newest 12 backups and **permanently deletes** older ones. Without this, all are kept. |
| `--include-completed` | Also backs up completed reminders |
| `--full` | Keeps passwords instead of blanking them |
| `--force` | Accepts a backup with over 20% fewer open reminders than the last one, which otherwise stops as a precaution |

### What you get

| File | Use |
|---|---|
| `reminders-backup.json` | The most complete copy, used for restoring |
| `reminders-backup.csv` | One row per reminder, for Excel or Numbers |
| `calendar-files/*.ics` | One file per list, for other task apps. No location alerts. |

### Privacy

Backups are not encrypted, so choose a folder only you can open. If the folder is synced by iCloud Drive, Dropbox or similar, that service will upload the backups. Password blanking only catches labelled values such as `Password: ...`.

### Run it on a schedule

The Mac app has a schedule built in. For the script, use any scheduler that has access to Reminders and to the folder, with the same command. With `cron` or `launchd`, macOS may block access to Reminders, and that setup is untested.

## Restore with the script

Preview first. This changes nothing, and uses the newest backup in the folder:

```bash
swift scripts/restore-reminders.swift --from ~/Documents/RemindersBackup
```

Then restore. You have to type `RESTORE` to confirm:

```bash
swift scripts/restore-reminders.swift --from ~/Documents/RemindersBackup --apply
```

For an older backup, give its dated folder instead.

| Option | What it does |
|---|---|
| `--list "Name"` | Only this list. Repeat it for more lists. |
| `--open-only` | Skips completed reminders |
| `--suffix " (Restored)"` | Restores into separate new lists |
| `--file path/to/reminders-backup.json` | Uses a specific file instead of `--from` |

Existing reminders are never edited or deleted, and ones already there are skipped. Try one list with `--suffix` before relying on a full restore.

To see how a restore looks without a backup of your own, preview the sample:

```bash
swift scripts/restore-reminders.swift --file examples/sample-backup.json
```

## Limits

Apple doesn't give other apps access to everything. These are **not** backed up: subtask links (subtasks come through as ordinary reminders), list groups, sections, tags, flags, images and probably links added in the URL field.

After a restore, created and modified dates and internal IDs are new, and completed reminders lose their repeat rule so they don't start repeating again.

Real restores have been tested with both. The app's test covers repeating, timed, all-day, completed and duplicate reminders, notes, priorities, and timed, dated and location alerts. The script's test covered a repeating, timed reminder with notes, priority and an alert.

## Contributing

Bug reports and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md), and [AGENTS.md](AGENTS.md) for the data format and known pitfalls.

## License

[MIT](LICENSE). Not affiliated with Apple.
