<p align="center">
  <img src="Resources/logo.svg" width="128" alt="Reticle" />
</p>

<h1 align="center">Reticle</h1>

<p align="center">
  A free macOS screenshot tool — source available, free to use, built for people who take screenshots seriously.
</p>

<p align="center">
  <a href="https://github.com/croc100/Reticle/actions/workflows/ci.yml">
    <img src="https://github.com/croc100/Reticle/actions/workflows/ci.yml/badge.svg" alt="CI" />
  </a>
  <img src="https://img.shields.io/badge/platform-macOS%2013%2B-blue" />
  <img src="https://img.shields.io/badge/swift-5.9%2B-orange" />
  <a href="#license">
    <img src="https://img.shields.io/badge/license-Apache--2.0%20%2B%20Commons%20Clause-lightgrey" alt="License" />
  </a>
  <img src="https://img.shields.io/github/v/release/croc100/Reticle?include_prereleases&label=release&color=yellow" />
  <a href="https://github.com/croc100/homebrew-reticle">
    <img src="https://img.shields.io/badge/homebrew-tap-orange?logo=homebrew" alt="Homebrew tap" />
  </a>
</p>

<p align="center">
  <img src="docs/assets/demo.svg" alt="Reticle in action — annotation toolbar with freeze overlay" width="100%" />
</p>

---

## What is Reticle?

Reticle is a **macOS-native screenshot tool** that brings the full power of [ShareX](https://getsharex.com/) — the gold standard on Windows — to macOS.

Most macOS screenshot tools are either too simple (built-in Screenshot.app) or too expensive (CleanShot X at $29). Reticle is **completely free to use**, with a ShareX-style annotation toolbar, workflow automation, and cloud upload built in from day one.

---

## Features

### Capture

| Feature | Status |
|---|:---:|
| Region capture (freeze + annotate) | ✅ |
| Current screen · all screens | ✅ |
| Active window (no picker) | ✅ |
| Per-monitor capture | ✅ |
| Window capture (click-to-pick) | ✅ |
| Scrolling screenshot | ✅ |
| Last region repeat | ✅ |
| Saved regions | ✅ |
| Auto capture (interval timer) | ✅ |
| Capture delay (countdown) | ✅ |
| ShareX-style instant capture (drag or click) | ✅ |
| **Screen recording — region or screen (MP4 / GIF)** | ✅ |

### Annotation Tools

21 tools, ShareX-style toolbar that slides in from the top of the frozen screen.  
Each tool is **sticky** — stays active until you switch to another.

| Tool | Notes |
|---|---|
| Rectangle / Ellipse | Solid / dashed / dotted stroke |
| Line / Arrow | Solid / dashed / dotted, angle-snap with Shift |
| Freehand pen | Smooth cardinal spline |
| Freehand arrow | |
| Text | Outline, background variants |
| Step numbers | Auto-increments, drag to add leader line |
| Speech balloon | Click-through text input |
| Highlight | Defaults to fluorescent yellow, adjustable opacity |
| Blur (Gaussian) | Live preview, expanded-crop for edge accuracy |
| Pixelate | Live preview |
| Blackout | |
| Spotlight | Dark overlay with circular reveal |
| Magnify / Loupe | Circular magnifier with configurable scale |
| Emoji / Sticker | |
| Mouse cursor stamp | |
| Image insert | |
| Ruler | With scale readout |
| Crop | Non-destructive selection crop |
| Eraser | Smart: trims pen strokes point-by-point |
| Select / Move | Rotate, resize, multi-select with Shift |

### After Capture

| Action | Status |
|---|:---:|
| Copy to clipboard | ✅ |
| Save to file (configurable path + filename tokens) | ✅ |
| Desktop notification with thumbnail | ✅ |
| OCR — extract text via Vision framework | ✅ |
| Pin to screen (floating image overlay) | ✅ |
| Scan QR code / barcode in the capture | ✅ |
| Open in viewer | ✅ |
| Reveal in Finder | ✅ |
| Copy file path | ✅ |

### Uploads

| Destination | Status |
|---|:---:|
| Imgur | ✅ |
| Amazon S3 / Backblaze B2 / Cloudflare R2 | ✅ |
| SFTP | ✅ |
| Custom HTTP uploader (JSON-defined) | ✅ |
| **ShareX `.sxcu` custom uploader import** | ✅ |
| URL shortener (is.gd · v.gd · TinyURL · custom) | ✅ |
| Google Drive / Dropbox | 🔜 |

Any `.sxcu` file written for ShareX — your own, or one from your host's docs —
imports unchanged in **Settings → Pipeline → Custom Destinations**, including the
`{json:…}` / `{header:…}` / `{response}` response templates, extra form arguments,
query parameters, headers, and the thumbnail and deletion links.

### Upload anything

| Feature | Status |
|---|:---:|
| Upload a file from disk (`Upload → Upload File…`) | ✅ |
| Upload whatever is on the clipboard (image, file, text) | ✅ |
| Floating drop zone — drag anything onto it to upload | ✅ |
| Link history: copy link, open link, open deletion link | ✅ |
| Uploads panel — progress, cancel, retry (no modal alerts) | ✅ |
| Menu bar icon reflects upload / failure state | ✅ |
| Link format: plain URL · HTML · Markdown · BBCode | ✅ |

### Recording

| Feature | Notes |
|---|---|
| MP4 (H.264) | Configurable FPS (default 30), full Retina resolution up to 4096 px |
| Animated GIF | Auto-downscale to 1280 px, 30 s cap |
| Menu bar timer | Live elapsed time, stop from menu bar |
| After recording | Copy path · Notification · Reveal in Finder |

### Utilities

| Tool | Status |
|---|:---:|
| Screen color picker (loupe + HEX copy) | ✅ |
| QR code — generate from text, scan from a screen region | ✅ |
| Shortcuts / App Intents actions (7) | ✅ |
| System Services (upload · pin · OCR from any app) | ✅ |
| Share sheet (AirDrop · Messages · Mail · Notes) | ✅ |
| Searchable capture history (filename, link, destination, text) | ✅ |
| Spotlight-indexed captures, including their OCR text | ✅ |
| Clipboard history (⌘⇧V, configurable size) | ✅ |
| Clipboard entry → upload · pin · OCR · save · open link | ✅ |
| OCR result panel | ✅ |
| Workflow profiles (hotkey → capture mode → upload) | ✅ |
| Customizable global hotkeys | ✅ |
| Launch at login (SMAppService) | ✅ |
| SFTP / S3 Test Connection | ✅ |

---

## Shortcuts & automation

Reticle ships **App Intents**, so every capture is scriptable from Shortcuts, Spotlight, Siri, the `shortcuts` CLI, Raycast, Alfred, Keyboard Maestro — anything that can run a Shortcut. This is the part ShareX cannot do on macOS.

| Action | Returns |
|---|---|
| **Capture Screenshot** — region · window · full screen · last region | the image (PNG) |
| **Capture and Upload** | the public link |
| **Upload File** — hand it any file | the public link |
| **Get Last Upload Link** | the most recent link |
| **Scan QR Code** — pick an area, read the code | the decoded text |
| **Start / Stop Screen Recording** | the video file |

```bash
# Capture a region, upload it, print the link
shortcuts run "Capture and Upload"
```

Siri phrases are registered too — *"Take a screenshot with Reticle"*, *"Scan a QR code with Reticle"*.

### Services menu

Reticle registers three system services, so anything selected in another app can
go through it without a window or a drag — right-click → **Services**:

| Service | Works on |
|---|---|
| **Upload with Reticle** | files · images · text |
| **Pin to Screen with Reticle** | files · images |
| **Extract Text with Reticle** | files · images |

> Services appear once macOS has seen the app — move it to `/Applications` and launch
> it once. If the menu is stale, run `/System/Library/CoreServices/pbs -flush`.

Captures can go the other way too: **Share…** on the capture notification, in the
history panel and on a pinned image opens the system share sheet (AirDrop,
Messages, Mail, Notes), sharing either the file or the uploaded link.

### Spotlight

Every capture is published to Spotlight, **with the text inside it**. Search `⌘Space`
for a phrase you remember seeing in a screenshot — an error message, an order
number, a name — and the capture comes back; opening the result opens the file.

The indexed text is read from the *finished* capture, after static masks and PII
redaction, so anything Reticle hides never reaches the index. Both the index and
the text can be turned off in **Settings → General → Spotlight**, and turning the
index off withdraws the captures already published.

> **Building it yourself:** Shortcuts only sees these actions when the `.app` carries the
> `Metadata.appintents` bundle, which `swift build` does not produce. Build the app with
> `scripts/package-app.sh` (CI uses the same script) rather than assembling the bundle by hand.

---

## Why Reticle?

### vs. the competition

| | Reticle | CleanShot X | Shottr | Snagit | Flameshot |
|---|:---:|:---:|:---:|:---:|:---:|
| **Price** | **Free** | $29 one-time | Free | $62/year | Free |
| **Open source** | ✅ | ❌ | ❌ | ❌ | ✅ |
| ShareX-style annotation | ✅ | ❌ | ❌ | partial | ❌ |
| Sticky tool mode | ✅ | ❌ | ❌ | ✅ | ✅ |
| Live blur / pixelate preview | ✅ | ✅ | ✅ | ✅ | ✅ |
| Line style (solid/dashed/dotted) | ✅ | ❌ | ❌ | ✅ | ❌ |
| Scrolling screenshot | ✅ | ✅ | ❌ | ✅ | ❌ |
| Window picker (click-to-capture) | ✅ | ✅ | ✅ | ✅ | ❌ |
| Color picker | ✅ | ✅ | ✅ | ✅ | ❌ |
| Clipboard history | ✅ | ✅ | ❌ | ❌ | ❌ |
| OCR | ✅ | ✅ | ✅ | ✅ | ❌ |
| Pin to screen | ✅ | ✅ | ❌ | ❌ | ❌ |
| Cloud uploads | ✅ | ✅ | ❌ | ✅ | ❌ |
| Workflow automation | ✅ | partial | ❌ | ✅ | ❌ |
| Screen recording (MP4/GIF) | ✅ | ✅ | ❌ | ✅ | ❌ |
| Pixel-perfect capture | ✅ | ✅ | ✅ | ✅ | ✅ |
| Display P3 color space preserved | ✅ | ✅ | ❓ | ❓ | ❌ |
| **Static Mask (auto-redact regions)** | ✅ | ❌ | ❌ | ❌ | ❌ |
| **Vision PII auto-detection** | ✅ | ❌ | ❌ | ❌ | ❌ |

### Reticle vs. ShareX

ShareX is the undisputed best screenshot tool — on Windows. Reticle aims for **feature parity on macOS**, built natively with SwiftUI + AppKit + ScreenCaptureKit rather than a port.

| | Reticle | ShareX (Windows) |
|---|:---:|:---:|
| Native macOS (SwiftUI / AppKit) | ✅ | — |
| Freeze-screen annotation overlay | ✅ | ✅ |
| Instant drag-or-click capture | ✅ | ✅ |
| Annotation toolbar (21 tools) | ✅ | ✅ |
| Workflow / after-capture pipeline | ✅ | ✅ |
| Cloud upload destinations | ✅ | ✅ |
| `.sxcu` custom uploader files | ✅ | ✅ |
| URL shorteners | ✅ | ✅ |
| Upload file / clipboard / drop zone | ✅ | ✅ |
| Upload history with deletion links | ✅ | ✅ |
| QR code generate / scan | ✅ | ✅ |
| Shortcuts · Spotlight · Siri automation | ✅ | — |
| Captures searchable by the text inside them | ✅ | ❌ |
| System Services / share sheet integration | ✅ | — |
| Screen recording (MP4 / GIF) | ✅ | ✅ |

---

## Coming Soon

- **Notarized DMG** — no more `xattr` bypass on first launch
- **Google Drive / Dropbox** destinations

---

## Requirements

- macOS 13 Ventura or later
- Apple Silicon or Intel

## Installation

### Homebrew (recommended)

```bash
brew tap croc100/reticle
brew install --cask reticle
```

> **First launch:** Reticle is not yet notarized, so macOS blocks it once. Run this, or
> [allow it in System Settings](#first-launch):
> ```bash
> xattr -dr com.apple.quarantine /Applications/Reticle.app
> ```

### Download DMG (recommended)

Grab the latest `Reticle-x.x.x.dmg` from [Releases](https://github.com/croc100/Reticle/releases).

#### First launch

Reticle is not yet notarized, so macOS blocks it the first time. Either run this once:

```bash
xattr -dr com.apple.quarantine /Applications/Reticle.app
```

or allow it by hand:

- **macOS 15 and later:** open Reticle, close the warning with **Done**, then go to System Settings →
  Privacy & Security, scroll down and click **Open Anyway**. Right-click → Open no longer works there.
- **macOS 13 and 14:** right-click Reticle → **Open** → **Open**.

### Build from source

```bash
git clone https://github.com/croc100/Reticle.git
cd Reticle
scripts/package-app.sh          # → build/Reticle.app, with Shortcuts actions
scripts/sign-app.sh build/Reticle.app
# Or open Package.swift in Xcode → select ReticleApp scheme → Run
```

`swift build -c release` alone produces a bare executable without the App Intents
metadata, so the Shortcuts actions will not appear.

To keep permissions from one build to the next, run `scripts/make-signing-cert.sh --local-only` once.

Grant **Screen Recording** permission on first launch.  
Grant **Accessibility** permission for scroll capture and hotkey recording.

---

## Keyboard Shortcuts

### Global (works from any app)

| Key | Action |
|---|---|
| `⌘⇧2` | **Reticle Region Capture** — freeze + annotate |
| `⌘⇧3` | macOS full-screen (system default, untouched) |
| `⌘⇧4` | macOS region (system default, untouched) |

### In the annotation overlay

| Key | Action |
|---|---|
| Drag or click window | Instant capture (ShareX-style) |
| `?` | Show the keyboard cheat sheet |
| `V` `R` `E` `L` `A` `T` `P` `H` `B` `X` … | Switch tool without leaving the drag |
| `⌘Z` / `⇧⌘Z` | Undo / redo |
| `⌘C` | Finish — clipboard only |
| `⌘S` | Finish — save to file only |
| `Delete` / `Backspace` | Delete selected annotation |
| `Return` / `Enter` | Finalize and capture |
| `Escape` | Cancel |
| `Shift` + drag | Constrain to square / 45° angle |

Press `?` in the overlay for the full list — every tool has a single-key shortcut.

---

## Architecture

```
ReticleApp          — Menu bar app, hotkey wiring, capture coordinator
├── ReticleCapture  — ScreenCaptureKit wrapper (region / window / full-screen / scroll)
├── ReticleOverlay  — Full-screen freeze overlay + annotation toolbar (SwiftUI + AppKit)
├── ReticleEffects  — CoreImage blur / pixelate / mask rendering
├── ReticlePipeline — Capture → AfterCapture → Output → AfterOutput task chain
├── ReticleRecorder — Screen recording: SCStream → MP4 (AVAssetWriter) / GIF (ImageIO)
├── ReticleNaming   — Filename token parser (%year%, %counter%, %app%, …)
├── ReticleVision   — Vision framework OCR + PII detector
├── ReticleWorkflow — Hotkey → workflow profile binding
├── ReticleUploaders— Upload adapters (Imgur, S3, SFTP, ShareX .sxcu, shorteners)
└── ReticleCore     — Shared models, protocols, Defaults keys
```

---

## Sponsoring

Reticle is free forever. If it saves you time, consider [sponsoring](https://croc100.github.io/Reticle/sponsor/) — it helps fund the Apple Developer ID needed for notarized releases.

## Contributing

Contributions are welcome! Open an issue or PR on GitHub.

For bug reports and feature requests, use the [issue tracker](https://github.com/croc100/Reticle/issues).

## License

**[Apache License 2.0 with the Commons Clause](LICENSE)** — source available, not OSI-approved open source.

GitHub's license detector cannot match this combination, so the sidebar shows **"Other"**. The actual terms are:

| | |
|---|---|
| ✅ **Allowed** | Use Reticle for anything, personal or at work. Read, fork, modify and self-build the source. Redistribute modified or unmodified copies, free of charge, with attribution and this license attached. |
| ❌ **Not allowed** | Selling the software, or selling a product/service whose value derives substantially from it — including paid hosting, support or consulting offered *for Reticle itself*. |

The Commons Clause restricts **selling**, nothing else. Everything the Apache 2.0 license grants — use, modification, distribution, patent grant — still applies.

Need a commercial license? [Open an issue](https://github.com/croc100/Reticle/issues) or contact the author.

© 2026 croc100
