# ClutchFiles — Building, testing and the folder

## What's in this folder

| Path | What it is | Ships in the app? |
|---|---|---|
| `Sources/ClutchFiles/` | The menu-bar app: wheels, tool windows, menu, ClutchFiles window | Yes (compiled) |
| `Sources/ClutchFilesCore/` | The engines: convert, compress, PDF, media, documents | Yes (compiled) |
| `Assets/AppIcon.png` | The app icon, 1024 px, already fitted to Apple's tile | Yes (as `AppIcon.icns`) |
| `Tests/ClutchFilesCoreTests/` | Unit and contract tests | No |
| `e2e/` | Real-app checks: drags real files onto the running app | No |
| `scripts/bundle.sh` | Builds the app and installs it to `~/Applications/ClutchFiles.app` | No |
| `docs/` | Principles, the Output Contract, the conversion matrix, this guide | No |

The installed app holds only the program, its `Info.plist`, the icon and its signature.

## Build and run

```bash
scripts/bundle.sh
```

```bash
open ~/Applications/ClutchFiles.app
```

Builds go to `~/Library/Caches/ClutchFiles-build`, outside any synced folder (OneDrive, Dropbox…): synced
folders add file attributes that break code signing. That cache can be deleted any time; the next build
recreates it (a few minutes).

## Tests

Unit and contract tests:

```bash
swift test --scratch-path ~/Library/Caches/ClutchFiles-build
```

Real-app checks (the app must be running; they move the mouse, so don't use the Mac meanwhile):

```bash
B=~/Library/Caches/ClutchFiles-e2e; mkdir -p $B && swiftc -O e2e/Driver.swift -o $B/Driver && swiftc -O e2e/DragSource.swift -o $B/DragSource && $B/Driver $B/work $B/DragSource
```

- `ONLY=<part of a check name>` runs only matching checks, e.g. `ONLY="PDF Split"`.
- `KEEP_OPEN=1` leaves the tool windows open afterwards, for screenshots.
- The simulated drags are occasionally flaky; rerun a single failure with `ONLY=` before suspecting the app.

## What the app does on its own

- **First launch:** registers as a login item (`LoginItem.swift`) and shows the one-time file access
  setup (`SetupWindow.swift`), which asks macOS for Desktop, Documents, Downloads, iCloud Drive and each
  cloud folder in one go. Each of these runs once (`OneTimeDefault`); the user's later choices stand.
- **Later launches:** opening the app drops the menu-bar menu down; started at login, it stays quiet.
- **Menu:** Open ClutchFiles… (how-to window, open-at-login switch, Quit) and Set Up File Access….

To see the first launch again on this Mac:

```bash
defaults delete app.clutchfiles.ClutchFiles
```

## Permissions during development

Test builds are signed ad hoc (no Apple Developer certificate), so macOS treats every rebuild as a new
app and forgets its folder permissions: expect the "Allow" prompts again after `scripts/bundle.sh`.
Builds signed with the Developer ID certificate keep their permissions across updates.

## Changing the icons

- **App icon:** replace `Assets/AppIcon.png` with a square 1024 px PNG whose tile follows Apple's grid
  (824 px rounded square, corner radius 185, centred). `scripts/bundle.sh` makes every size.
  If macOS 26 shows it inside a grey box, the tile shape doesn't match the grid.
- **Menu-bar icon:** drawn in code in `Sources/ClutchFiles/MenuBarGlyph.swift`.

## Working in a synced folder

If the repository lives in OneDrive or Dropbox, the sync client may mark every file "executable" and make git
list every file as changed. Run `git config core.fileMode false` in that clone so git ignores permission flags.

## Demo media

`docs/media/` holds the demo video (60 fps) and a still from it. The README plays a copy uploaded
through GitHub's editor, because GitHub only shows a player for uploaded videos: after changing the file, upload it again
and update the link. The wheels in it are drawn by the app's own `WheelView`, and the
Compress window and file sizes come from the real app code, run on generated sample pictures. The music and sound effects were
synthesized for this video; no samples or recordings are used.
