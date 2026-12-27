<div align="center">

<img src="Resources/AppIcon.png" width="120" alt="Mrigora app icon">

# Mrigora

**Find any file on your Mac by describing it.**

A free, open-source file browser for macOS. It gathers your files into one
Library, understands plain-English searches, and helps you make space.

![macOS 14 or later](https://img.shields.io/badge/macOS-14%20or%20later-1f4e79)
![Apple silicon](https://img.shields.io/badge/Apple%20silicon-M1%20and%20later-1f4e79)
![MIT license](https://img.shields.io/badge/license-MIT-3b82c4)

[Install](#install) · [Features](#features) · [Supported Macs](#supported-macs) · [Privacy](#privacy)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/home-dark.png">
  <img src="docs/images/home-light.png" alt="Mrigora's Home screen: files by kind, space you could free, and where downloads came from">
</picture>

</div>

> **Beta:** Mrigora moves, renames and trashes real files. Keep a backup, and
> please report anything that goes wrong in Issues.

## See it

One minute, with sound:

https://github.com/user-attachments/assets/6ca69f10-4e23-4e6a-8bed-77d22845fc35

### Search the way you talk

Type *"pdfs from gmail this month"*. Each part Mrigora understood becomes a
chip you can remove.

<picture>
  <source media="(-webkit-video-playable-inline)" srcset="docs/images/search.gif">
  <source type="image/avif" srcset="docs/images/search.avif">
  <img src="docs/images/search.gif" alt="Typing &quot;pdfs from gmail this month&quot;, then removing the Gmail chip to widen the search">
</picture>

### Browse by kind, see the details

<picture>
  <source media="(-webkit-video-playable-inline)" srcset="docs/images/browse.gif">
  <source type="image/avif" srcset="docs/images/browse.avif">
  <img src="docs/images/browse.gif" alt="Opening Images, selecting a picture, showing the Inspector and switching to a list">
</picture>

### See what your developer tools leave behind

<picture>
  <source media="(-webkit-video-playable-inline)" srcset="docs/images/make-space.gif">
  <source type="image/avif" srcset="docs/images/make-space.avif">
  <img src="docs/images/make-space.gif" alt="Opening Developer Junk from Home and choosing four old projects to clear">
</picture>

*The clips are drawn from the app's own screens with made-up sample files; the
pointer is added.*

## Features

- **Library:** images, videos, music, documents, archives and apps from your
  Mac and cloud drives, kept up to date by Spotlight.
- **Search:** kinds, dates, sizes and download sources in plain English. Each
  part it understood shows as a chip you can remove. Text inside images is
  found too, read on your Mac with Vision.
- **Quick Search:** ⇧⌘Space opens a search panel from any app.
- **Browsing:** folders, Back and Forward, Dual Pane (⌘D), Quick Look, tags,
  rename, copy and move with progress and a choice when names clash.
- **Workspaces:** one page per project, gathering folders and files without
  moving them.
- **Make Space:** duplicates, look-alike photos, leftover installers, idle
  downloads and developer junk such as `node_modules` and DerivedData. Files
  go to the Trash, never deleted outright.
- **Activity:** changes Mrigora makes to your files are recorded and can be
  undone (⌘Z).
- **Tidy Up:** sorts loose Desktop files into folders. Optional rules are off
  by default.
- **Mac Health, menu bar and Shortcuts:** live readings, recent downloads and
  actions for Shortcuts and Siri.

## Supported Macs

| Your Mac | Works? |
|---|---|
| Apple silicon: M1, M2, M3, M4, M5, including Pro, Max and Ultra | Yes |
| Intel | Not supported |

Mrigora runs on **macOS 14 (Sonoma) or later**. So far it has been tested on an
M5 Mac with macOS 26. If something is wrong on another Mac, please open an
issue.

Not sure what you have? Choose Apple menu > About This Mac.

## Install

There is no ready-made download yet, so you build Mrigora on your own Mac. It
takes three commands, and you don't need to know how to code.

**1. Get Xcode.** Install Xcode 26 or later from the
[Mac App Store](https://apps.apple.com/app/xcode/id497799835). It is free but
large. Your version of macOS must be new enough for that Xcode, which can mean
newer than macOS 14. Open Xcode once and accept its terms, then
run this in Terminal so your Mac uses it:

```bash
sudo xcode-select -s /Applications/Xcode.app
```

**2. Download Mrigora.**

```bash
git clone https://github.com/prayagpadwal/mrigora-app.git ~/mrigora-app
```

**3. Build and install it.** If Mrigora is already open, this closes it.

```bash
~/mrigora-app/scripts/install.sh
```

Mrigora is now in your Applications folder. The first time you open it, macOS
asks for access to Desktop, Documents and Downloads. Mrigora can only show the
folders you allow; you can change this later in System Settings > Privacy &
Security > Files and Folders.

### Update

```bash
git -C ~/mrigora-app pull && ~/mrigora-app/scripts/install.sh
```

### Uninstall

Quit Mrigora and drag it from Applications to the Trash. To remove its saved
data too, delete `~/Library/Application Support/Mrigora`. Your own files are
not touched.

### If something goes wrong

- **The build can't find Xcode, or mentions Command Line Tools:** run the
  `xcode-select` command from step 1 again.
- **`codesign` fails:** move the `mrigora-app` folder out of iCloud Drive,
  OneDrive or Dropbox, then try again.
- **macOS keeps asking for folder access after updates:** create a self-signed
  Code Signing certificate named `Mrigora Dev` in Keychain Access. The build
  script uses it when it exists.

## For developers

```bash
./scripts/test.sh        # run the tests
./scripts/build-app.sh   # build Mrigora.app without installing it
./scripts/snapshots.sh   # render every screen to PNG, with sample files only
```

Build products go to `~/Library/Caches/Mrigora/build`. Set
`MRIGORA_BUILD_DIR` to use another folder.

## Privacy

Mrigora has no account and no analytics, and its code makes no network
requests. What it remembers (the Library list, text read from images,
activity, saved searches and workspaces) stays in
`~/Library/Application Support/Mrigora`.

## Project layout

| Folder | What is there |
|---|---|
| `Sources/MrigoraCore` | Logic with no interface, covered by tests |
| `Sources/MrigoraApp` | The SwiftUI app |
| `Tests/MrigoraCoreTests` | Swift Testing tests |
| `scripts` | Build, test, install and snapshot scripts |

## Credits

Mrigora is an independent project, inspired by Finder and by file browsers such
as [Homy](https://tryhomy.app). It is not affiliated with or endorsed by Apple
or Homy.

Product names belong to their owners. They are used only to describe where
files come from or which apps can open them.

## License

[MIT](LICENSE)
