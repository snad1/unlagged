# Unlagged

**See what's filling and slowing your Mac, then clear it safely.**

Unlagged is a free, open source Mac app. Files it clears go to the Trash first, so you can change your mind. It has no ads, accounts or tracking.

![Build](https://github.com/snad1/unlagged/actions/workflows/ci.yml/badge.svg)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](LICENSE)

> **Early days.** Unlagged runs on macOS 13 and later. Windows, Linux, Android and iOS are on the [roadmap](ROADMAP.md), not ready yet.

## What it does

| Area | Tools |
|---|---|
| **Clean** | App caches, logs, old downloads, email by sender, build folders, leftovers from removed apps |
| **Files** | Space map, large files, duplicates, similar photos, cloud files |
| **Apps** | Uninstaller, update checker, browser tabs, background items |
| **Protect** | Safety check, privacy traces, saved Wi-Fi networks, app permissions |
| **System** | Live monitor, maintenance, menu bar helper, pop-ups for frozen apps and low memory |

## Install

There's no signed download yet, so build it yourself. It takes one command and needs Xcode or its command-line tools (`xcode-select --install`).

```
git clone https://github.com/snad1/unlagged.git
cd unlagged
bash install.sh
```

Look for the wave icon in your menu bar.

## Command line

`swift build` also builds `unlagged-cli`, a read-only command-line tool that runs the same scans as the app, using UnlaggedCore. Every scan takes `--json` so scripts and other tools can read the results.

```
swift build -c release --product unlagged-cli
.build/release/unlagged-cli clutter --json
.build/release/unlagged-cli large --min 100000000 --json
.build/release/unlagged-cli duplicates --folder ~/Pictures --json
.build/release/unlagged-cli --help
```

Without `--json` the results print as plain text. The tool never moves or removes files. Run `unlagged-cli --help` for the list of scans and options.

`virus` exits 0 when ClamAV finds nothing, 1 when it flags files, and 2 when the scan doesn't finish, so scripts can tell the cases apart.

## How it protects your files

- Files move to the Trash. These actions are permanent, and Unlagged warns you first: deleting simulators, trimming Time Machine snapshots, forgetting Wi-Fi networks, and emptying the Trash.
- Every path is checked again just before it moves, in [`SafetyGuard.swift`](Sources/UnlaggedCore/SafetyGuard.swift).
- Anything risky or slow to rebuild starts unticked.
- Apple's own apps, photo libraries and folders committed to git are left alone.

Unlagged is **not an antivirus**. Its safety check points out things worth a look.

## Privacy

Unlagged collects nothing. It goes online only when you ask it to:

- **Check for updates** contacts the App Store and the update address of each app.
- **Test internet speed** uses the test built into macOS, which contacts Apple.
- **Unsubscribe** opens the sender's own page or a new email. You see the address first.

Email, browser tabs and file names are read on your Mac and never sent anywhere.

## Permissions

macOS asks before Unlagged can use each of these. Everything else works without them.

| Permission | Needed for |
|---|---|
| Full Disk Access | App permissions, Safari data, recent items, device backups, Mail's index |
| Automation | Email, browser tabs, emptying the Trash |
| Accessibility | Pop-ups when an app freezes |
| Notifications | Reminders and alerts |

## Join in

Ideas, bug reports and pull requests are welcome. Start with [CONTRIBUTING.md](CONTRIBUTING.md), pick something from the [roadmap](ROADMAP.md), or look for issues marked **good first issue**.

Found a security problem? Please follow [SECURITY.md](SECURITY.md) instead of opening an issue.

## Licence

Copyright © 2026 [snad1](https://github.com/snad1). Released under the [GNU General Public License, version 3](LICENSE). You can use, study, change and share it. If you share a changed version, share its source under the same licence.

See [CREDITS.md](CREDITS.md) for the software Unlagged is built with.
