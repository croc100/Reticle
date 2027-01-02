import AppKit
import CoreGraphics
import Defaults
import ReticleCapture
import ReticleCore
import ReticleEffects
import ReticleNaming
import ReticleOverlay
import ReticlePipeline
import ReticleUploaders
import ReticleVision
import Foundation
import ScreenCaptureKit

/// Top-level coordinator — owns the full ShareX-style capture flow.
@MainActor
final class CaptureCoordinator: ObservableObject {

    // MARK: - Dependencies

    /// Shared instance — the SwiftUI scene and the App Intents both drive this
    /// one coordinator, so an intent reuses the overlay the app already owns.
    static let shared = CaptureCoordinator()

    private let capturer  = Capturer()
    private let provider  = DisplayProvider()
    private let pipeline  = PipelineRunner()
    private let overlay   = OverlayWindowController()
    private let thumbnail = ThumbnailController()

    init() {
        // Wire the thumbnail's "Open in Editor" callback so tapping it
        // opens the editor without requiring the user to find the saved file.
        thumbnail.onOpenInEditor = { [weak self] image in
            guard let self else { return }
            Task { await self.openEditorForImage(image) }
        }
    }

    // MARK: - Public actions

    func captureWithOverlay()                   { exclusive { _ = await self.runOverlayCapture() } }
    func captureCurrentScreen()                 { exclusive { await self.runCurrentScreen() } }
    func captureAllScreens()                    { exclusive { await self.runAllScreens() } }
    func captureLastRegion()                    { exclusive { await self.runLastRegion() } }
    func captureWindowPicker()                  { exclusive { await self.runWindowPicker() } }
    func captureActiveWindow()                  { exclusive { await self.runActiveWindow() } }
    func captureSavedRegion(id: UUID)           { exclusive { await self.runSavedRegion(id: id) } }
    func captureScroll()                        { exclusive { await self.runScrollCapture() } }
    func captureDisplay(displayID: CGDirectDisplayID) { exclusive { await self.runDisplayCapture(displayID: displayID) } }
    func openForEditing()                             { exclusive { await self.runEditorMode() } }
    func runWorkflow(profileID: UUID)                 { exclusive { await self.runWorkflowProfile(id: profileID) } }
    func scanQRCode()                                 { exclusive { await self.runQRScan() } }

    func captureText()                                { exclusive { await self.runTextCapture() } }

    /// Runs an action from its hotkey.
    func run(_ action: HotkeyAction) {
        let recorder = ScreenRecorderController.shared
        switch action {
        case .captureAllScreens: captureAllScreens()
        case .scrollCapture:     captureScroll()
        case .captureText:       captureText()
        case .scanCode:          scanQRCode()
        case .colorPicker:       ColorPicker.pick()
        case .recordRegion:      recorder.toggle { recordRegion() }
        case .recordScreen:      recorder.toggle { recorder.startInteractive() }
        case .editImage:         openForEditing()
        case .uploadFile:        UploadService.shared.promptForFileUpload()
        case .uploadClipboard:   UploadService.shared.uploadClipboard()
        case .captureHistory:    CaptureHistoryPanel.shared.toggle()
        case .autoCapture:       AutoCaptureManager.shared.toggle()
        }
    }

    /// Picks a region the way a capture does, then records it.
    func recordRegion()                               { exclusive { await self.runRegionRecording() } }

    // MARK: - One capture at a time

    /// True while a capture (overlay, countdown, editor or picker) is on screen.
    private var isCapturing = false

    /// Runs one capture flow, ignoring new requests until it finishes.
    ///
    /// Pressing the hotkey again while the overlay is up used to stack a second set
    /// of overlay windows and orphan the first continuation, leaving the first
    /// overlay stuck on screen. ShareX ignores the hotkey while region capture is
    /// open; so does this.
    private func exclusive(_ work: @escaping @MainActor () async -> Void) {
        guard !isCapturing else { return }
        isCapturing = true
        noteCapturedApp()
        Task { @MainActor in
            await work()
            self.isCapturing = false
        }
    }

    // MARK: - Overlay flow

    @discardableResult
    private func runOverlayCapture(
        profileDestinations: [String]? = nil,
        destinations: [String]? = nil,
        awaitUpload: Bool = false
    ) async -> CaptureOutcome? {
        do {
            await applyDelay()

            let (displays, scWindows) = try await provider.fetchContent()
            guard !displays.isEmpty else { return nil }

            let backgrounds = try await captureBackgrounds(for: displays, windows: scWindows)

            let result = await overlay.show(backgrounds: backgrounds, scWindows: scWindows)
            guard case .captured(let image, let sourceRect, let scale) = result else { return nil }

            // Persist for Last Region
            Defaults[.lastCaptureRect] = StoredRect(sourceRect)

            // ⌘C / ⌘S in the overlay override the destinations for this one capture.
            let effective = destinations ?? overlay.finishIntent.forcedDestinations ?? profileDestinations

            return await finalize(
                image: image, sourceRect: sourceRect, scaleFactor: scale,
                profileDestinations: effective, awaitUpload: awaitUpload)

        } catch {
            showError(error)
            return nil
        }
    }

    private func runRegionRecording() async {
        guard !ScreenRecorderController.shared.isRecording,
              let rect = await pickRegion()?.rect else { return }
        ScreenRecorderController.shared.startRegion(rect)
    }

    /// Shows the region overlay purely to get an image back — no pipeline, no
    /// saving.  Used by the QR scanner and by automations that only read.
    private func pickRegionImage() async -> CGImage? {
        await pickRegion()?.image
    }

    private func pickRegion() async -> (image: CGImage, rect: CGRect)? {
        do {
            let (displays, scWindows) = try await provider.fetchContent()
            guard !displays.isEmpty else { return nil }
            let backgrounds = try await captureBackgrounds(for: displays, windows: scWindows)
            let result = await overlay.show(backgrounds: backgrounds, scWindows: scWindows)
            guard case .captured(let image, let rect, _) = result else { return nil }
            return (image, rect)
        } catch {
            showError(error)
            return nil
        }
    }

    /// Full-screen and last-region captures that report their result.
    private func runFullScreenCapture(destinations: [String]?, awaitUpload: Bool) async -> CaptureOutcome? {
        do {
            await applyDelay()
            let shot = try await capturer.capture(mode: .fullScreen(displayID: DisplayLayout.displayUnderPointer()))
            return await finalize(
                image: shot.image, sourceRect: shot.sourceRect, scaleFactor: shot.scaleFactor,
                profileDestinations: destinations, awaitUpload: awaitUpload)
        } catch {
            showError(error)
            return nil
        }
    }

    private func runLastRegionCapture(destinations: [String]?, awaitUpload: Bool) async -> CaptureOutcome? {
        guard let stored = Defaults[.lastCaptureRect] else {
            return await runOverlayCapture(destinations: destinations, awaitUpload: awaitUpload)
        }
        do {
            await applyDelay()
            let shot = try await capturer.capture(mode: .region(stored.cgRect))
            return await finalize(
                image: shot.image, sourceRect: shot.sourceRect, scaleFactor: shot.scaleFactor,
                profileDestinations: destinations, awaitUpload: awaitUpload)
        } catch {
            showError(error)
            return nil
        }
    }

    // MARK: - QR / barcode scan

    /// Picks a region the way a capture does, then decodes it instead of
    /// running the output pipeline — nothing is saved or uploaded.
    private func runQRScan() async {
        do {
            let (displays, scWindows) = try await provider.fetchContent()
            guard !displays.isEmpty else { return }

            let backgrounds = try await captureBackgrounds(for: displays, windows: scWindows)

            let result = await overlay.show(backgrounds: backgrounds, scWindows: scWindows)
            guard case .captured(let image, _, _) = result else { return }

            let codes = try await QRCodeTool.decode(image)
            QRCodePanel.shared.show(decoded: codes)
        } catch { showError(error) }
    }

    // MARK: - Text

    /// Picks a region, copies the text in it and shows it. Nothing is saved.
    private func runTextCapture() async {
        guard let image = await pickRegionImage() else { return }
        do {
            let text = try await OCRProcessor(languages: Defaults[.ocrLanguages]).recognizeText(in: image)
            if !text.isEmpty {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
            OCRResultPanel.shared.show(text: text)
        } catch { showError(error) }
    }

    // MARK: - Workflow Profile execution

    private func runWorkflowProfile(id: UUID) async {
        guard let profile = Defaults[.workflowProfiles].first(where: { $0.id == id }),
              profile.enabled else { return }
        let overrideDestinations: [String]? = profile.outputDestinations.isEmpty ? nil : profile.outputDestinations
        switch profile.captureMode {
        case "region":     await runOverlayCapture(profileDestinations: overrideDestinations)
        case "window":     await runWindowPicker(profileDestinations: overrideDestinations)
        case "fullScreen": await runCurrentScreen(profileDestinations: overrideDestinations)
        case "activeWindow": await runActiveWindow(profileDestinations: overrideDestinations)
        case "allScreens":   await runAllScreens(profileDestinations: overrideDestinations)
        case "lastRegion":   await runLastRegion(profileDestinations: overrideDestinations)
        case "scroll":       await runScrollCapture(profileDestinations: overrideDestinations)
        default:           await runOverlayCapture(profileDestinations: overrideDestinations)
        }
    }

    // MARK: - Editor mode

    private var previewScale: CGFloat = 2

    /// Opens the editor pre-loaded with an already-captured CGImage.
    /// Used by the thumbnail "Open in Editor" context-menu item.
    /// `previewScale` is the scale of the capture that thumbnail shows.
    private func openEditorForImage(_ image: CGImage) async {
        let editorResult = await overlay.showEditor(image: image, scaleFactor: previewScale)
        guard case .captured(let edited, let sourceRect, let sf) = editorResult else { return }
        await finalize(image: edited, sourceRect: sourceRect, scaleFactor: sf,
                       profileDestinations: overlay.finishIntent.forcedDestinations,
                       isEdit: true)
    }

    private func runEditorMode() async {
        // Show open panel on main thread
        let result = await MainActor.run {
            let panel = NSOpenPanel()
            panel.title = "Open Image for Editing"
            panel.allowedContentTypes = [.png, .jpeg, .tiff, .heic, .gif, .bmp]
            panel.canChooseFiles = true; panel.canChooseDirectories = false
            panel.allowsMultipleSelection = false
            return panel.runModal() == .OK ? panel.url : nil
        }
        guard let url = result,
              let nsImage = NSImage(contentsOf: url),
              let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }

        // Detect if it's a @2x image by comparing NSImage.size vs cgImage pixels
        let scale: CGFloat = {
            let ptW = nsImage.size.width
            let pxW = CGFloat(cgImage.width)
            return pxW > ptW * 1.5 ? 2.0 : 1.0
        }()

        let editorResult = await overlay.showEditor(image: cgImage, scaleFactor: scale)
        guard case .captured(let image, let sourceRect, let scaleFactor) = editorResult else { return }
        await finalize(image: image, sourceRect: sourceRect, scaleFactor: scaleFactor,
                       profileDestinations: overlay.finishIntent.forcedDestinations,
                       isEdit: true)
    }

    // MARK: - Per-display capture

    private func runDisplayCapture(displayID: CGDirectDisplayID) async {
        await runDisplay(id: displayID)
    }

    /// Captures the display the pointer is on.
    ///
    /// What the screenshot hotkey does.  It used to capture `CGMainDisplayID()`
    /// regardless of where the pointer was, so on any multi-monitor setup the
    /// hotkey photographed a screen the user was not looking at.  Timed capture
    /// came through the same call, which is why its default mode — the one
    /// labelled "Active Screen" — had never looked at the pointer either.
    private func runCurrentScreen(profileDestinations: [String]? = nil) async {
        await runDisplay(id: DisplayLayout.displayUnderPointer(),
                         profileDestinations: profileDestinations)
    }

    /// Captures every connected display, laid out as they are arranged, into
    /// one image.
    ///
    /// The canvas is the bounding box of the arrangement, so a staggered or
    /// L-shaped layout leaves black where no display is.  That is what "all
    /// displays" has to mean for a single rectangular image.
    ///
    /// Composited at the highest scale factor present: upscaling a 1x display
    /// loses nothing that was there, while flattening everything to 1x would
    /// throw away half the detail of a Retina one.
    ///
    /// Frames come from ``DisplayLayout``, which reads them from `NSScreen` and
    /// pairs them to captures by display ID.  Deliberately not from
    /// `SCDisplay.frame`: two comments in this project disagree about which
    /// coordinate space that is in, and laying displays out is exactly where
    /// getting it wrong would show.
    ///
    /// The displays are captured concurrently from one content query.
    private func runAllScreens(profileDestinations: [String]? = nil) async {
        do {
            await applyDelay()

            let layout = DisplayLayout.current
            let bounds = layout.bounds
            let (available, windows) = try await provider.fetchContent()
            let displays = available.filter { layout.placement(of: $0.displayID) != nil }
            guard !displays.isEmpty, !bounds.isEmpty else {
                throw CaptureError.noMatchingContent
            }

            let shots = try await capturer.capture(displays: displays, windows: windows)
            let tiles = zip(displays, shots).compactMap { display, shot in
                layout.placement(of: display.displayID).map {
                    DisplayCompositor.Tile(placement: $0, image: shot.image)
                }
            }
            let scale = shots.map(\.scaleFactor).max() ?? 1

            let image = try DisplayCompositor.composite(
                tiles: tiles, size: bounds.size, scale: scale)
            await finalize(image: image,
                           sourceRect: bounds,
                           scaleFactor: scale,
                           profileDestinations: profileDestinations)
        } catch { showError(error) }
    }

    private func runDisplay(
        id displayID: CGDirectDisplayID,
        profileDestinations: [String]? = nil
    ) async {
        do {
            await applyDelay()
            let shot = try await capturer.capture(mode: .fullScreen(displayID: displayID))
            await finalize(image: shot.image,
                           sourceRect: shot.sourceRect,
                           scaleFactor: shot.scaleFactor,
                           profileDestinations: profileDestinations)
        } catch { showError(error) }
    }

    // MARK: - Last Region

    private func runLastRegion(profileDestinations: [String]? = nil) async {
        guard let stored = Defaults[.lastCaptureRect] else {
            // No previous region → fall back to overlay
            await runOverlayCapture(profileDestinations: profileDestinations)
            return
        }
        do {
            await applyDelay()
            let shot = try await capturer.capture(mode: .region(stored.cgRect))
            await finalize(image: shot.image, sourceRect: shot.sourceRect, scaleFactor: shot.scaleFactor,
                           profileDestinations: profileDestinations)
        } catch { showError(error) }
    }

    // MARK: - Active Window

    /// Captures the window you are working in, with no picker.
    ///
    /// The frontmost window of the frontmost application, decided from
    /// ownership and stacking order alone — see ``ActiveWindowChooser``, which
    /// holds the rules and is deliberately free of coordinates.
    ///
    /// The delay runs first, so a delayed capture resolves the window *after*
    /// the user has finished setting the screen up rather than before.
    private func runActiveWindow(profileDestinations: [String]? = nil) async {
        do {
            await applyDelay()
            let (_, scWindows) = try await provider.fetchContent()
            guard let windowID = ActiveWindowLocator.choose(from: scWindows) else {
                showError(CaptureError.noMatchingContent)
                return
            }
            let shot = try await capturer.capture(mode: .window(windowID))
            Defaults[.lastCaptureRect] = StoredRect(shot.sourceRect)
            await finalize(image: shot.image,
                           sourceRect: shot.sourceRect,
                           scaleFactor: shot.scaleFactor,
                           profileDestinations: profileDestinations)
        } catch { showError(error) }
    }

    // MARK: - Window Picker

    @discardableResult
    private func runWindowPicker(
        profileDestinations: [String]? = nil,
        destinations: [String]? = nil,
        awaitUpload: Bool = false
    ) async -> CaptureOutcome? {
        do {
            await applyDelay()
            let (displays, scWindows) = try await provider.fetchContent()
            guard !displays.isEmpty else { return nil }

            let backgrounds = try await captureBackgrounds(for: displays, windows: scWindows)

            let result = await overlay.show(backgrounds: backgrounds, scWindows: scWindows, windowPickerMode: true)
            guard case .captured(let image, let sourceRect, let scale) = result else { return nil }

            Defaults[.lastCaptureRect] = StoredRect(sourceRect)
            return await finalize(
                image: image, sourceRect: sourceRect, scaleFactor: scale,
                profileDestinations: destinations ?? profileDestinations, awaitUpload: awaitUpload)
        } catch {
            showError(error)
            return nil
        }
    }

    // MARK: - Overlay backgrounds

    /// Grabs one frozen frame per display for the overlay to draw on.
    ///
    /// Takes displays the caller already fetched, so the whole flow costs a
    /// single `SCShareableContent` query.  Going through `capture(mode:)` here
    /// instead cost two more per display — a permission probe and a second
    /// content fetch to look up a display we were already holding.
    ///
    /// The displays are captured concurrently; the overlay cannot appear until
    /// the last background is in hand, so doing them in turn put the sum of
    /// every display's stream setup between the hotkey and anything on screen.
    private func captureBackgrounds(
        for displays: [SCDisplay], windows: [SCWindow]
    ) async throws -> [(frame: CGRect, image: CGImage)] {
        let shots = try await capturer.capture(displays: displays, windows: windows)
        // `sourceRect` is the display frame the shot was taken from, so the
        // pairing survives even if the list ever comes back short.
        return shots.map { (frame: $0.sourceRect, image: $0.image) }
    }

    // MARK: - Scroll Capture

    private func runScrollCapture(profileDestinations: [String]? = nil) async {
        // Accessibility permission is required for CGEvent posting.
        guard AXIsProcessTrusted() else {
            let alert = NSAlert()
            alert.messageText = "Accessibility Permission Required"
            alert.informativeText = """
                Scroll Capture needs to post scroll events to the target window.
                Please grant Accessibility access in System Settings → Privacy & Security → Accessibility, \
                then try again.
                """
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Open System Settings")
            alert.addButton(withTitle: "Cancel")
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn,
               let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
            return
        }

        do {
            let (_, scWindows) = try await provider.fetchContent()
            guard !scWindows.isEmpty else { return }

            guard let window = await WindowPickerPanel.shared.pick(from: scWindows) else { return }

            let frame    = window.appKitFrame
            let scale    = ScreenGeometry.screen(containing: frame)?.backingScaleFactor ?? 2.0
            await WindowRaiser.raise(window)
            let scroller = ScrollCapturer()
            let status   = ScrollStatusPanel(above: frame)
            defer { status.close() }
            scroller.shouldStop = { status.isStopped }
            let image    = try await scroller.capture(window: window, scrollToTop: true)
            status.close()

            await finalize(image: image, sourceRect: frame, scaleFactor: scale,
                           profileDestinations: profileDestinations)
        } catch { showError(error) }
    }

    // MARK: - Saved Region

    private func runSavedRegion(id: UUID) async {
        guard let region = Defaults[.savedRegions].first(where: { $0.id == id }) else { return }
        do {
            await applyDelay()
            let shot = try await capturer.capture(mode: .region(region.rect.cgRect))
            await finalize(image: shot.image, sourceRect: shot.sourceRect, scaleFactor: shot.scaleFactor)
        } catch { showError(error) }
    }

    // MARK: - File naming

    /// The app being captured, noted before the overlay brings Reticle forward.
    private var capturedAppName = ""

    private func noteCapturedApp() {
        let app = NSWorkspace.shared.frontmostApplication
        let isReticle = app?.processIdentifier == ProcessInfo.processInfo.processIdentifier
        capturedAppName = isReticle ? "" : app?.localizedName ?? ""
    }

    private func makeNameParser() -> NameParser {
        var parser = NameParser(pattern: Defaults[.filenamePattern]) {
            Defaults[.filenameCounter] += 1
            return Defaults[.filenameCounter]
        }
        parser.processName = capturedAppName
        return parser
    }

    // MARK: - Shared finalize

    private let maskRenderer = MaskRenderer()

    /// - Parameter isEdit: the image came out of the editor, not off the screen.
    ///   Static masks are skipped, since its position on screen means nothing, and
    ///   so are the border, watermark and backdrop, which a capture already received.
    @discardableResult
    private func finalize(
        image: CGImage,
        sourceRect: CGRect,
        scaleFactor: CGFloat,
        profileDestinations: [String]? = nil,
        awaitUpload: Bool = false,
        isEdit: Bool = false
    ) async -> CaptureOutcome? {
        do {
            // Compute effective option set. When a workflow profile provides explicit output
            // destinations we replace only the "where to send" options and keep all other
            // global options (notifications, OCR, PII, etc.) as configured.
            let globalOptions = Defaults[.afterCaptureOptions]
            let optSet: Set<AfterCaptureOption>
            if let destinations = profileDestinations {
                var effective = Set(globalOptions)
                let outputOptions: Set<AfterCaptureOption> = [
                    .copyToClipboard, .saveToFile, .uploadToImgur, .uploadToS3,
                    .uploadToSFTP, .uploadCustomHTTP
                ]
                effective.subtract(outputOptions)
                for d in destinations {
                    switch d {
                    case "clipboard":  effective.insert(.copyToClipboard)
                    case "localFile":  effective.insert(.saveToFile)
                    case "imgur":      effective.insert(.uploadToImgur)
                    case "s3":         effective.insert(.uploadToS3)
                    case "sftp":       effective.insert(.uploadToSFTP)
                    case "customHTTP": effective.insert(.uploadCustomHTTP)
                    default: break
                    }
                }
                optSet = effective
            } else {
                optSet = Set(globalOptions)
            }
            // Static masks run ahead of the pipeline.  A failure here is reported
            // rather than swallowed: falling back to `image` would save and upload
            // exactly the pixels the mask exists to cover.
            let masks = isEdit ? [] : Defaults[.staticMasks].filter(\.enabled)
            let maskedImage: CGImage
            if masks.isEmpty {
                maskedImage = image
            } else {
                // Masks are in absolute top-left screen points; `sourceRect` is an
                // AppKit rect, measured from the bottom, so it is converted first.
                maskedImage = try maskRenderer.render(
                    image: image, masks: masks, scaleFactor: scaleFactor,
                    sourceOrigin: ScreenGeometry.quartzRect(fromAppKit: sourceRect).origin)
            }

            // Ordered options array (for tasks that iterate in order)
            let options = AfterCaptureOption.allCases.filter { optSet.contains($0) }
            let directory = Defaults[.screenshotsDirectory]

            // Build ordered output tasks
            var outputs: [any OutputTask] = []
            if optSet.contains(.copyToClipboard) {
                outputs.append(ClipboardOutput())
            }
            if optSet.contains(.saveToFile) {
                createDirectoryIfNeeded(directory)
                outputs.append(LocalFileOutput(
                    directory: directory,
                    nameParser: makeNameParser(),
                    format: Defaults[.outputFormat],
                    jpegQuality: Defaults[.jpegQuality]))
            }

            // Build after-output tasks (same order as options list for predictability)
            var afterOutputs: [any AfterOutputTask] = []
            for option in options {
                switch option {
                case .revealInFinder: afterOutputs.append(RevealInFinderTask())
                case .copyFilePath:   afterOutputs.append(CopyFilePathTask())
                case .openInViewer:   afterOutputs.append(OpenInViewerTask())
                default: break
                }
            }

            // Build after-capture tasks (transform the image before saving/uploading).
            // Order: redact PII → add border → stamp watermark → print (sees final image).
            var afterCaptureTasks: [any AfterCaptureTask] = []
            if optSet.contains(.autoRedactPII) { afterCaptureTasks.append(PIIRedactionTask())   }
            if optSet.contains(.imageBorder), !isEdit   { afterCaptureTasks.append(ImageBorderTask())    }
            if optSet.contains(.watermark), !isEdit     { afterCaptureTasks.append(WatermarkTask())      }
            if optSet.contains(.beautify), !isEdit      { afterCaptureTasks.append(BeautifyTask())       }
            if optSet.contains(.print)         { afterCaptureTasks.append(PrintTask())          }

            let screenshot = Screenshot(image: maskedImage, sourceRect: sourceRect, scaleFactor: scaleFactor)
            let ctx = try await pipeline.run(
                preCapture: screenshot,
                afterCapture: afterCaptureTasks,
                outputs: outputs,
                afterOutput: afterOutputs
            )

            // From here on the capture is whatever the pipeline produced: masked,
            // PII-redacted, bordered and watermarked.  `image` is the raw frame and
            // must not be read past this point — it is the unredacted original.
            let finalImage = ctx.finalScreenshot?.image ?? maskedImage

            if optSet.contains(.showNotification) {
                previewScale = scaleFactor
                thumbnail.show(image: finalImage, savedAt: ctx.outputURLs.first)
            }
            playShutterSound()

            // Record to capture history
            let thumbData = CaptureHistoryManager.makeThumbnail(from: finalImage)
            let histItem = HistoryItem(
                filePath: ctx.outputURLs.first?.path,
                sourceRect: sourceRect,
                scaleFactor: Double(scaleFactor),
                widthPx: finalImage.width,
                heightPx: finalImage.height,
                thumbnailData: thumbData
            )
            CaptureHistoryManager.shared.add(histItem)

            // Pin to screen (lives outside the pipeline, so it is handed the result)
            if optSet.contains(.pinToScreen) {
                // On top of what was captured, unless the image was resized or edited.
                let isUnchanged = finalImage.width == image.width && finalImage.height == image.height
                let origin = isUnchanged && !isEdit ? sourceRect.origin : nil
                PinToScreenPanel.pin(image: finalImage, scaleFactor: scaleFactor, at: origin)
            }

            // Uploads — one service, one completion path, for every destination.
            // Callers that need the link (App Intents) wait for the first one.
            let filename = ctx.outputURLs.first?.lastPathComponent ?? "screenshot.png"
            var uploadedURL: URL?
            if awaitUpload {
                if let data = ImageEncoding.pngData(from: finalImage) {
                    let payload = UploadPayload(
                        data: data, filename: UploadService.pngFilename(filename),
                        contentType: "image/png")
                    uploadedURL = await UploadService.shared.uploadAwaiting(
                        payload, options: optSet, historyID: histItem.id)?.url
                }
            } else {
                UploadService.shared.uploadImage(
                    finalImage, filename: filename, options: optSet, historyID: histItem.id)
            }

            if optSet.contains(.scanQRCode) {
                Task {
                    do {
                        let codes = try await QRCodeTool.decode(finalImage)
                        QRCodePanel.shared.show(decoded: codes)
                    } catch {
                        await MainActor.run { self.showError(error) }
                    }
                }
            }

            // One OCR pass serves both the result panel and the Spotlight index,
            // so turning both on does not read the image twice.
            let showsOCRPanel = optSet.contains(.ocr)
            let indexesText = Defaults[.spotlightIndexingEnabled] && Defaults[.spotlightIndexOCRText]
            if showsOCRPanel || indexesText {
                let historyID = histItem.id
                Task {
                    let langs = Defaults[.ocrLanguages]
                    do {
                        let text = try await OCRProcessor(languages: langs).recognizeText(in: finalImage)
                        if showsOCRPanel { OCRResultPanel.shared.show(text: text) }
                        if indexesText {
                            CaptureHistoryManager.shared.attachText(id: historyID, text: text)
                        }
                    } catch {
                        if showsOCRPanel {
                            OCRResultPanel.shared.show(text: "OCR failed: \(error.localizedDescription)")
                        }
                    }
                }
            }

            return CaptureOutcome(
                image: finalImage,
                fileURL: ctx.outputURLs.first,
                uploadedURL: uploadedURL)

        } catch {
            showError(error)
            return nil
        }
    }

    // MARK: - Delay

    private func applyDelay() async {
        let seconds = Defaults[.captureDelay]
        guard seconds > 0 else { return }
        await CountdownPanel.shared.show(seconds: seconds)
    }

    // MARK: - Helpers

    private func playShutterSound() {
        guard Defaults[.captureSoundEnabled] else { return }
        ShutterSound.play(named: Defaults[.captureSoundName])
    }

    private func showError(_ error: Error) {
        if case CaptureError.permissionDenied = error {
            OnboardingWindowController.shared.showPermissionStep()
            return
        }
        let alert = NSAlert()
        alert.messageText = "Capture failed"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        // Menu bar apps are never frontmost on their own; without this the alert
        // can open behind the app the user is working in.
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func createDirectoryIfNeeded(_ url: URL) {
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        } catch {
            // Non-fatal: directory may already exist or we lack permission.
            print("[Reticle] createDirectoryIfNeeded failed for \(url.path): \(error.localizedDescription)")
        }
    }
}

// MARK: - CaptureOutcome

/// What a capture produced, for callers that need the result rather than the
/// side effects — App Intents hand these values to the next Shortcuts step.
struct CaptureOutcome: Sendable {
    /// The image as the pipeline left it: masked, redacted, bordered, watermarked.
    let image: CGImage
    /// Where it was saved, when saving was part of the pipeline.
    let fileURL: URL?
    /// The link it was uploaded to, when the caller asked to upload.
    let uploadedURL: URL?
}

// MARK: - Intent-facing capture

extension CaptureCoordinator {

    /// Which capture an automation asked for.
    enum IntentCaptureArea: Sendable {
        case region
        case fullScreen
        case lastRegion
        case window
    }

    /// Runs a capture on behalf of an automation and reports what it produced.
    ///
    /// Destinations are forced for this one capture: the caller says whether it
    /// wants a file and whether it wants a link, so a Shortcut gets a
    /// predictable result no matter how the pipeline happens to be configured.
    func capture(
        area: IntentCaptureArea,
        saveToFile: Bool = true,
        upload: Bool = false
    ) async -> CaptureOutcome? {
        // Same rule as the hotkeys: a second overlay would orphan the first.
        guard !isCapturing else { return nil }
        isCapturing = true
        defer { isCapturing = false }
        noteCapturedApp()
        var destinations: [String] = []
        if saveToFile { destinations.append("localFile") }
        if upload,
           let option = UploadService.shared.firstReadyUploadDestination(),
           let name = option.workflowDestinationName {
            destinations.append(name)
        }

        switch area {
        case .region:     return await runOverlayCapture(destinations: destinations, awaitUpload: upload)
        case .window:     return await runWindowPicker(destinations: destinations, awaitUpload: upload)
        case .fullScreen: return await runFullScreenCapture(destinations: destinations, awaitUpload: upload)
        case .lastRegion: return await runLastRegionCapture(destinations: destinations, awaitUpload: upload)
        }
    }

    /// Picks a region and decodes the codes inside it.
    func scanCodes() async throws -> [QRCodeTool.Barcode] {
        guard !isCapturing else { return [] }
        isCapturing = true
        defer { isCapturing = false }
        guard let image = await pickRegionImage() else { return [] }
        return try await QRCodeTool.decode(image)
    }
}
