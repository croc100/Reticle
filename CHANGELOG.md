# Changelog

All notable changes to Reticle are documented here.

---

## [Unreleased]

### Uploads — ShareX parity
- **ShareX `.sxcu` custom uploader import** — destinations written for ShareX work
  unchanged, including `{json:…}` / `{header:…}` / `{response}` response templates,
  the legacy `$json:…$` syntax, extra form arguments, query parameters, headers,
  and multipart / binary / form-urlencoded / bodyless request bodies
- Several named custom destinations, selectable in Settings → Pipeline
- Thumbnail and **deletion links** are captured from the response
- **URL shorteners** — is.gd, v.gd, TinyURL, or any custom HTTP shortener, as an
  after-upload step; a failed shortener never loses the working link
- **Upload anything** — `Upload File…`, `Upload from Clipboard` (image, file or
  text), and a floating **drop zone** that uploads whatever is dropped on it
- Capture history records the uploaded link, destination and deletion link, with
  search and copy / open / re-upload actions

### System integration
- **Services menu** — Upload with Reticle (files · images · text), Pin to Screen
  with Reticle, and Extract Text with Reticle, so a selection in any app can go
  through Reticle with no window and no drag
- **Share sheet** — Share… on the capture notification, in the capture history
  and on a pinned image, sharing either the file or the uploaded link
- Pinned images gained a context menu: share, copy, upload, close

### Search
- **Spotlight indexing** — captures are published to the system index with their
  thumbnail, dimensions, upload link and the **text read out of the image**, so a
  phrase remembered from a screenshot finds it from `⌘Space`. Opening a result
  opens the capture; when it was never saved, the history panel opens instead
- The text is read from the finished capture, after static masks and PII
  redaction, so redacted content is never indexed
- One OCR pass now serves the result panel and the index together
- In-app history search covers the recognised text as well
- Both switches live in Settings → General → Spotlight; turning indexing off
  withdraws everything already published

### Automation (macOS-only leverage)
- **Shortcuts actions via App Intents** — Capture Screenshot, Capture and Upload,
  Upload File, Get Last Upload Link, Scan QR Code, Start / Stop Screen Recording.
  Usable from Shortcuts, Spotlight, Siri and the `shortcuts` CLI, with Siri
  phrases registered through `AppShortcutsProvider`
- `scripts/package-app.sh` builds the `.app` with the `Metadata.appintents`
  bundle that Shortcuts reads — `swift build` alone does not produce it, so the
  actions would otherwise ship invisible. CI builds and verifies it
- Capture and upload now have awaitable entry points, so an action can hand the
  resulting file or link to the next Shortcuts step

### Usability
- **Uploads panel** — every upload now has a row with live progress, cancel and
  retry; the menu bar icon shows uploading / failed state and the Upload menu
  carries the in-flight count. Modal alerts on upload failure are gone: problems
  land in the panel and in a notification instead
- Real byte-level **upload progress** for Imgur, S3 and custom HTTP destinations
  (SFTP reports no progress and stays indeterminate)
- **Single-key tool shortcuts** in the capture overlay and the editor, plus a
  cheat sheet on `?`
- **Redo** (`⇧⌘Z`) in both the overlay and the editor
- `⌘C` / `⌘S` in the overlay finish straight to the clipboard or to a file,
  overriding the configured destinations for that one capture
- Clipboard history: configurable size, an on/off switch, and per-entry actions
  — upload, pin to screen, OCR, save as PNG, open link, delete

### Utilities
- **QR code** — generate from text or the clipboard, scan a screen region, or
  decode codes in every capture via the new "Scan QR / barcode" pipeline task

### Internal
- Uploaders are file-oriented (`UploadPayload` → `UploadResult`) instead of
  image-only, so captures, recordings, clipboard contents and arbitrary files
  share one path
- All upload handling moved out of `CaptureCoordinator` into `UploadService`

### Region capture — ShareX parity
- New **Region Capture** settings tab, laid out like ShareX's: background dim, screen-wide crosshair,
  magnifier (round/square, pixel count, pixel size), info readout, window detection, animated border,
  and a "Reset to ShareX defaults" button.
- Defaults now follow ShareX: ~10% dim, no screen-wide crosshair, round 15×15 loupe at 10 pt per pixel.
- Animated dashed ("marching ants") border on the selection and on the hovered window.
- Arrow keys move the cursor by one pixel (⇧ for ten) while picking a region.
- Right-click while dragging drops the selection in progress; right-click otherwise cancels.

### Fixes
- Screenshots on Retina displays were captured at half resolution (SCK was asked for points, not pixels).
- Window detection compared Quartz and AppKit coordinates, so hovering picked the window mirrored
  across the middle of the screen and click-to-capture grabbed the wrong area.
- Overlays on a second display were placed with Quartz frames and only received mouse moves when
  key: no loupe, crosshair or window highlight there, and the first click was swallowed.
- Pressing the capture hotkey while the overlay was open stacked a second overlay and left the
  first one stuck on screen. Further presses are now ignored until the capture finishes.
- A missing Screen Recording permission now shows what to turn on and offers to relaunch,
  instead of a generic "Capture failed".
- "Open System Settings" now asks macOS for Screen Recording access first, so Reticle is in the
  list to turn on. Onboarding offers a relaunch and continues where it left off, and no longer
  triggers the system dialog before the permission page. The same page replaces the permission
  alerts, which kept macOS from quitting and reopening Reticle.

### Security

- The S3 secret access key and the SFTP password are now stored in the login keychain instead of plaintext preferences. Existing values are moved on first launch and removed from preferences.
- Clipboard history no longer records items that password managers mark as concealed or transient (nspasteboard.org markers, including 1Password's).
- Custom uploader configs (`.sxcu`, which carry API keys in headers, arguments or the URL) and the manual Custom HTTP headers are now kept in the login keychain too, and moved there on first launch.
- SFTP uploads work with the tools macOS ships. They ran the system curl, which is built without SFTP support, so every upload failed; Reticle now uses the system `sftp` (OpenSSH), which also honours `~/.ssh/config` and ssh-agent and accepts passphrase-protected keys.
- SFTP uploads verify the server's host key: the server must be in `~/.ssh/known_hosts`, or its SHA256 fingerprint can be pinned in Settings → Pipeline. **Existing setups whose server is not in known_hosts will need one of the two.**

---

## [0.1.0] — 2026-06-01

First public alpha release.

### Capture
- Region capture with freeze overlay — drag or click a window to capture instantly (ShareX-style)
- Full-screen capture (main display or per-monitor)
- Window picker — click any window to capture it
- Scrolling screenshot via Accessibility + CGEvent scroll
- Last region repeat
- User-saved named regions
- Auto capture on interval timer
- Capture delay with countdown overlay
- Default global shortcut: **⌘⇧2** (sits next to macOS built-ins ⌘⇧3/4)

### Annotation (21 tools)
Rectangle · Ellipse · Line · Arrow · Freehand pen · Freehand arrow · Text ·
Step numbers · Speech balloon · Highlight · Blur · Pixelate · Blackout ·
Spotlight · Magnify · Emoji · Cursor stamp · Image insert · Ruler · Crop · Eraser · Select/Move

All tools are **sticky** — stay active until you switch.  
Blur and Pixelate show a live preview.

### After Capture
- Copy to clipboard
- Save to file with filename token patterns (`%year%`, `%counter%`, `%app%`, …)
- Desktop notification with thumbnail
- OCR via Vision framework
- Pin to screen (floating overlay)
- Reveal in Finder · Copy file path · Open in Preview

### Upload Destinations
- Imgur (anonymous upload)
- Amazon S3 / Backblaze B2 / Cloudflare R2
- SFTP
- Custom HTTP endpoint (configurable method, field, headers, response path)

### Screen Recording _(new in 0.1.0)_
- MP4 (H.264, configurable FPS, 8 Mbps)
- Animated GIF (auto-downscale to 1280 px, 30 s cap, loops forever)
- Menu bar timer — live elapsed time while recording
- Auto-stop when GIF frame limit is reached

### Utilities
- Screen color picker with loupe and HEX copy
- Clipboard history (⌘⇧V, last 30 items)
- Workflow profiles — bind one hotkey to a full capture → output chain
- Customisable global hotkeys for all capture modes

### Distribution
- Available via **Homebrew**: `brew tap croc100/reticle && brew install --cask reticle`
- Ad-hoc signed DMG attached to this release
- Apache 2.0 licence — free to use, modify, and distribute

### Known limitations
- App is not notarised — first launch requires right-click → Open (or `xattr -dr com.apple.quarantine /Applications/Reticle.app`)
- Screen recording is in early state — multi-monitor region recording may produce unexpected crops
- No auto-update yet (Sparkle planned for v1.0)
- Google Drive / Dropbox upload not yet implemented

---

_Older entries will appear here as new versions are released._
