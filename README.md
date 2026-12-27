<p align="center"><img src="Assets/AppIcon.png" width="128" alt="ClutchFiles icon"></p>
<h1 align="center">ClutchFiles</h1>
<p align="center">Make any file fit where it's going. A free, open source menu-bar app for Mac.</p>

https://github.com/user-attachments/assets/e8c4a2d5-1b6e-4bbb-91e1-b9b21a61136a

<p align="center"><sub>🔊 GitHub starts videos muted. Click the speaker to hear it.</sub></p>

Drag any file, tap a key, and a wheel opens around your pointer. Drop the file on what you want.

<p align="center"><img src="docs/media/three-wheels.jpg" width="760" alt="The three wheels: Shift converts, Command edits or shrinks, Control sends"></p>

| While dragging, tap | The wheel offers |
|---|---|
| **⇧ Shift** | **Convert** to another format: HEIC → JPG, Markdown → PDF, several photos → one PDF |
| **⌘ Command** | **Tools:** compress to a size, crop, annotate, redact, remove a background, split or merge PDFs, trim video |
| **⌃ Control** | **Actions:** AirDrop, Float, Copy, Move, Copy Path, open in Terminal |

- **Private.** Files are processed on your Mac. The app makes no network connections.
- **Safe.** Converting and editing always write a new file next to the original.
- **Light.** It lives in the menu bar and needs no Accessibility permission.

It works with photos, PDFs, video, audio, documents, code, tables, subtitles and archives. See
[every conversion](docs/conversion-matrix.md).

## Install

You need a Mac with **Apple silicon (M1 or newer)** and **macOS 13 or later**. Removing backgrounds needs macOS 14.

There is no ready-made download yet, so you build it on your Mac. It takes a few minutes.

**1. Install [Xcode](https://apps.apple.com/app/xcode/id497799835)** (16 or newer) from the App Store and open it once.

**2. Download and build ClutchFiles.** In Terminal:

```bash
git clone https://github.com/prayagpadwal/ClutchFiles.git
cd ClutchFiles
scripts/bundle.sh
```

This installs `ClutchFiles.app` in the Applications folder inside your home folder.

**3. Open it:**

```bash
open ~/Applications/ClutchFiles.app
```

**4. For video and audio, install ffmpeg** (optional; everything else works without it). With
[Homebrew](https://brew.sh):

```bash
brew install ffmpeg
```

### First launch

ClutchFiles asks for access to your Desktop, Documents, Downloads and cloud folders, so it can save new files
next to the originals. It also sets itself to open when you log in. To turn that off, choose
**Open ClutchFiles…** in its menu.

### Update

```bash
git pull && scripts/bundle.sh
```

macOS treats each build as a new app, so it asks for folder access again.

### Uninstall

Turn off opening at login, quit ClutchFiles from its menu, then move `~/Applications/ClutchFiles.app` to the Trash.

## Contributing

Bug reports and pull requests are welcome. Start with these:

- [Development guide](docs/development.md): building, testing and the folder layout
- [Product principles](docs/product-principles.md): how features are chosen
- [Output Contract](docs/plan-depth.md): the quality promises every tool keeps

Please submit only code and artwork that you have the right to share under the MIT licence.

## Licence and trademarks

The code is under the [MIT licence](LICENSE). The **ClutchFiles name and icon are not covered by it**: if you
publish a modified version, please give it a different name and icon.

ffmpeg is a separate project with [its own licence](https://ffmpeg.org/legal.html). It is not included here.

ClutchFiles is an independent project. It is not affiliated with or endorsed by Apple or any other company. Mac,
macOS, AirDrop and other product names are trademarks of their owners.
