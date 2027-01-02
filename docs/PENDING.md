# Pending work

Refreshed 2026-12-30, after #38 and the tools, hotkeys and recording work in #39. **When PR #1 is
rebased, drop its copy of this file and keep this one.**

**Read this first:** the working machine is Windows with no Swift toolchain, so GitHub Actions is
the only compiler. It can also run the app: the `Smoke test` workflow, started by hand, builds Reticle.app on a
GitHub Mac, grants it screen recording, drives it with real mouse and key events, and keeps the
screenshots as an artifact. That Mac has one 1× display and no sound input, so Retina, several
displays and recordings with sound still need a real one.

---

## 1. What the 0.6.0 release rests on

**0.5.0 does not start on any Mac.** Its DMG has no `Sparkle.framework` and the executable has no
path to one, so macOS stops it at launch. It is also Apple silicon only, although the README and
the site promise Intel. `scripts/package-app.sh` is fixed, and the release job now starts the app
before publishing. Users of 0.5.0 cannot update from inside the app, because it never opens; the
0.6.0 notes say so.

### Seen working on a GitHub Mac (macOS 15, one 1× display)

- [x] The packaged app starts and shows its menu
- [x] Region capture saves exactly what was selected, compared pixel by pixel with the screen
- [x] Arrow, blur and pixelate land in the file where they were drawn
- [x] Capture Current Screen, straight after another capture, without the preview in it
- [x] All tool windows and all Settings tabs open
- [x] Capture Text reads what was selected
- [x] Recording: the screen twice in a row, a region, and a GIF that ends at its 30 s limit, all
  with nothing moving on screen
- [x] ⌘⇧V opens the clipboard history
- [x] Static masks (PR #1) cover the right place in a region and in a full-screen capture

Added on 2027-01-02, with the 0.6.1 code and a hook that called the app's own capture, recording and
upload code. The hotkeys and the window picker were not part of it:

- [x] A virtual 2× display left of, and then above, a 1× main one: region, each display and All
  Screens, with all four kinds of mask compared pixel by pixel
- [x] Recording with system sound (screen and region) and with the microphone, through a virtual
  sound device: the tone that was played is in the file, as long as the picture
- [x] Scroll capture of 150 rows under a sticky header: every row once and whole, the header once;
  stopped with Esc part way; and with another window covering the page
- [x] Uploads to MinIO (S3-compatible), SFTP with a key, and a custom HTTP server on the same Mac:
  each received the same picture as the saved file

### Still needs a real Mac

- [ ] **Active Window on a second display**, and two displays connected for real
- [ ] **Recording** with a real microphone
- [ ] **Region recording border**: visible around the area and absent from the file
- [ ] **Quit while recording**: the file plays afterwards
- [ ] **Scroll capture** of real sites: lazy loading, animation, a header that shrinks
- [ ] **Paste into Slack, Figma, Pages and Preview**
- [ ] **Clipboard history**: copy back, upload, pin, OCR and save an image entry
- [ ] **Hotkeys**: record, clear with Delete, cancel with Esc, assign the new actions
- [ ] **Color picker**: Escape cancels; picking does not click what is underneath
- [ ] **PII redaction on real text**
- [ ] **Uploads** to one real service over the internet, such as Imgur or Cloudflare R2
- [ ] **Watched folder**: a large file copied in is uploaded once, after it is complete
- [ ] **Update from inside the app**, from this release to the next, and from that one to the one
  after: the second update must keep Screen Recording without asking
- [ ] macOS 13 and 14: Settings… opens and comes to the front

### PR #1 — static masks

[PR #1](https://github.com/croc100/Reticle/pull/1) is a deliberate draft. Its filename and
redaction fixes went to `main` with #32; what is left moves where mask pixels land on screen. On a
1× display region and full-screen captures are confirmed; what is still owed is below. Until it
is merged, `main` puts masks in the wrong place in every capture that does not start at the top
left of the main display.

Checked on a Retina Mac with region, full-screen, All Screens and window captures: solid, blurred and
pixelated masks sit on the exact pixels. Selecting by hand and negative origins are covered by tests.

- [x] A display left of or above the main one, with a virtual display on a GitHub Mac.

---

## 2. Decisions

1. **Notarization.** The first thing a new user meets is a "damaged app" warning, and the README
   asks for `xattr -dr com.apple.quarantine`. This is the biggest thing between Reticle and
   ShareX's download-and-run, and it needs a paid Apple Developer ID.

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
- **`ReticleOverlay` is lightly tested** (shortcuts, previews, the final crop) and is the largest
  module.
- `Sources/ReticleOverlay/OverlayView.swift` and `Editor/Annotation.swift` are excluded from
  SwiftLint.
- The site overrides css-select, css-what and domutils because svgo pins vulnerable versions.
  Drop the overrides once svgo updates.

---

## 5. Roadmap, not started

| Item | Notes |
|---|---|
| **Notarized DMG** | See §2. |
| **Google Drive / Dropbox / OneDrive** | Needs an app registered with each service by the owner of this repository, then OAuth and refresh-token storage in the keychain. |

---

## Where things live

Prose documentation is in `site/src/pages/docs`, not here — `docs/` holds only this file and
`assets/`. Worth knowing before concluding there are no docs.
