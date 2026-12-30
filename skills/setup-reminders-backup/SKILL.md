---
name: setup-reminders-backup
description: Install, set up, update, check or remove Reminders Backup, a Mac app that keeps dated copies of Apple Reminders in a local folder. Use when someone wants to back up Apple Reminders on a Mac, install this project, change its schedule or backup folder, or find out why its automatic backups aren't running.
---

# Set up Reminders Backup

Help the user install the app, choose a folder and schedule, and confirm that a backup exists. It needs a Mac with macOS 14 or later.

## Rules

- **The user does the security steps.** Never click **Open Anyway** or **Allow** for them, remove the quarantine flag, turn off Gatekeeper or change privacy settings. Say what to click, then wait.
- **Backups are private.** Don't open, print or upload their contents. `scripts/status.sh` reports only dates and counts.
- **Setup never restores.** Restoring adds reminders to the user's account, so do it only when they ask for it.
- Ask before you replace an installed app, change a setting or delete anything.

## 1. Check first

```bash
bash scripts/status.sh
```

The path is relative to this skill's folder. If you're reading this on the web, clone the repository first (see **Build**) and run it from `skills/setup-reminders-backup`. It changes nothing. Use the result to skip steps that are already done:

| Result | Go to |
|---|---|
| `app: not installed` | Step 2 |
| `background check: left over...` | The app was deleted while automatic backups were on. Ask whether they want it back. If so, step 2, which also fixes this. If not, see **Remove it**. |
| `app` older than `latest` | Step 3, to update. Ask first. |
| `folder: not chosen` | Step 2 |
| `last backup` shown, `background check: on`, no `problem` | Finished. Tell the user what it shows. |

## 2. Settings, if they want something different

By default the app backs up open reminders every week, keeps the newest 10 backups and blanks labelled passwords. If that suits the user, skip this step.

Do this **before** they choose a folder. The first backup starts as soon as they do, and it deletes backups beyond the limit. It works even before the app is installed. If the app is open, ask the user to quit it first, or it may overwrite the change.

Run only the lines for what the user asked for:

| Setting | Command, after `defaults write io.github.mohansha.reminders-backup` |
|---|---|
| Schedule | `frequency daily` (or `weekly`, `monthly`, `off`) |
| Every 3 days | `frequency custom`, then `customCount -int 3`, then `customUnit days` (or `weeks`, `months`) |
| Backups to keep | `keep -int 20` |
| Include completed reminders | `includeCompleted -bool true` |
| Hide the menu bar icon (version 1.3.0 or later) | `showInMenuBar -bool false` |
| Keep passwords readable | `blankPasswords -bool false` |

Two of these can cost the user something, so make sure they know. If they asked for it themselves, that counts as a yes.

- `keep`: after each backup, older ones beyond this number are **permanently deleted**. If their folder may already hold more backups than this, ask before you lower it.
- `blankPasswords`: passwords written in reminders are then saved as plain text.

They can also change all of this later in **Reminders Backup > Settings**.

## 3. Install

Ask which way they'd like:

- **Download the app** (easier). Apple hasn't checked it, so macOS blocks it until the user allows it. Tell them this before they choose.
- **Build it from the source** (no warning). It needs Apple's command line tools. Check with `xcode-select -p`.

### Download

1. If they're updating, ask them to quit Reminders Backup. If its icon is in the menu bar, they quit it from there. Closing the window isn't enough.
2. Open the download in the user's browser. Don't use `curl` for it: files from `curl` skip macOS's own check of downloaded apps, and that decision belongs to the user.

   ```bash
   api=https://api.github.com/repos/MohanSha/apple-reminders-backup-tool/releases/latest
   open "$(curl -s "$api" | grep -o 'https://[^"]*\.dmg' | head -1)"
   ```

3. Wait until the user says the download has finished. Then compare its checksum with the one for the `.dmg`. Stop if they differ.

   ```bash
   api=https://api.github.com/repos/MohanSha/apple-reminders-backup-tool/releases/latest
   curl -s "$api" | grep -oE '"(name|digest)": *"[^"]*"'
   shasum -a 256 ~/Downloads/"$(curl -s "$api" | grep -o 'Reminders-Backup-[^"/]*\.dmg' | head -1)"
   ```

4. Open the disk image with `open`, then give the user these steps, which are also in its window:
   1. Drag **Reminders Backup** to **Applications**. Choose **Replace** when updating.
   2. Open it from Applications. When macOS says "Not Opened", click **Done**.
   3. Double-click **Privacy & Security** in the disk image's window, click **Open Anyway**, then confirm.

### Build

```bash
git clone https://github.com/MohanSha/apple-reminders-backup-tool.git
cd apple-reminders-backup-tool
app/build.sh --install
open "/Applications/Reminders Backup.app"
```

Skip the clone if you're already in the repository. `--install` replaces an installed copy, and stops if the app is open.

## 4. Choose a folder and allow access

The user does this in the app's window:

1. Click **Choose…** and pick a backup folder.
2. Click **Allow…** and approve access to Reminders.
3. Allow notifications if asked (version 1.1.0 or later).

Before they pick a folder, tell them:

- Backups aren't encrypted, so it should be a folder only they can open.
- A folder synced by iCloud Drive, Dropbox or similar gets uploaded by that service.

The first backup starts by itself. Let the user choose the folder in the app instead of setting it for them, because that is also how macOS gives the app access to it.

## 5. Confirm it works

Run `scripts/status.sh` again. Setup is finished when it shows a recent `last backup`, `background check: on` and no `problem`. Tell the user when the last backup ran, how many reminders it has, where it is and how often it runs.

## If something is wrong

| Status shows | What to do |
|---|---|
| `problem: ... access to Reminders` | The user turns it on in System Settings > Privacy & Security > Reminders. Updating the app can turn it off. |
| `problem: ... folder can't be found` | Connect the drive, or choose another folder in the app. |
| `problem: Only N open reminders...` | Reminders may still be syncing. Wait, then the user clicks **Back Up Now** and checks the number. |
| `background check: off` | Open the app once. If it stays off, check System Settings > General > Login Items. |
| `background check: left over...` | The app was deleted while automatic backups were on. Install it again, or remove the leftover (see **Remove it**). |
| `background check: failing` | The app was moved or replaced. Open it once from Applications. |

If none of these helps, suggest [Discussions](https://github.com/MohanSha/apple-reminders-backup-tool/discussions). Remind them not to post real reminders.

## Remove it

1. In Settings, the user sets **Back up automatically** to **Off**. This removes the background check, and the menu bar icon at login.
2. They quit the app and move it from Applications to the Trash.

If the app was deleted before step 1, remove the leftover background check. Ask first:

```bash
launchctl bootout "gui/$(id -u)/io.github.mohansha.reminders-backup.agent"
rm -f ~/Library/LaunchAgents/io.github.mohansha.reminders-backup.agent.plist
rm -f ~/Library/LaunchAgents/io.github.mohansha.reminders-backup.menubar.plist
```

Keep the backup folder unless the user asks you to delete it. It may be the only copy of deleted reminders.
