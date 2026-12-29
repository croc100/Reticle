# Pending work

Refreshed 2026-12-29, after the PR backlog landed (#28) together with the site dependency fixes
(#29), recording (#30) and hotkey fixes (#31). **When PR #1 is rebased, drop its copy of this
file and keep this one.**

**Read this first:** CI covers `swift build`, `swift test` and SwiftLint. It cannot launch the
app, so ScreenCaptureKit, the overlay, permission prompts and anything touching a window server
are unverified by definition. The working machine is Windows with no Swift toolchain, so GitHub
Actions is the only compiler — the repo is public, so runners are free.

---

## 1. Check on a Mac before the next release

Everything here compiles and its pure logic is tested, but nobody has seen it run. **Do not tag
a release until the first group passes** — a tag publishes to every user through Sparkle and
Homebrew.

### Landed on `main`, not yet seen running

- [ ] **Region capture on two displays.** Backgrounds are now captured concurrently.
- [ ] **Overlay dimming.** Selection and hovered window stay undimmed; blur and pixelate
  annotations still render and follow a drag.
- [ ] **Capture Current Screen / Active Window / All Screens**, including a display placed left of
  or above the main one.
- [ ] **Paste into Slack, Figma, Pages and Preview.** The clipboard now offers PNG, and TIFF on
  request.
- [ ] **Clipboard history.** Copy back, upload, pin, OCR and save an image entry.
- [ ] **Scroll capture** on a page with a sticky header and footer.
- [ ] **Recording.** Record twice in a row; record a region on a Retina and on a second display;
  let a GIF run past 30 s; record a screen where nothing moves and check the length.
- [ ] **Hotkeys.** Record, clear with Delete, cancel with Esc, assign ⌘⌥A.
- [ ] **S3-compatible upload** to one non-Amazon service.
- [ ] **History survives** quitting straight after a capture.

### PR #1 — static masks

[PR #1](https://github.com/croc100/Reticle/pull/1) is a deliberate draft. Eighty-seven tests
pass in CI, but the fixes move where mask pixels land on screen and no headless test can
confirm that. Draft status is the signal that these checks are still owed, not that the code
is unfinished.

- [ ] **Static mask placement.** Draw a mask over a known region, then capture full-screen,
  region, window, and on a secondary display. The mask must land on the same content every
  time. Most likely to still be subtly wrong, because each capture path supplies
  `sourceRect.origin` separately.
- [ ] **Blur and pixelate content.** Mask recognisable content near the top of the screen.
  The masked area must be a blurred version of *what was under it*, not of the mirrored
  position lower down. Solid fill was never affected, so it proves nothing here.
- [ ] **Multi-monitor with a negative origin** — a display placed left of or above the main
  one. The offset arithmetic is signed and untested against that.
- [ ] **PII redaction on real text.** Capture an email address and a phone number with
  `autoRedactPII` on. Both must be covered, and lines holding only ordinary numbers (a year,
  a port, a version) must now be left alone.
- [ ] **Retina vs non-Retina.** `scaleFactor` conversion is unit-tested only against
  synthetic values. One capture on a 1× external display.

---

## 2. Decisions

1. **Notarization.** The first thing a new user meets is a "damaged app" warning, and the README
   asks for `xattr -dr com.apple.quarantine`. This is the biggest thing between Reticle and
   ShareX's download-and-run, and it needs a paid Apple Developer ID.
2. **Version number.** Once §1 passes: 0.6.0, or 1.0 if notarization lands too.

---

## 3. Feel

- **Settings has eight tabs and `App/SettingsView.swift` is over 1,700 lines.** The defaults work
  untouched (copy, save, notify), so this is about finding things, not about first use. Merging
  Regions and Masks is the obvious first step. Best done on a Mac, where it can be seen.
- **First run is three pages and one permission**, with a relaunch macOS requires. Accessibility
  is only requested by scroll capture. Nothing obvious to cut.

---

## 4. Debt — real but not urgent

- **`App/` is absent from `.swiftlint.yml`'s `included` list.** Adding it will surface a backlog;
  do it deliberately.
- **`ReticleOverlay` is barely tested** (only its shortcut table) and is the largest module.
- `Sources/ReticleOverlay/OverlayView.swift` and `Editor/Annotation.swift` are excluded from
  SwiftLint.
- The site overrides css-select, css-what and domutils because svgo pins vulnerable versions.
  Drop the overrides once svgo updates.

- **`site/` docs describe 0.5.0.** They deploy as soon as they reach `main`, so add the new
  captures, region recording and hotkey rules together with the release, not before.

---

## 5. Roadmap, not started

| Item | Notes |
|---|---|
| **Notarized DMG** | See §2. |
| **Google Drive / Dropbox** | Needs OAuth and refresh-token storage in the keychain. |

---

## Where things live

Prose documentation is in `site/src/pages/docs`, not here — `docs/` holds only this file and
`assets/`. Worth knowing before concluding there are no docs.
