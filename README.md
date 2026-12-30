# Apple Reminders Backup

Back up Apple Reminders to plain JSON, CSV and calendar files, restore them, and keep a monthly copy in a private GitHub repository. Three small scripts for macOS, with no dependencies beyond Apple's command line tools.

- **Full detail:** lists, notes, due dates, repeat schedules, priorities and alerts, including location alerts
- **Safe by default:** export only reads, and restore only adds, after a preview and a typed confirmation
- **Password blanking:** values on lines such as `Password: ...` are replaced with `[REDACTED]`

> [!WARNING]
> Your backups are personal. Keep them in a **private** repository. Don't fork this one for that: a fork of a public repository is public too.

## Get started

You need macOS 14 or later and Apple's command line tools (`xcode-select --install`).

1. Create an **empty private** repository on GitHub, without a README.
2. Copy this project into it:

   ```bash
   git clone https://github.com/MohanSha/apple-reminders-backup-tool.git my-reminders
   cd my-reminders
   git remote set-url origin git@github.com:YOU/YOUR-PRIVATE-REPO.git
   git push -u origin main
   ```

3. Make your first backup:

   ```bash
   scripts/monthly-backup.sh
   ```

macOS asks for access to Reminders the first time. If you missed it, turn it on in System Settings > Privacy & Security > Reminders for the app you ran the script from.

Don't need GitHub? Run only the export below. It works from any folder.

## Export

```bash
swift scripts/export-reminders.swift
```

This writes open reminders to `backups/<date>/` and never overwrites an existing backup.

| Option | What it does |
|---|---|
| `--include-completed` | Also exports completed reminders |
| `--full` | Keeps passwords. Writes to `full-backups/`, which git ignores. |
| `--out path/to/folder` | Writes somewhere else |

| File | Use |
|---|---|
| `reminders-backup.json` | The most complete copy, used for restoring |
| `reminders-backup.csv` | One row per reminder, for Excel or Numbers |
| `calendar-files/*.ics` | One file per list, for other task apps. No location alerts. |

Password blanking only catches labelled values, so avoid keeping passwords in Reminders.

## Restore

Preview first. This changes nothing:

```bash
swift scripts/restore-reminders.swift
```

Then restore. You have to type `RESTORE` to confirm:

```bash
swift scripts/restore-reminders.swift --apply
```

| Option | What it does |
|---|---|
| `--list "Name"` | Only this list. Repeat it for more lists. |
| `--open-only` | Skips completed reminders |
| `--suffix " (Restored)"` | Restores into separate new lists |
| `--file path/to/reminders-backup.json` | Uses a specific backup instead of the newest |

Existing reminders are never edited or deleted, and ones already there are skipped. Try one list with `--suffix` before relying on a full restore.

To see how a restore looks without a backup of your own, preview the sample:

```bash
swift scripts/restore-reminders.swift --file examples/sample-backup.json
```

## Monthly backup

`scripts/monthly-backup.sh` exports, checks the result, replaces the old backup and pushes. It stops and keeps the old backup if:

- the GitHub repository is public
- the files are incomplete, or the restore preview finds problems
- there are over 20% fewer open reminders than last time (use `--force` if that is expected)

Older backups stay in the git history.

Run it with any scheduler that has access to Reminders and to the project folder. It has been tested as a scheduled task in the Claude desktop app. With `cron` or `launchd`, macOS may block access to Reminders, and that setup is untested.

## Limits

Apple doesn't give other apps access to everything. These are **not** backed up: subtask links (subtasks come through as ordinary reminders), list groups, sections, tags, flags, images and probably links added in the URL field.

After a restore, created and modified dates and internal IDs are new, and completed reminders lose their repeat rule so they don't start repeating again.

A real restore has been tested with a repeating, timed reminder with notes, priority and an alert. Completed, all-day and location-alert reminders have only been tested in preview.

## Contributing

Bug reports and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md), and [AGENTS.md](AGENTS.md) for the data format and known pitfalls.

## License

[MIT](LICENSE). Not affiliated with Apple.
