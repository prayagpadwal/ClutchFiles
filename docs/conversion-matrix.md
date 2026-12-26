# ClutchFiles — Conversion Matrix (final)

**Status (2026-10-28): every ✅ v1 item below is built and tested** — 268 unit tests, 154 real-app checks.

Every input type × every output, decided on three questions:
1. **Would a normal person want this?** (Audio → PNG: no. Markdown → PNG: yes.)
2. **Can we do it well, on the Mac, without uploading?** A bad result costs more trust than a missing option.
3. **Can we do it without bloating the app?** Prefer what macOS already ships (ImageIO, PDFKit, Vision, AppKit text system, AVFoundation); ffmpeg is the only outside engine.

Legend: ✅ v1 (build now) · 🟡 later (worth it, needs more work) · ❌ never (makes no sense or can't be done well)

The Shift wheel holds **at most 8 slices** — beyond that it's hard to hit a slice while dragging — so each row is also ordered by popularity.

---

## 1. Shift wheel (convert) — what each input offers

| Input | Wheel (in order) | Notes |
|---|---|---|
| **Photo** (JPG, PNG, HEIC, WebP, AVIF, TIFF, BMP) | JPG · PNG · HEIC · AVIF · PDF · **TXT (OCR)** · TIFF · GIF · BMP (first 8, minus the photo's own format) | ✅ **TXT** = read the text in the photo (Apple Vision, on-device). GIF stays until a "Make GIF" tool exists; WebP output waits for the encoder approval. |
| **Animated GIF** | **MP4** · **WebM** · PNG · JPG · PDF | ✅ New: GIF → MP4 is a top request (10× smaller files). Stills use the first frame. |
| **SVG** | PNG · JPG · PDF · HEIC | ✅ New. Rendered by macOS at 2× for crisp output. |
| **PDF** | JPG · PNG · TXT · MD · **DOCX** · **HTML** · HEIC · TIFF | ✅ New: DOCX/HTML keep text + basic formatting; complex layouts (columns, tables) will be simplified — the app says so. 🟡 EPUB later. ❌ PPTX/XLSX from PDF (needs heavy engines; poor results). |
| **Markdown** (.md) | **PDF · PNG · JPG** · DOCX · HTML · TXT · RTF | ✅ New. Headings, bold/italic, lists, links, quotes and code blocks keep their look. Long documents → numbered page images, like PDF. |
| **Plain text & code** (.txt, .swift, .py, .js, .ts, .json, .sql, .sh, .css, .yaml, .xml, …) | **PDF · PNG · JPG** · DOCX · HTML · MD · RTF | ✅ New. Code is typeset in a monospaced font with line wrapping; MD wraps it in a fenced code block. |
| **Word & rich text** (.docx, .doc, .rtf, .rtfd, .odt, .html) | PDF · DOCX · TXT · MD · PNG · JPG · HTML · RTF (minus its own) | ✅ New. macOS reads/writes these natively. Embedded images/tables may simplify — stated in the result. 🟡 Pages (.pages) input later. |
| **CSV / TSV** | **PDF** · PNG · HTML · MD (table) · TSV↔CSV | ✅ New: renders a clean table. 🟡 XLSX in/out later (needs our own writer; no heavy engine). |
| **Subtitles** (.srt, .vtt) | VTT↔SRT · TXT | ✅ New. TXT = just the spoken lines, no timings. |
| **Video** (MP4, MOV, MKV, WebM, AVI, WMV) | MP4 · MOV · GIF · MP3 · WebM · MKV · AVI · WMV | ✅ Already built. Frame grabs live in the Command wheel ("Save frames", 🟡). |
| **Audio** (MP3, M4A, WAV, FLAC, OGG, Opus, AIFF, WMA) | MP3 · M4A · WAV · FLAC · OGG · Opus · AIFF · WMA | ✅ Already built. 🟡 "Transcribe → TXT" (on-device speech) later as a tool. |
| **Archives** (.zip, .tar, .tar.gz, .tgz) | **Extract** · ZIP · TAR.GZ | ✅ New, using macOS's built-in tools. 🟡 RAR/7z extract later (licensing check). |
| **Folders** | — | 🟡 Folder → ZIP later. The Control wheel works on folders (copy, move, AirDrop…). |
| **Slides** (.pptx, .key) | — | 🟡 Later. Needs a ~90 MB Java runtime; we'd only add it if users ask. |
| **Spreadsheets** (.xlsx, .numbers) | — | 🟡 Later (XLSX → CSV/PDF is the first step). |
| **EPUB** | — | 🟡 Later (EPUB → PDF/TXT). |
| **Anything else** | — | Shows a bubble: *"ClutchFiles can't convert .xyz files yet."* Never silent. |

## 2. Combinations rejected on purpose (❌ never)

| Combination | Why not |
|---|---|
| Audio → any image/document | Nothing meaningful to show. (A waveform video is a separate tool.) |
| Image/document → audio or video | Pointless output. (Slideshows are a different product.) |
| Video → document formats | No sensible result. |
| Text/Markdown → audio | That's text-to-speech — a different product. |
| Photo → DOCX/MD/HTML | Use TXT (OCR) instead; a picture in a Word file is not what people mean. |
| PDF → PPTX/XLSX | Needs heavy engines and gives poor results — users get a broken file. |
| Archive → anything but extract/re-pack | Archives are containers, not content. |
| Mixed selections (e.g. a PNG + an MP3) | Only formats valid for **every** selected file are offered; if none, the bubble explains. |

## 3. Command wheel (tools) — unchanged plus small additions

| Input | Tools |
|---|---|
| Photo | Compress · Form Photo · Metadata · Edit · Annotate · Add BG · Crop · Redact (built) |
| PDF | Organize · Split · Merge (built) · 🟡 Compress PDF |
| Video | Compress · Trim (built) · 🟡 Crop · Speed · Join · Split · Save frames · Make GIF |
| Audio | Compress · Trim (built) · 🟡 Normalize · Mono/Stereo · Bleep · Visualizer · Transcribe |
| Documents / text / code | 🟡 Word count & stats, Find & replace (only if users ask) |

## 4. v1 build order
1. **Documents engine** (Markdown, text & code, Word/rich text → PDF/PNG/JPG/DOCX/HTML/TXT/MD/RTF) — all native, ~0 MB added.
2. **Photo → TXT (OCR)**, **SVG input**, **animated GIF → MP4/WebM**.
3. **PDF → DOCX/HTML**.
4. **CSV/TSV**, **subtitles**, **archives**.
5. **"Can't convert .xyz yet" bubble** and the forgiving-keys fix (latest key wins).
