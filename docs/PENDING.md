# Pending work

Refreshed 2027-01-02, after the 0.6.1 changes and a run of virtual tests on a GitHub Mac.

**Read this first:** the working machine is Windows with no Swift toolchain, so GitHub Actions is
the only compiler. It can also run the app: the `Smoke test` workflow, started by hand, builds Reticle.app on a
GitHub Mac, grants it screen recording, drives it with real mouse and key events, and keeps the
screenshots as an artifact. That Mac has one 1× display and no sound input. The virtual tests added
a virtual 2× display and a virtual sound device; what they could not reach still needs a real Mac.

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

### Seen working in the virtual tests

[Run 53252335361](https://github.com/croc100/Reticle/actions/runs/53252335361), on a debug build of
0.6.1 driven through a test hook that calls the app's own capture code. The run is marked failed
because of its "header once" check, which sampled a column that crosses the white header text. The
height of the two full captures, 6078 px, is exactly the title bar, one header and 150 rows.

- [x] Scroll capture: a long page with a sticky header to its end, Esc part way, a covered window
- [x] Recording the screen with system sound and with the microphone, and a region with system sound
- [x] Uploads to MinIO (S3-compatible), SFTP and custom HTTP: each file matches the saved one
- [x] Static masks with a 2× display left of and above a 1× main one: each display, All Screens, and
  a region on the 2× display

### Still needs a real Mac

- [ ] **Retina and two displays**: selecting a region by hand and Active Window, with a display left
  of or above the main one
- [ ] **Recording** with a real microphone
- [ ] **Region recording border**: visible around the area and absent from the file
- [ ] **Quit while recording**: the file plays afterwards
- [ ] **Scroll capture** of a real page in a browser
- [ ] **Paste into Slack, Figma, Pages and Preview**
- [ ] **Clipboard history**: copy back, upload, pin, OCR and save an image entry
- [ ] **Hotkeys**: record, clear with Delete, cancel with Esc, assign the new actions
- [ ] **Color picker**: Escape cancels; picking does not click what is underneath
- [ ] **PII redaction on real text**
- [ ] **Uploads** to one real service over the internet
- [ ] **Watched folder**: a large file copied in is uploaded once, after it is complete
- [ ] **Update from inside the app**, from this release to the next, and from that one to the one
  after: the second update must keep Screen Recording without asking
- [ ] macOS 13 and 14: Settings… opens and comes to the front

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
