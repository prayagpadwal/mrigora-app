# Mrigora

A native file browser for macOS. Mrigora gathers the files you care about into
one Library, finds them with plain-English search such as *"invoices from
gmail this month"*, and helps you make space without deleting anything
outright.

Built with SwiftUI and Apple's own frameworks only: no third-party packages.

> **Beta:** Mrigora moves, renames and trashes real files. Keep a backup, and
> please report anything that goes wrong in Issues.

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

## Requirements

- An Apple silicon Mac with macOS 14 or later
- Xcode with Swift 6 (the full app, not only the Command Line Tools)

## Build and run

```bash
./scripts/test.sh        # run the tests
./scripts/build-app.sh   # build Mrigora.app
./scripts/install.sh     # build, then copy it to /Applications
./scripts/snapshots.sh   # render every screen to PNG, with sample files only
```

Build products go to `~/Library/Caches/Mrigora/build`. Set
`MRIGORA_BUILD_DIR` to use another folder. Don't build inside a cloud-synced
folder: the metadata it adds makes `codesign` fail.

The app is signed to run on your own Mac. macOS may ask again for access to
Desktop, Documents and Downloads after each build. To avoid that, create a
self-signed Code Signing certificate named `Mrigora Dev` in Keychain Access;
the build script uses it when it exists.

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

Mrigora was inspired by [Homy](https://tryhomy.app), a commercial file browser
for the Mac. Mrigora is an independent project: it is not affiliated with or
endorsed by Homy, and it contains none of Homy's code or artwork.

Product names mentioned in the app and in this repository belong to their
owners and are used only to describe where files come from or which apps can
open them.

## License

[MIT](LICENSE)
