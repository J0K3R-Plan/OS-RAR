<p align="center"><img src="Bilder/icon.png" width="160" alt="OS RAR icon"></p>
<h1 align="center">OS RAR</h1>
<p align="center">Pack and extract archives on the Mac, with a classic interface.</p>

<p align="center"><a href="README.md">Deutsch</a> | <b>English</b></p>

![OS RAR main window](Bilder/main-window-en.png)

## Features

- Browse folders and archives like in a file manager
- View files without extracting the whole archive
- Create archives with a choice of compression levels
- Protect ZIP archives with a password (AES-256)
- Add files to archives and delete them
- Test archives for errors
- Drag files in and out with the mouse
- Interface in German, English, Spanish and Russian
- For existing files: overwrite, skip or rename

## Formats

| Format | Extract | Create | Edit | Password |
|---|:-:|:-:|:-:|:-:|
| ZIP | yes | yes | yes, without password | yes |
| 7z | yes | yes | yes | no |
| TAR, TAR.GZ, TAR.BZ2, TAR.XZ | yes | yes | yes | no |
| RAR, RAR5 | yes | no | no | no |
| ISO, CAB, LHA, XAR, CPIO | yes | no | no | no |

Multi-part archives (`.part1.rar`, `.r00`, `.7z.001`) are recognized if all parts are in the same folder.

## Installation

1. Download `OS-RAR-Installer.pkg` from **Releases** and open it.
2. The installer is not notarized by Apple, so macOS blocks it at first. Go to **System Settings > Privacy & Security** and click **Open Anyway**.

Requires macOS 13 or later, on Apple silicon or Intel.

## Language

OS RAR starts in your Mac's language. To change it, use the menu **OS RAR > Language**. The app then restarts.

## Building it yourself

All you need are Apple's Command Line Tools (`xcode-select --install`).

```bash
zsh Quellcode/bauen.sh          # builds "OS RAR.app"
zsh Quellcode/testen.sh         # runs the tests
zsh Quellcode/installer.sh .    # builds the installer (after bauen.sh)
```

## Known limits

- Encrypted RAR and 7z archives cannot be opened.
- File names stay visible in password-protected ZIP archives.
- Compressed RAR archives, Intel Macs and dragging with the mouse have had little testing so far.

## Technology

Written in Swift with AppKit. Archives are read and written with [libarchive](https://www.libarchive.org), which is part of macOS. While extracting, OS RAR prevents archives from placing files outside the destination folder.

## Note

OS RAR is an independent project and is not affiliated with WinRAR, RARLAB or win.rar GmbH. The app and this project were made with the help of Claude.
