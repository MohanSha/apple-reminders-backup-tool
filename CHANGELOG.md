# Changelog

## 1.3.1 (2026-12-30)

- New license: free for personal and other noncommercial use (PolyForm Noncommercial 1.0.0). Version 1.3.0 and earlier stay under the MIT license.

## 1.3.0 (2026-12-30)

- Menu bar icon that shows automatic backups are on, with the last and next backup. It changes when a backup is running or has failed. Turn it off in Settings.
- With the icon on, closing the window no longer quits the app

## 1.2.0 (2026-12-30)

- Restore a single reminder from any backup
- Optional notice when a new version is out. The app asks first, and contacts nobody until you say yes.

## 1.1.1 (2026-12-30)

- Choosing a folder that already holds more backups than your limit now raises the limit before the first automatic backup. Before, that backup could in rare cases have deleted down to the old limit.
- Setup skill, so an AI agent can install the app and set it up

## 1.1.0 (2026-12-30)

- Notification when an automatic backup fails, with a switch in Settings
- An unplugged drive is only reported once a backup is due

## 1.0.0 (2026-12-30)

- Download as a disk image: drag the app to Applications
- Mac app with light and dark appearance, backup history, search and restore
- Automatic backups in the app, weekly by default, keeping the newest 10
- Export open reminders to JSON, CSV and .ics, with labelled passwords blanked
- Restore with preview, duplicate detection and typed confirmation
- Local backups to a folder you choose, checked before they are saved, with `--keep` to limit how many stay
