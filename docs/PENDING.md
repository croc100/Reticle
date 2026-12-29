# Pending work

Refreshed 2026-12-29 on `main` (at `9982244`, the merge of PR #27). This replaces the
2026-10-01 edition, which lives only on the `fix/mask-coordinates-and-tests` branch and is
now partly stale — its §2a/§2b (the S3 SigV4 signature and force-unwrap bugs) shipped in
PR #7. **When PR #1 is rebased, drop its copy of this file and keep this one.**

**Read this first:** CI (`macos-14`) covers `swift build`, `swift test`, and SwiftLint. It
cannot launch the app, so ScreenCaptureKit, the overlay, permission prompts, and anything
touching a window server are unverified by definition. The working machine is Windows with
no Swift toolchain, so GitHub Actions is the only compiler — the repo is public, so runners
are free.

---

## 1. Clear the PR backlog — this blocks everything else

Thirteen pull requests are open and **every one of them is 19 commits behind `main`.** They
were all cut before the ShareX-parity work (PRs #24–#27) landed, which is the single cause
of all eight merge conflicts. Nothing these PRs fix is in `main`, so the current release
build still carries every one of those bugs.

### Merge in this order

Two sets are stacked and the order is forced:

| Stack | Order | Branches |
|---|---|---|
| Capture target | #17 → #18 → #20 | `capture-current-screen` → `capture-active-window` → `capture-all-screens` |
| Scroll stitching | #15 → #16 | `scroll-stitch-orientation` → `scroll-sticky-edges` |

### Current state

| PR | Branch | Mergeable | CI |
|---|---|---|---|
| #9 | `perf/capture-hot-paths` | clean | green |
| #12 | `fix/frame-handoff-race` | clean | green |
| #13 | `fix/clipboard-representations` | clean | green |
| #15 | `fix/scroll-stitch-orientation` | clean | green |
| #16 | `feat/scroll-sticky-edges` | clean | green |
| #10 | `perf/overlay-redraw` | **conflicting** | green |
| #11 | `docs/changelog-truth` | **conflicting** | green |
| #14 | `perf/clipboard-history-memory` | **conflicting** | green |
| #17 | `feat/capture-current-screen` | **conflicting** | green |
| #18 | `feat/capture-active-window` | **conflicting** | green |
| #19 | `feat/s3-compatible-endpoints` | **conflicting** | green |
| #20 | `feat/capture-all-screens` | **conflicting** | green |
| #1 | `fix/mask-coordinates-and-tests` | **conflicting**, draft | green |

Dependabot has #21 (astro 7.4.7) and #23 (vite 8.4.4) open; both touch `site/` only and can
go first to get them out of the way.

They do not clear everything. `main` carries **7 open Dependabot alerts, all in `site/` npm
dependencies** — 1 critical, 1 high, 5 moderate. #23 closes the critical one (vite, patched in
8.3.7) and #21 closes the astro one, but `domutils` (high, patched in 4.1.0) and `css-what`
(moderate, 8.1.0) are transitive and have no PR open. Worth one pass over `site/` to finish
them rather than merging two PRs and assuming the badge went green.

Suggested pass: merge the five clean ones, rebase the rest onto the new `main`, then work
the stacks in order, and take PR #1 last.

---

## 2. Runtime verification owed on PR #1 — needs a Mac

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

## 3. The "it feels like a beta" pass

The goal is ShareX's feel: very light, very simple, immediate. This is a product-feel audit,
not a bug list, so the first deliverable is the itemised list — each item saying what reads
as unfinished, where, and why — agreed before any code changes. **Lightness is also a
constraint on the fixes: hardening must not add settings, steps, or weight.**

Candidates found by reading the repo on 2026-12-29:

1. **Not notarized.** The first thing a new user meets is a "damaged app" warning, and the
   README prints `xattr -dr com.apple.quarantine` twice (Homebrew and DMG). ShareX is
   download-and-run. This is the biggest single item and the only one that needs money — a
   paid Apple Developer ID.
2. **`CHANGELOG.md` stops at 0.1.0, labelled "First public alpha release."** `Info.plist`
   says 0.5.0 (build 5). Four versions are missing. PR #11 fixes this.
3. **README's 🔜 markers and "Coming Soon" disagree with the code.** Vision PII detection is
   implemented, wired up, and has a settings UI, but line 155 still marks it 🔜. Google
   Drive / Dropbox and the URL shortener are 🔜 in the table but absent from "Coming Soon".
4. **`Sources/ReticleOverlay/OverlayWindow.swift`** — its own comment calls it "a placeholder
   for Phase 3". Dead stub: finish it or delete it.
5. **`App/SettingsView.swift` is 1,464 lines.** Treat this as a product question, not a file
   length one: needing that many settings pulls against ShareX-light. The question to answer
   is whether the defaults alone are usable. Not yet audited.
6. **First-run path.** `App/OnboardingView.swift` is 262 lines and two permissions are needed
   (Screen Recording, plus Accessibility for scroll capture and hotkey recording). Count the
   actual steps to first capture. Not yet audited.
7. **Version 0.5.0 reads as pre-release on its own.** Once 1–4 are closed, decide whether the
   next release is 1.0.

---

## 4. Debt — real but not urgent

- **`App/` is absent from `.swiftlint.yml`'s `included` list.** 4,148 lines of the app target
  have never been linted, which is why nothing complained about `SettingsView`. Adding it
  will surface a backlog; do it deliberately.
- **`ReticleUploaders` has no test target.** SigV4 signing, `CustomHTTPUploader.extractURL`'s
  dot-path parsing (array indices, missing keys), and multipart body construction are all
  pure functions, so all of it is reachable from CI with no Mac.
- **`ReticleOverlay` is 4,132 lines with no tests** — the largest untested surface in the
  project by a wide margin. Needs a Mac.
- `ReticleWorkflow` and `ReticleCore`'s `AppSettings` round-tripping are untested, and both
  are pure logic.
- `Sources/ReticleOverlay/OverlayView.swift` (1,443 lines) and `Editor/Annotation.swift`
  (928) are explicitly excluded in `.swiftlint.yml`.

---

## 5. Roadmap, not started

| Item | Notes |
|---|---|
| **Notarized DMG** | See §3.1. Needs a paid Apple Developer ID. |
| **QR code** | `CIQRCodeGenerator` to generate, `VNDetectBarcodesRequest` to scan. The detection half is CI-testable against a generated image. |
| **Google Drive / Dropbox** | Needs OAuth — a token flow and secure refresh-token storage. None of the existing uploaders hold one, so this is the largest of the four. |
| **URL shortener** | Smallest. Slots in behind the existing `Uploader` protocol. |

---

## Where things live

Prose documentation is in `site/src/pages/docs`, not here — `docs/` holds only this file and
`assets/`. Worth knowing before concluding there are no docs.
