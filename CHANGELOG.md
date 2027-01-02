# Changelog

All notable changes to Reticle are documented here.

<!-- This file and site/src/pages/changelog.astro must list the same versions,
     and the newest one has to match CFBundleShortVersionString in
     App/Info.plist. scripts/check_versions.py enforces both in CI. -->

---

## [Unreleased]

### Improved
- **Captures no longer hold up the app to prepare an upload that is not wanted.** Every capture was
  encoded a second time for uploading, even with no upload turned on.
- **Saving a GIF no longer freezes the app.** The menu bar shows that it is being saved.
- **Scroll captures of long pages use much less memory.**

## [0.6.2] — 2027-01-02

### Fixed
- **Captures keep full color.** Color bled a few pixels across sharp edges, which softened small
  colored text and thin lines.

## [0.6.1] — 2027-01-02

**Update if you use static masks or Pixelate.** In 0.6.0 both could leave part of what they were
meant to hide readable. Captures already shared are worth a second look.

### Fixed
- **Updates keep Screen Recording and Accessibility access.** Every release had a different
  signature, so macOS took each one for a new app. From this version on they share one. Updating
  from 0.6.0 or earlier still asks one last time, and Reticle now clears the old entry that stayed
  turned on in System Settings without working.
- **Static masks land where they were set** in region, window and second-display captures, and
  blur and pixelate masks are made from the content under them instead of its mirror image.
- **Pixelated areas are solid to their edges.** The blocks at the edge could come out see-through
  and leave a strip of the original readable, in static masks and in the Pixelate tool.
- **`brew uninstall --zap` removes Reticle's settings**; it looked for them under the wrong name.

## [0.6.0] — 2026-12-30

**0.5.0 stops at launch on every Mac, so it cannot update itself.** Download this version, or run
`brew upgrade --cask reticle`.

Known problem: static masks are placed correctly only in captures that start at the top left of the
main display. Check region and window captures before sharing them.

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

### Hotkeys and recording
- Twelve more actions can be given a hotkey, among them recording, scroll capture,
  text capture and the color picker; Settings warns when one is used twice
- Workflows can also capture the active window, all screens, the last region or a
  scrolling window
- **Pinned images** have no frame, appear where they were captured, zoom with the
  scroll wheel, fade with ⌥-scroll and close with a double-click or Esc
- **Capture Text** — pick a region and its text is copied
- Recording options in Settings → Output: **GIF**, frames per second, sound from the
  **system or the microphone** (macOS 15)
  and upload when finished. Recordings appear in the capture history

- Pointing at a window picks that window; an invisible one of the system could be picked
  instead, and the whole screen was captured
- **Window and scroll captures no longer time out** on a window where nothing moves (macOS 14
  and later)
- A dashed border shows the area being recorded; it is not in the recording
- Quitting while recording keeps the recording. It used to leave a file that did not play
- **Scroll capture reaches the end of long pages.** It gave up after 60 small steps; it now
  takes larger ones, up to 60,000 pixels, and Esc stops it early and keeps what it has
- ⌘⇧V opens the clipboard history again, in a window large enough to read

### Annotating
- Tool options have a row of their own; they used to push Done off the toolbar
- Common colors are one click away, and the color and image pickers open in front of
  the capture instead of behind it
- Editing a small image no longer cuts off the toolbar, which sits above the window
- Handles of a rotated annotation follow the drawing instead of its mirror image
- **Blur and pixelate are as strong in the saved file as on screen.** They were weaker
  there, and a blur touching the edge of an image let text show through; blurred static
  masks had the second problem too
- Text still being typed is kept when you press Done

### Packaging

- The packaged app finds its update framework. Without this it stopped at launch
- One download for Apple silicon and Intel

### Tools
- **Watched folders** — new files in a folder are uploaded once they are completely
  written, set up in Settings → General
- **Combine Images**, **Split Image**, and **Cut Out** to take rows or columns out
- **Beautify Image** — padding, round corners, shadow and a backdrop, also as an
  after-capture step
- **Convert Video** to H.264, HEVC or GIF, and **Video Thumbnails** as one sheet
- **File Checksum** — CRC-32, MD5, SHA-1, SHA-256 and SHA-512, with a field to compare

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

### Screen recording
- **Record Region…** — pick an area with the same overlay as a capture
- Recordings are made at the display's real pixel size, so they are sharp on Retina
- "Record Screen" records the screen the pointer is on
- Fixed: only the first recording after launch worked
- Fixed: a GIF that reached the 30-second limit was left running in the menu bar
- Fixed: pauses in a GIF played back in an instant, and long GIFs used gigabytes of memory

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
- Hotkeys can be removed (Delete) and recording one can be cancelled (Esc). Plain letters are
  refused, because a global hotkey would stop them from typing, and ⌘A-style shortcuts work.
- Region captures, blur, pixelate, magnify and the loupe took their pixels from the vertical mirror image of the selected area.
- A rotated blackout covered a different area in the saved image than on screen.
- Undo takes back moving, resizing and rotating an annotation, and clicking without dragging no longer adds an invisible one.
- Settings… in the menu bar did not open on macOS 14 and later.
- Scroll capture brings the chosen window to the front first; a covered window used to scroll the one on top of it.
- The S3 connection test no longer says "Connected" when access was denied.
- A recording lasts until it is stopped, even when nothing moved at the end.
- The countdown, the previous capture's preview and the drop zone no longer appear in captures.
- The default shutter sound plays; it was silent.
- Printing fits the capture on one page.
- Shortcuts receives JPEG, TIFF and WebP captures as what they are, not as PNG.
- A failed text or QR recognition no longer quits the app.
- Cancelling an upload is no longer reported as a failed one.
- Editing a finished capture no longer adds the border and watermark a second time, and ⌘C / ⌘S work in the editor.
- The filename pattern in Settings was ignored, and `%counter%` was always 1.
- Two captures in the same second no longer overwrite each other.
- Closing the image editor or the scroll capture window list blocked every capture until relaunch.
- Automatic redaction no longer hides ordinary numbers such as years, ports and versions.
- WebP is only offered where macOS can write it; elsewhere it produced a mislabelled PNG or an error.
- Pinned images appear at their original size, and previews of long captures fit the screen.
- Clicking the preview of an unsaved capture opens it in the editor instead of doing nothing.
- The color picker uses the system eyedropper: Escape cancels it, and picking no longer clicks what is underneath.
- A Shortcut that runs during a capture no longer leaves an overlay stuck on screen.
- Two SFTP uploads in the same second no longer overwrite each other.
- Deleting a workflow while editing one could crash Settings.
- A history file that cannot be read is kept aside instead of being overwritten by the next capture.
- ⌘⇧V goes back to other apps when clipboard history is turned off.
- Captures saved as JPEG were uploaded as PNG data under a `.jpg` name.
- Auto Capture showed as on after a relaunch without running.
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

### Capture
- **Capture Active Window**, **Capture Current Screen** (the one the pointer is on) and
  **Capture All Screens**
- S3 uploads work with Cloudflare R2, Backblaze B2, Wasabi, DigitalOcean Spaces and MinIO
- Scroll capture handles sticky headers and footers, and no longer mirrors each strip
- The overlay opens faster, most noticeably with several displays
- Captures are copied as PNG as well as TIFF, so Slack, Figma and web apps can paste them
- Clipboard history keeps compressed images, not full bitmaps

### Added
- Vision PII settings UI — per-pattern toggles, redaction style, and blur /
  pixelate strength sliders for automatic PII redaction
- The Homebrew cask is published from CI on every tagged release

### Fixed — uploads
- S3 uploads signed the percent-decoded object path while sending the encoded
  one, so any key prefix containing a space or another reserved character was
  rejected by AWS. Several force unwraps on values typed into Settings could
  also crash the app rather than report the mistake

### Changed
- Licence: Apache 2.0 → Apache 2.0 with the Commons Clause. The source stays
  available and free to use; selling the software is reserved to the author

### Tooling
- CodeQL scanning for Swift and the site runs on every pull request
- Site dependencies updated (Astro 4 → 7, Tailwind 3 → 4), clearing 58
  advisories, one of them critical

---

## [0.5.0] — 2026-06-03

### Added
- Sparkle auto-update — EdDSA-signed appcast feed, "Check for Updates…" in the
  menu bar, and a CI step that signs and publishes on every tagged release
- Static Mask — register fixed screen regions, app bundle IDs or window-title
  substrings to blur, pixelate or black out permanently on every capture
- Masks tab in Settings — per-rule enable/disable, three styles (blur /
  pixelate / solid fill) and live sliders

---

## [0.4.0] — 2026-06-03

### Added
- Launch at login — Settings → General toggle (SMAppService, macOS 13+)
- Test Connection for SFTP — verifies host, credentials and remote path with
  curl before any upload
- Test Connection for S3 — sends a signed HEAD request to the bucket to check
  credentials and connectivity

### Fixed
- SFTP: the temporary `.netrc` is created with `0o600` atomically, closing the
  brief window in which it was world-readable between write and chmod

---

## [0.3.0] — 2026-06-03

### Added
- Magnifier HUD — pixel colour swatch with live HEX (#RRGGBB) readout
- Region selector shows 8 circular handles (corners plus edge midpoints)
- Annotation handles are white circles with a blue stroke; hover adds a glow ring
- Rotation handle redrawn as a white circle with blue stroke and dashed stem
- Speech-balloon tail direction picker — four directions
- Spotlight opacity slider in the toolbar (was hard-coded at 62%)
- Line-style picker drawn as Canvas strokes — solid, dashed, dotted, replacing
  the Unicode glyphs
- Text fields use a dark frosted pill backdrop with a white border, with the
  accessibility focus ring restored
- Size label shows pixel dimensions and origin coordinates in one pill

### Changed
- Rotation handle colour: system orange → white/blue, matching the resize handles
- `drawSpotlightOverlay` honours `vm.spotlightOpacity` rather than a constant

---

## [0.2.0] — 2026-06-03

### Added
- Screen recording — MP4 (H.264, configurable FPS, 8 Mbps) and animated GIF
  (auto-downscale to 1280 px, 30 s cap, loops forever) via SCStream and
  AVAssetWriter, with a live menu-bar timer and auto-stop at the GIF frame cap
- First-launch onboarding flow
- App icon and site logo
- Available via **Homebrew**: `brew tap croc100/reticle && brew install --cask reticle`

### Fixed
- Crash in `Capturer` when the task group was exhausted — `guard let` replaces a
  force unwrap
- Crash with no attached screen — `NSScreen.screens[0]` → `.first` with a guard
- Crashes on nil URLs in `AppDelegate`, `OnboardingView` and `CaptureCoordinator`
- Data race in `ScreenRecorder` — an `NSLock` now guards every
  `nonisolated(unsafe)` encoder access
- `AVAssetWriter` crash on 1-pixel capture rects after `&~1` dimension masking
- Silent data clobber when two workflow tasks ran at once — the destination
  override is passed as a parameter instead of shared state
- Directory-creation failures were dropped silently; they are logged now
- OCR errors are shown in the result panel instead of an empty string

### Changed
- Licence: AGPL v3 → Apache 2.0

### Known limitations
- Screen recording is early — multi-monitor region recording may produce
  unexpected crops

---

## [0.1.0-alpha] — 2026-05-30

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

### Utilities
- Screen color picker with loupe and HEX copy
- Clipboard history (⌘⇧V, last 30 items)
- Workflow profiles — bind one hotkey to a full capture → output chain
- Customisable global hotkeys for all capture modes

### Distribution
- Ad-hoc signed DMG attached to this release
- AGPL v3 licence (Apache 2.0 from 0.2.0; Commons Clause added after 0.5.0)

### Known limitations
- App is not notarised — first launch requires right-click → Open (or `xattr -dr com.apple.quarantine /Applications/Reticle.app`)
- No auto-update yet (shipped later, in 0.5.0)
- Google Drive / Dropbox upload not yet implemented
