# Apple Reminders Backup

[![Latest release](https://img.shields.io/github/v/release/MohanSha/apple-reminders-backup-tool?label=release)](https://github.com/MohanSha/apple-reminders-backup-tool/releases/latest)
[![Checks](https://github.com/MohanSha/apple-reminders-backup-tool/actions/workflows/checks.yml/badge.svg?branch=main)](https://github.com/MohanSha/apple-reminders-backup-tool/actions/workflows/checks.yml)
![macOS 14 or later](https://img.shields.io/badge/macOS-14%2B-blue)
[![Free for personal use](https://img.shields.io/badge/license-free%20for%20personal%20use-blue)](LICENSE)

Back up Apple Reminders to a folder on your Mac as plain JSON, CSV and calendar files, and restore them. Use the Mac app or the scripts: both make the same backups. [See how it works](https://mohansha.com/apps/reminders-backup).

https://github.com/user-attachments/assets/87b3bad8-9c5c-4360-895f-35163e7af5f4

- **Local only:** backups are saved where you choose, and nothing is ever uploaded
- **Full detail:** lists, notes, due dates, repeat schedules, priorities and alerts, including location alerts
- **Safe by default:** export only reads, and restore only adds, after a preview and your confirmation
- **Password blanking:** values on lines such as `Password: ...` are replaced with `[REDACTED]`

## Why this exists

iCloud keeps your reminders in sync, but syncing isn't a backup. When you delete a reminder, it's [deleted on every device](https://support.apple.com/guide/icloud/create-and-delete-reminders-mmc0cd77d9/icloud) that syncs with iCloud.

Apple recommends keeping an extra copy of what you store in iCloud. For reminders, though, [its instructions](https://support.apple.com/108306) only cover exporting a list on macOS Mojave (2018) or earlier. This project fills that gap.

| | Good for | What it doesn't do |
|---|---|---|
| **Recently Deleted**, in Reminders | Undoing a recent mistake | Keep reminders for [much longer than 30 days](https://support.apple.com/guide/reminders/delete-reminders-remna83c9566/mac), or bring back an edited reminder's old text |
| **Time Machine** | Recovering files or your whole Mac. Keep using it. | Show you individual reminders to choose from |
| **Reminders Backup** | Keeping dated copies you can read, search and restore from | Save everything (see [Limits](#limits)) |

## Install the Mac app

You need macOS 14 or later, on Apple silicon or Intel.

1. Download the `.dmg` file from the [latest release](https://github.com/MohanSha/apple-reminders-backup-tool/releases/latest) and open it.
2. Drag **Reminders Backup** to the Applications folder in the same window.
3. Open it from your Applications folder. macOS says it was "Not Opened", because the app isn't signed with a paid Apple Developer certificate or checked by Apple. Click **Done**.
4. Double-click **Privacy & Security** in the disk image's window, or go to System Settings > Privacy & Security and scroll down. Click **Open Anyway**, then confirm. You only do this once per version.
5. Choose a backup folder and allow access to Reminders.

If you'd rather not allow a downloaded app, [build it yourself](#build-it-yourself).

### Let an AI agent set it up

The repository includes a [setup skill](skills/setup-reminders-backup/SKILL.md) for agents that can run commands on your Mac, such as Claude Code or Codex. Paste this into yours:

```text
Set up Reminders Backup on my Mac. Follow the skill at https://github.com/MohanSha/apple-reminders-backup-tool/tree/main/skills/setup-reminders-backup
```

The agent installs the app, sets your schedule and checks the first backup. You still click **Open Anyway** and allow access to Reminders yourself. The skill tells agents not to read your reminders.

## What the app does

<img src="docs/demo.gif" alt="Demo: backing up with one click, looking through a list in the new backup, then restoring 18 missing reminders" width="820">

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
- Restore the lists you choose, after seeing what would be added, or just one reminder
- Automatic backups: every week, or daily, monthly or a custom interval, even when the app is closed
- A notification if an automatic backup fails
- A menu bar icon that shows backups are on, with the last and next backup
- In Settings: light, dark or system appearance, backup folder, schedule, how many backups to keep, completed reminders and password blanking

The app keeps the newest 10 backups and **permanently deletes** older ones after each new backup. Change the number in Settings.

For automatic backups, the app adds a background item that checks once an hour whether a backup is due. It appears in System Settings > General > Login Items. If a backup can't run, you get a notification, then one a week until it's fixed. The app's main screen says why. Before you delete the app, set **Back up automatically** to **Off** to remove the item.

To update, quit the app and replace it with the new version. If its icon is in the menu bar, quit it from there, because closing the window isn't enough. macOS may ask for Reminders access again.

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

## FAQ

**Why does macOS say the app was "Not Opened"?**
Apple hasn't checked it. That needs a paid Apple Developer membership, which this free project doesn't have. The warning doesn't mean macOS found something harmful. You can read the code and [build the app yourself](#build-it-yourself) instead.

**Does anything leave my Mac?**
The app and scripts don't upload anything. The app can ask GitHub once a day whether a new version is out, but only if you turn that on. It sends nothing about you or your reminders. If you choose a folder that iCloud Drive, Dropbox or a similar service syncs, that service will upload the backups.

**Are backups encrypted?**
No. Anyone who can open the folder can read them, so choose a private folder or an encrypted drive. Values on lines such as `Password: ...` are blanked by default, but other private details aren't.

**Can restoring change or delete my current reminders?**
No. It only adds what's missing, after showing you what that is. You can also restore into separate lists.

**What isn't backed up?**
Tags, flags, sections, images, list groups and subtask links, because Apple doesn't give other apps access to them. See [Limits](#limits).

**Will automatic backups run if the app is closed or my Mac is asleep?**
The app can be closed. If your Mac is asleep or off, the backup runs after it's next awake and you're signed in.

**Can I read my backups without this app?**
Yes. They're ordinary JSON, CSV and calendar files. You can open the CSV in Numbers or Excel.

**Does it work on iPhone or iPad?**
No, it runs only on a Mac. It backs up every list that shows in Reminders on that Mac, including lists synced from your iPhone.

## Roadmap

These are plans, not promises, and there are no dates. Comment on an issue if you'd like to help or if something matters to you.

**Next: easier to trust**
- [ ] [Test the app on an Intel Mac](https://github.com/MohanSha/apple-reminders-backup-tool/issues/1)
- [ ] [Run the schedule tests on every change](https://github.com/MohanSha/apple-reminders-backup-tool/issues/2)
- [ ] [Build releases on GitHub, so downloads can be verified](https://github.com/MohanSha/apple-reminders-backup-tool/issues/5)

**Later: nicer to use**
- [x] [An optional menu bar icon](https://github.com/MohanSha/apple-reminders-backup-tool/issues/4)
- [ ] [Translations](https://github.com/MohanSha/apple-reminders-backup-tool/issues/3)

**If enough people use it**
- [ ] Apple signing and notarization, so macOS opens the app without the **Open Anyway** step
- [ ] Installing with Homebrew

**Not planned:** uploading backups. They stay in the folder you choose.

## Contributing

Ask questions and share ideas in [Discussions](https://github.com/MohanSha/apple-reminders-backup-tool/discussions). Bug reports and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md), and [AGENTS.md](AGENTS.md) for the data format and known pitfalls.

## License

Free for personal and other noncommercial use, under the [PolyForm Noncommercial License 1.0.0](LICENSE). You can use, change and share it, but you can't sell it or use it commercially. To ask about commercial use, start a [discussion](https://github.com/MohanSha/apple-reminders-backup-tool/discussions).

Version 1.3.0 and earlier were released under the [MIT license](https://github.com/MohanSha/apple-reminders-backup-tool/blob/v1.3.0/LICENSE), which still applies to them.

Not affiliated with Apple.
