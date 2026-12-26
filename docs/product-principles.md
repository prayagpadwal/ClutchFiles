# ClutchFiles — Product Principles

How decisions about what goes into ClutchFiles get made. Read this before proposing a feature.

## Feature gate (every new feature, in order)

1. **Job:** does it make a file fit where it's going? If not, stop.
2. **Painkiller or vitamin?** Painkiller = someone is blocked right now (upload rejected, email
   bounced). Vitamin = nice to have. Vitamins wait until users ask.
3. **Status quo:** what do people use today, and are we clearly faster at the moment of the drag?
4. **Slot:** which key, and can it fold into an existing slice?
5. **Doubt pass:** someone tries to argue it out before any code is written.
6. **Done means verified:** unit tests, a real-app check, and the budgets below still hold.

## The job

**ClutchFiles makes any file fit where it's going, without opening an app.**

People rarely convert or compress for fun. They do it because something rejected the file:
a portal won't take HEIC, a form wants 600×600 under 240 KB, Gmail says "too large",
an application wants one PDF instead of five photos.

The three keys follow from that:

| Key | Meaning | Examples |
|---|---|---|
| Shift | Change what it **is** | HEIC → JPG, MD → PDF, photos → one PDF |
| Command | Change what's **in** it | Compress to a size, crop, form photo, organize pages |
| Control | Send it **somewhere** | AirDrop, Float, Move, Copy, Terminal |

## Rules

1. **The wheel is the scarce resource, not app size.** Wheels are contextual, so new file
   types are free. New slices on a full wheel are not: at most 8 per wheel, ever.
2. **Fold before you add.** A new need goes inside an existing slice first ("Fit for email"
   is a Compress preset, not a new tool).
3. **One drop beats one screen beats an editor.** If it needs placing, drawing or several
   steps, it belongs in a different product.
4. **Don't rebuild what macOS already does well.** Preview signs and encrypts PDFs; Finder
   batch-renames. Only beat them when we are clearly faster at the moment of the drag.
5. **Never a fourth key.** Three is learnable. Four is a manual.
6. **A bad result costs more trust than a missing feature.** Say "can't do .xyz yet" instead
   of shipping a poor result.
7. **Complete, not wide.** What we build, we build fully — edge cases, errors, tests,
   real-app checks. What we don't build, we say no to.
8. **The maintainer decides.** These rules guide recommendations; they don't replace the call.

## Budgets (measured, so "lightweight" stays true)

| Dimension | Today (2026-11-05) | Rule |
|---|---|---|
| App size | 4.6 MB with the app icon (without bundled ffmpeg) | ≤ 40 MB with ffmpeg |
| Architectures | arm64 only | Apple silicon only, by decision |
| Idle memory | ~38 MB resident, 15 MB footprint | must not grow past 60 MB idle |
| Idle CPU | 0.3–0.4 % (60 Hz polling) | ≤ 1 % |
| Wheel appears | instant in tests | under 100 ms after the key tap |
| Tests | 333 unit tests passing; 195 real-app checks | every feature adds both; none may fail |
| Network | none | no network calls except checking for updates |

## Scope

**Built:**
- Compress PDF, with target size
- Size presets in Compress for every type: email 10 / 20 / 25 MB, custom
- Shift → PDF with several photos selected makes one ordered PDF
- Remove background, inside Background and Form Photo (white background for forms)

**Deferred** until real users ask: searchable PDF (OCR), transcribe, save frames, watermark.

**Declined:** sign and fill, protect/unlock PDF (Preview does both), batch rename (Finder),
QR codes, AI summarize/translate, PDF ↔ PowerPoint/Excel, upscaling, PDF text editing.

## Before the first release

1. Onboarding that teaches the gesture with a practice wheel — the biggest risk is people not
   discovering drag + key, not missing features.
2. Settings (rebind keys, hide slices). Open at login is done: on from the first launch, with a
   switch in the ClutchFiles window to turn it off (it then stays off).
3. Bundled Apple-silicon LGPL ffmpeg, so video and audio tools work without Homebrew.
4. Signed and notarized `.dmg` download.
5. Opt-in, on-device count of slice usage, so the next feature decision uses data.

Requirements shown to users: a Mac with Apple silicon (M1 or newer) and macOS 13 or later.

## Done so far

- **One look for every window:** compact windows (Compress, Split, Merge, Metadata) share a frosted
  layout with a file header, a mode switch, a "what will happen" line and a blue main button; big
  windows (Organize, Crop, Edit, Annotate, Redact, Background, Form Photo, Trim) got frosted panels.
- **App icon:** the navy wheel (`Assets/AppIcon.png`, fitted to Apple's tile so macOS 26 doesn't box it).
  **Menu-bar icon:** the same wheel in silver, graphite on light menu bars (drawn in code).
- **Opening the app** (Applications, Launchpad, Spotlight) drops the menu-bar menu down, like other
  menu-bar apps; it stays quiet when started at login. The menu's **Open ClutchFiles…** shows a window
  with the three keys, an "Open at login" switch and Quit.
- **Opens at login by default:** the first launch registers ClutchFiles as a login item,
  so it is ready after every restart. Switching it off in the window is respected from then on.
- **One-time file access setup:** the first launch asks macOS for Desktop, Documents,
  Downloads, iCloud Drive and each cloud folder in one go, so no drag stops for a prompt later.
  Reopen it from the menu (Set Up File Access…). Not Full Disk Access: it exposes far more than
  ClutchFiles needs. USB and network drives still ask once, on first use. Test builds lose these
  permissions on every rebuild (ad-hoc signing); signed builds keep them.
- **A calmer wheel:** frosted glass with a soft shadow and a neutral tint, slices
  separated by even gaps instead of outlines, the hovered slice lit in the system accent colour,
  normal-weight labels, the file's name and size in the middle, and a 0.15 s fade-and-grow
  when it opens (simply appears with Reduce Motion).
