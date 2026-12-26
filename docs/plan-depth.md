# ClutchFiles — "Inch Wide, Mile Deep" Plan (2026-10-30)

Goal: a limited set of features where **every slice gives the expected result on real-world files,
every time**. Width stays where it is (three wheels, ≤ 8 slices). All new effort goes into depth.
Rules for choosing features live in [product-principles.md](product-principles.md).

## 1. The Output Contract (what "guaranteed" means)

Every slice, for every input it is offered for, must satisfy all eight:

| # | Promise | How it is checked |
|---|---|---|
| C1 | The original is never modified | SHA-256 of the input before and after |
| C2 | Output lands next to the original, never overwrites (" 2", " 3" names) | path + pre-existing decoy file |
| C3 | Output really is the promised type — by content, not extension | ImageIO / PDFKit / ffprobe sniffing |
| C4 | Content is preserved: upright orientation, pixel size, page count, duration (±0.25 s), text | decode and compare |
| C5 | Size promises are kept: "compress" never makes a bigger file; a target size is met or the app says why | byte counts |
| C6 | Failure is loud and clean: a plain-English reason, and no half-written file left behind | error text + folder listing |
| C7 | Inputs are recognized by content: a WebP named `.jpg` is treated as WebP | magic-byte sniffing |
| C8 | In a batch, one bad file doesn't stop the rest; the summary names the bad one | batch run with a corrupt file |

## 2. The torture corpus (generated in tests, never committed)

Real-world shapes that break naive tools:

- **Photos:** iPhone-style rotated JPEG/HEIC (EXIF orientation 6 and 3), CMYK JPEG, grayscale,
  16-bit PNG, PNG with transparency, indexed PNG, 1×1 pixel, 8000-px panorama, Display-P3 profile,
  WebP and AVIF inputs, wrong extension (WebP saved as `.jpg`), uppercase `.JPG`,
  unicode/emoji/space filenames, zero-byte file, truncated file.
- **PDFs:** text PDF, scanned (image-only) PDF, rotated pages, mixed page sizes, password-locked.
- **Text/docs:** UTF-8, UTF-16, Windows-1252, CRLF line endings, empty file, very long line.
- **CSV:** semicolon-separated, quoted newlines, BOM, ragged rows.
- **Media:** portrait phone video (rotation tag), odd pixel size (e.g. 641×361), no audio track,
  audio-only, mono, 0.3 s clip.
- **Archives:** unicode names, nested folders, empty archive.

## 3. Work order

1. **Contract harness + corpus** (tests only). Run every Shift slice against every matching corpus file.
2. **Fix every contract failure found.** Known from code reading, before even running:
   - Orientation is passed as metadata only; formats that ignore it (BMP, GIF, many PNG viewers)
     come out sideways → always write upright pixels (C4).
   - Format is decided by extension → a WebP named `.jpg` is never offered "→ JPG" (C7).
   - Compress can write a file larger than the original (C5).
   - Scanned PDF → TXT silently writes an empty file → fall back to on-device OCR (C4/C6).
   - ffmpeg errors reach the user as raw engine text → plain-English messages (C6).
   - A PDF that fails mid-render leaves a half-filled pages folder (C6).
3. **Build the "Make it fit" pack to the same contract:** Compress PDF (with target size),
   size presets in every Compress (10 / 20 / 25 MB), several photos → one PDF, remove background.
4. **Full run:** unit tests, contract tests, real-app checks; update budgets.
   Done 2026-11-05: 324 unit tests and 195 real-app checks pass.

## 3b. What the contract found and fixed (2026-10-30)

| Area | Bug found by the corpus | Fix |
|---|---|---|
| Photos | Phone photos (EXIF-rotated) came out sideways as AVIF; other formats relied on the tag | Every output is written upright |
| Photos | A WebP saved as `.jpg` was never offered a real JPG | Formats detected by content |
| Metadata | "Remove all" turned rotated photos sideways; any edit on AVIF failed | Upright output; AVIF quality capped at 0.99 |
| Compress | Could write a bigger file, miss a target silently, abort a batch on one bad file | Never bigger, never over target (or says why), ≥ 5% saving, batch keeps going |
| PDF | Scanned PDF → TXT/MD/DOCX/HTML wrote an empty file | On-device OCR fallback |
| PDF | A failed render left a half-filled pages folder | Folder removed on failure |
| Documents | Empty file → blank PDF/image | "This file is empty" |
| CSV | European Excel `;` CSVs came out as one column | Separator detected from the header |
| Video | Odd-size / 4:4:4 video failed as WMV/AVI/WebM | Even size + 4:2:0 for every encoder |
| Video | Silent video → MP3 failed with raw engine text | "This video has no sound"; engine text only in logs |
| Media compress | Size targets overshot; audio ate small budgets | Retries until met; audio shares the budget |
| Archives | Empty zip → empty folder | "This archive is empty" |

Built to the same contract: **Compress PDF** (keeps text; pictures only if a target needs it, and says so),
**Fit for email** (14 MB any provider / 7 MB work email, all files together, base64-safe) in every Compress,
**several photos → one PDF** (upright, A4-sized pages, JPEG inside), **remove background**
(Background tool + Form Photo white background, macOS 14+).

## 4. Width decisions waiting for the maintainer (not changed in code)

Recommended, because they make wheels simpler without losing real value:

- **Photo Shift wheel:** drop **GIF** and **BMP** outputs (a still photo → GIF is pointless; BMP is a
  1990s format). Wheel goes from 8 slices to 6: JPG · PNG · HEIC · AVIF · PDF · TXT (+TIFF).
- **Photo Command wheel:** Edit, Annotate and Add BG are vitamins (Preview/Photos already do them).
  Keep for now; decide with real usage counts after launch.

Nothing here removes a feature until the maintainer says yes.
