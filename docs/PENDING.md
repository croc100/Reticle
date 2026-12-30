# Pending work

Refreshed 2026-12-30, after #38 and the tools, hotkeys and recording work in #39. **When PR #1 is
rebased, drop its copy of this file and keep this one.**

**Read this first:** the working machine is Windows with no Swift toolchain, so GitHub Actions is
the only compiler. It can also run the app: the `Smoke test` workflow, started by hand, builds Reticle.app on a
GitHub Mac, grants it screen recording, drives it with real mouse and key events, and keeps the
screenshots as an artifact. That Mac has one 1× display and no sound input, so Retina, several
displays and recordings with sound still need a real one.

---

## 1. Before the next release

**0.5.0 does not start on any Mac.** Its DMG has no `Sparkle.framework` and the executable has no
path to one, so macOS stops it at launch. It is also Apple silicon only, although the README and
the site promise Intel. `scripts/package-app.sh` is fixed, and the release job now starts the app
before publishing. Users of 0.5.0 cannot update from inside the app, because it never opens: say so
in the release notes.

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

### Still needs a real Mac

- [ ] **Retina and two displays**: region capture, Capture Current Screen, Active Window and All
  Screens, with a display left of or above the main one
- [ ] **Recording** with system sound and with the microphone
- [ ] **Region recording border**: visible around the area and absent from the file
- [ ] **Quit while recording**: the file plays afterwards
- [ ] **Scroll capture**: a long page with a sticky header to its end, Esc part way, a covered window
- [ ] **Paste into Slack, Figma, Pages and Preview**
- [ ] **Clipboard history**: copy back, upload, pin, OCR and save an image entry
- [ ] **Hotkeys**: record, clear with Delete, cancel with Esc, assign the new actions
- [ ] **Color picker**: Escape cancels; picking does not click what is underneath
- [ ] **PII redaction on real text**
- [ ] **Uploads** to one real service, and to one S3-compatible service that is not Amazon
- [ ] **Watched folder**: a large file copied in is uploaded once, after it is complete
- [ ] **Update from inside the app**, from this release to the next
- [ ] macOS 13 and 14: Settings… opens and comes to the front

### PR #1 — static masks

[PR #1](https://github.com/croc100/Reticle/pull/1) is a deliberate draft. Its filename and
redaction fixes went to `main` with #32; what is left moves where mask pixels land on screen. On a
1× display region and full-screen captures are confirmed; the rest below is still owed. Until it
is merged, `main` puts masks in the wrong place in every capture that does not start at the top
left of the main display.

- [ ] **Static mask placement.** Draw a mask over a known region, then capture full-screen,
  region, window, and on a secondary display. The mask must land on the same content every
  time. Most likely to still be subtly wrong, because each capture path supplies
  `sourceRect.origin` separately.
- [ ] **Blur and pixelate content.** Mask recognisable content near the top of the screen.
  The masked area must be a blurred version of *what was under it*, not of the mirrored
  position lower down. Solid fill was never affected, so it proves nothing here.
- [ ] **Multi-monitor with a negative origin** — a display placed left of or above the main
  one. The offset arithmetic is signed and untested against that.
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
- **`ReticleOverlay` is lightly tested** (shortcuts, previews, the final crop) and is the largest
  module.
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
| **Google Drive / Dropbox / OneDrive** | Needs an app registered with each service by the owner of this repository, then OAuth and refresh-token storage in the keychain. |

---

## Where things live

Prose documentation is in `site/src/pages/docs`, not here — `docs/` holds only this file and
`assets/`. Worth knowing before concluding there are no docs.
