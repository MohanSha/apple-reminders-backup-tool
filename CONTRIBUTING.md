# Contributing

Thanks for helping. For anything larger than a small fix, please open an issue first.

**Never include real reminders** in an issue, pull request, log or screenshot. Use made-up data, as in `examples/sample-backup.json`.

## Before you open a pull request

1. Keep the safety rules in [AGENTS.md](AGENTS.md): export is read-only, and restore is add-only with a preview by default.
2. Run the checks:

   ```bash
   bash -n scripts/backup.sh
   swiftc -typecheck scripts/export-reminders.swift
   swiftc -typecheck scripts/restore-reminders.swift
   app/build.sh
   swift scripts/restore-reminders.swift --file examples/sample-backup.json
   ```

   The last one is a preview and must print `Check against backup: OK`. GitHub can't run it, because it needs access to Reminders.
3. Update the README if the behaviour changes, and add a line to `CHANGELOG.md`.
4. Make sure no backup is part of your change.
