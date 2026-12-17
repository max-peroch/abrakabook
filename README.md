# Abrakabook

A lightweight Mac menu bar app that runs calibre plugins on the files you drop on it. No calibre install, no
command line.

Calibre's File type plugins (the kind calibre runs when you import a book) normally need calibre and a terminal
or its GUI. Abrakabook gives them a drop zone: drop a file, the plugins you enabled run on it in order, and the
results land in `~/Downloads`.

Abrakabook comes with no plugins. You add the ones you want. For example,
[DeACSM](https://github.com/Leseratte10/acsm-calibre-plugin) turns an Adobe `.acsm` download ticket into the book.

**Third-party plugins never run on your Mac.** Calibre plugins are arbitrary code written by others, so every
one runs inside a virtual machine, isolated from the rest of your system. A plugin only sees the file it is
processing, the plugin zips (read-only) and calibre's settings folder, never your documents, photos or accounts.

## Install

1. Download `Abrakabook.dmg` from the [Releases page](https://github.com/max-peroch/abrakabook/releases) and drag
   Abrakabook into Applications. (`Abrakabook.zip` holds the same app.)
2. Open it. The app isn't signed with an Apple Developer ID, so macOS blocks the first launch. How you allow it
   depends on your macOS version:
   - macOS 15 (Sequoia) or later: open System Settings → Privacy & Security, scroll to the message about
     Abrakabook and click **Open Anyway**.
   - macOS 12 to 14: right-click the app and choose **Open**.
   - Any version, in a terminal: `xattr -dr com.apple.quarantine /Applications/Abrakabook.app`
3. Wait for the first-launch set-up, 10 to 30 minutes. The app builds a small virtual machine (about 400 MB on
   disk) that runs calibre. The bubble shows the progress. This happens once.

Abrakabook runs on macOS 12 (Monterey) or later. Both Apple silicon and Intel Macs are supported, but only Intel has been tested.

## Using it

1. Click the menu bar icon to open the bubble. It closes when you click elsewhere or press Esc. Right-click (or
   control-click) the icon for Settings, About and Quit.
2. Open **Settings** (⌘, or the gear in the bubble), then **Install Plugin…** on the Plugins tab, and add a calibre
   plugin `.zip`. A zip that holds
   several plugins (a source download, a bundle) lets you tick the ones you want. Only File type plugins are
   supported.
3. Tick the plugins to enable and use the arrows to set the order. Each enabled plugin runs on every dropped
   file, and its output is the next one's input.
4. Drop files on the menu bar icon (the bubble opens as you drag over it), on the bubble, or on Abrakabook's icon in
   Finder or the Dock. The results appear in `~/Downloads` and in the bubble: click one to show it in Finder.

Each plugin shows what it takes and makes, like ".acsm → epub, pdf". A plugin that takes nothing the previous one
makes is shown in red, with the reason, and is skipped. The drop zone only accepts the files the first plugin
takes.

On the **calibre & VM** tab you can pick the calibre version and how much memory the VM may use (1 GB by
default). Changing either restarts it. If the first set-up failed, **Try again** is there.

### Example: `.acsm` tickets

An `.acsm` file isn't a book but a ticket that lets an Adobe ID download one. With DeACSM installed:

1. Install `DeACSM_0.0.16.zip` (from the plugin's Releases page) and enable it.
2. Drop an `.acsm` file. The first one signs this Mac in to Adobe by itself, as an anonymous Adobe Digital
   Editions would. There is nothing to enter and no Adobe ID is used.
3. The EPUB or PDF comes out. It keeps Adobe's DRM, so it opens only in apps that can use the same sign-in.

The sign-in is kept in `~/Library/Application Support/Abrakabook/calibre-config/plugins/DeACSM/account`: back it
up. If it stops working, DeACSM keeps the old one in a `replaced-…` folder next to it and signs in again. Each ACSM
link usually works once or a few times, and loans expire. Use it only for books you're entitled to read.

### Good to know

- Plugins run in real calibre inside a virtual machine that Abrakabook builds itself. The VM keeps them away
  from your files and apps: a plugin runs as an unprivileged user on a read-only disk, so it can't change the
  system or other plugins, and nothing it does stays in the VM. It does have network access, which many plugins
  need, so a plugin can still send out the files you drop on it: install only plugins you trust.
- Files dropped together are handled one at a time. A run is stopped after 300 seconds.
- Plugins that need calibre's conversion engine, library or a settings window won't run. A plugin that needs
  settings runs with its defaults, or with JSON you edit in
  `~/Library/Application Support/Abrakabook/calibre-config`.
- Known issues: DeACSM 0.0.16 doesn't work with calibre 9.20.0 or later (pick 9.19.0 in the settings).

## Build, test and publish

Needs macOS 12 or later and Xcode or the command line tools (`xcode-select --install`). The project is also a
Swift package, so `swift build` and `swift test` work, and IDEs can open it.

```bash
./build.sh      # makes build/Abrakabook.app (VERSION=1.2.0 sets the app's version)
./test.sh       # runs the tests (swift test)
./package.sh    # makes build/Abrakabook.dmg and build/Abrakabook.zip
```

Pushing a tag like `v1.0.0` runs `.github/workflows/release.yml`, which tests the code, builds the app and
publishes the `.dmg` and `.zip` on the repository's Releases page. For a signed and notarized build, set
`SIGN_IDENTITY` (a Developer ID Application identity) and `NOTARY_PROFILE` (a `notarytool` keychain profile);
this is untested.

## License

Copyright (C) 2026 max-peroch. Abrakabook is free software under the
[GNU General Public License, version 3 or later](LICENSE).

Abrakabook doesn't include calibre or any plugin: the VM downloads calibre when it starts, and you add the plugins
yourself. They have their own licenses.
