# Roadmap

Where Unlagged is heading. There are no fixed dates, because this is a volunteer project. Order may change with feedback.

Items marked **blocked** need something first, usually a paid Apple Developer account. Look for **good first issue** if you're new.

## 0.14 Public launch

Make it easy to trust, install and contribute to.

- [ ] **Sign and notarize releases** (blocked)<br>Get an Apple Developer ID, sign with the hardened runtime and notarize each release, so macOS opens the app without a warning.
- [ ] **Add screenshots and a short demo to the README** (good first issue)<br>Show the overview, monitor and menu bar helper. Use sample data, not private file names.
- [ ] **Design a new icon and look for the Unlagged name** (help wanted)<br>The current wave icon comes from the old name. It needs an original design that works on every platform.
- [ ] **Offer a Homebrew cask**<br>Let people install with one command once releases are notarized.
- [ ] **Get the app ready for translation** (good first issue)<br>Move text into string catalogs, then invite translators.

## Next: smart pop-ups

Notice trouble as it starts, explain it and offer a fix.

- [ ] **Show a pop-up for frozen apps and low memory**<br>Float a small pop-up near the menu bar, with Wait and Force quit for frozen apps and Quit for the apps using most memory. Nothing closes unless the person chooses it.
- [ ] **Spot apps that stay busy**<br>Show a pop-up when an app has used a lot of processor time for several minutes, with the option to quit it or ignore it from then on.
- [ ] **Offer quick fixes when the disk is nearly full**<br>Turn the low disk space notification into a pop-up that shows what can be cleared safely.
- [ ] **Explain heat and battery drain** (research)<br>When the Mac is hot or the battery drops quickly, say which apps are most likely responsible.
- [ ] **Let people set when pop-ups appear** (good first issue)<br>Stay quiet during full-screen apps, presentations and Focus. Allow an app to be ignored for good.
- [ ] **Record past slowdowns**<br>Keep a short history on the Mac of what froze, when, and how busy the Mac was, so repeat offenders stand out.
- [ ] **Make sure Unlagged never freezes** (help wanted)<br>Find anything that blocks the main thread, such as large lists, icons and system calls. Add a test that fails when a screen takes too long.
- [ ] **Use little memory and power in the background** (help wanted)<br>Measure the menu bar helper over a full day, then set limits that every release must meet.

## Next: clear readings

Show how the Mac is really doing, and say how every number is measured.

- [ ] **Open an app to see its processes**<br>Let people expand an app to see each helper, what it uses and what started it, then quit just that one where it's safe.
- [ ] **Show disk, graphics and energy use by app** (research)<br>Add what each app reads and writes, its graphics use and its share of battery drain.
- [ ] **Check our numbers against Activity Monitor** (good first issue)<br>Add a repeatable test that compares memory, processor and swap figures with macOS's own tools and reports any gap.

## 0.15 Command line

Use the same engine from the terminal and in scripts.

- [ ] **Add an unlagged command**<br>Start with `unlagged scan`, `unlagged space` and `unlagged duplicates`, using UnlaggedCore.
- [ ] **Add JSON output** (good first issue)<br>Add `--json` to every scan so other tools can read the results.
- [ ] **Make cleaning safe in scripts**<br>Show a dry run by default. Require `--confirm` to move anything, and always use the Trash.

## 0.16 Images and video

Shrink media without surprises.

- [ ] **Compress images**<br>Convert or compress JPEG, PNG and HEIC with a before and after preview. Keep the original unless the person says otherwise.
- [ ] **Remove private details from photos** (good first issue)<br>Strip location and camera details from copies of chosen photos.
- [ ] **Find videos worth compressing**<br>List large videos with an estimate of the space each could save.

## 0.17 Security scan

Explain more, and never overclaim.

- [ ] **Check what starts automatically**<br>Cover login items, launch agents, browser extensions and configuration profiles, with a plain explanation of each.
- [ ] **Score findings and explain why**<br>Group findings by how unusual they are. Always show the reason.
- [ ] **Scan any folder with ClamAV** (good first issue)<br>Extend the Downloads scan to chosen folders, and check that virus definitions are up to date.
- [ ] **Check Mac security settings**<br>Report on FileVault, the firewall, Gatekeeper and automatic updates, with links to change them.

## 0.18 Network view

See which apps use the internet. Read only.

- [ ] **List live connections by app**<br>Show each app, where it connects and how much it sends and receives.
- [ ] **Remember connection history**<br>Keep an optional history on the Mac, with a clear button to erase it.
- [ ] **Alert on an app's first connection**<br>Tell the person when an app connects for the first time.

## 0.19 Recovery

Get files back, honestly.

- [ ] **Undo a cleanup**<br>Put back everything from a past cleanup that's still in the Trash.
- [ ] **Restore from Time Machine snapshots**<br>Browse local snapshots and copy a file back.
- [ ] **Research recovering deleted files** (research)<br>Test what's possible on external disks and memory cards. Files erased from modern built-in SSDs usually can't be recovered, so the app must say so.

## 1.0 Stable

Ready for everyone.

- [ ] **Review accessibility** (help wanted)<br>Test every screen with VoiceOver, keyboard only, larger text and increased contrast.
- [ ] **Get an outside review of file removal** (help wanted)<br>Ask experienced developers to try to break SafetyGuard.
- [ ] **Add automatic updates** (blocked)<br>Offer signed updates that people approve.

## Later: firewall

Block connections app by app.

- [ ] **Plan the firewall** (research)<br>Decide between working alongside LuLu, reusing its GPL-3.0 code with credit, or writing our own.
- [ ] **Build a network filter extension** (blocked)<br>Needs Apple's Network Extension entitlement, a Developer ID and notarization.

## Later: every platform

One engine, with an app that suits each system.

- [ ] **Split out a shared engine** (research)<br>Separate portable code such as duplicate finding from code that only works on macOS. Choose the language for shared parts.
- [ ] **Linux app** (help wanted)<br>Start with the command line, then add an interface.
- [ ] **Windows app** (help wanted)<br>Start with space map, large files, duplicates and temporary files.
- [ ] **Android app** (help wanted)<br>Focus on storage, duplicates, similar photos and large media. Android doesn't let ordinary apps clear other apps' data.
- [ ] **iPhone and iPad app** (help wanted)<br>Focus on similar photos, large videos and storage. iOS keeps apps separate, so it can't clean other apps.

## What we won't do

- Fake urgency, scary counts or made-up speed claims.
- Sell or collect people's data.
- Call Unlagged an antivirus.
- Remove language files from apps, because it can break them.
- Copy code or design from closed apps.
