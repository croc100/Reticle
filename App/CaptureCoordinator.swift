import AppKit
import CoreGraphics
import Defaults
import ReticleCapture
import ReticleCore
import ReticleEffects
import ReticleOverlay
import ReticlePipeline
import ReticleUploaders
import ReticleVision
import Foundation

/// Top-level coordinator — owns the full ShareX-style capture flow.
@MainActor
final class CaptureCoordinator: ObservableObject {

    // MARK: - Dependencies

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

    func captureWithOverlay()                   { Task { await runOverlayCapture()           } }
    func captureFullScreen()                    { Task { await runFullScreen()               } }
    func captureLastRegion()                    { Task { await runLastRegion()               } }
    func captureWindowPicker()                  { Task { await runWindowPicker()             } }
    func captureSavedRegion(id: UUID)           { Task { await runSavedRegion(id: id)        } }
    func captureScroll()                        { Task { await runScrollCapture()            } }
    func captureDisplay(displayID: CGDirectDisplayID) { Task { await runDisplayCapture(displayID: displayID) } }
    func openForEditing()                             { Task { await runEditorMode()                        } }
    func runWorkflow(profileID: UUID)                 { Task { await runWorkflowProfile(id: profileID)      } }
    func scanQRCode()                                 { Task { await runQRScan()                            } }

    // MARK: - Overlay flow

    private func runOverlayCapture(profileDestinations: [String]? = nil) async {
        do {
            await applyDelay()

            let (displays, scWindows) = try await provider.fetchContent()
            guard !displays.isEmpty else { return }

            var backgrounds: [(frame: CGRect, image: CGImage)] = []
            for display in displays {
                let shot = try await capturer.capture(mode: .fullScreen(displayID: display.displayID))
                backgrounds.append((frame: display.frame, image: shot.image))
            }

            let result = await overlay.show(backgrounds: backgrounds, scWindows: scWindows)
            guard case .captured(let image, let sourceRect, let scale) = result else { return }

            // Persist for Last Region
            Defaults[.lastCaptureRect] = StoredRect(sourceRect)

            // ⌘C / ⌘S in the overlay override the destinations for this one capture.
            let destinations = overlay.finishIntent.forcedDestinations ?? profileDestinations

            await finalize(image: image, sourceRect: sourceRect, scaleFactor: scale, profileDestinations: destinations)

        } catch { showError(error) }
    }

    // MARK: - QR / barcode scan

    /// Picks a region the way a capture does, then decodes it instead of
    /// running the output pipeline — nothing is saved or uploaded.
    private func runQRScan() async {
        do {
            let (displays, scWindows) = try await provider.fetchContent()
            guard !displays.isEmpty else { return }

            var backgrounds: [(frame: CGRect, image: CGImage)] = []
            for display in displays {
                let shot = try await capturer.capture(mode: .fullScreen(displayID: display.displayID))
                backgrounds.append((frame: display.frame, image: shot.image))
            }

            let result = await overlay.show(backgrounds: backgrounds, scWindows: scWindows)
            guard case .captured(let image, _, _) = result else { return }

            let codes = try await QRCodeTool.decode(image)
            QRCodePanel.shared.show(decoded: codes)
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
        case "fullScreen": await runFullScreen(profileDestinations: overrideDestinations)
        default:           await runOverlayCapture(profileDestinations: overrideDestinations)
        }
    }

    // MARK: - Editor mode

    /// Opens the editor pre-loaded with an already-captured CGImage.
    /// Used by the thumbnail "Open in Editor" context-menu item.
    private func openEditorForImage(_ image: CGImage) async {
        // Guess scale: most captures are @2x; exact value isn't critical for editing.
        let scale: CGFloat = 2.0
        let editorResult = await overlay.showEditor(image: image, scaleFactor: scale)
        guard case .captured(let edited, let sourceRect, let sf) = editorResult else { return }
        await finalize(image: edited, sourceRect: sourceRect, scaleFactor: sf)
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
        await finalize(image: image, sourceRect: sourceRect, scaleFactor: scaleFactor)
    }

    // MARK: - Per-display capture

    private func runDisplayCapture(displayID: CGDirectDisplayID) async {
        do {
            await applyDelay()
            let shot = try await capturer.capture(mode: .fullScreen(displayID: displayID))
            await finalize(image: shot.image, sourceRect: shot.sourceRect, scaleFactor: shot.scaleFactor)
        } catch { showError(error) }
    }

    // MARK: - Full-screen flow

    private func runFullScreen(profileDestinations: [String]? = nil) async {
        do {
            await applyDelay()
            let shot = try await capturer.capture(mode: .fullScreen(displayID: CGMainDisplayID()))
            await finalize(image: shot.image, sourceRect: shot.sourceRect, scaleFactor: shot.scaleFactor, profileDestinations: profileDestinations)
        } catch { showError(error) }
    }

    // MARK: - Last Region

    private func runLastRegion() async {
        guard let stored = Defaults[.lastCaptureRect] else {
            // No previous region → fall back to overlay
            await runOverlayCapture()
            return
        }
        do {
            await applyDelay()
            let shot = try await capturer.capture(mode: .region(stored.cgRect))
            await finalize(image: shot.image, sourceRect: shot.sourceRect, scaleFactor: shot.scaleFactor)
        } catch { showError(error) }
    }

    // MARK: - Window Picker

    private func runWindowPicker(profileDestinations: [String]? = nil) async {
        do {
            await applyDelay()
            let (displays, scWindows) = try await provider.fetchContent()
            guard !displays.isEmpty else { return }

            var backgrounds: [(frame: CGRect, image: CGImage)] = []
            for display in displays {
                let shot = try await capturer.capture(mode: .fullScreen(displayID: display.displayID))
                backgrounds.append((frame: display.frame, image: shot.image))
            }

            let result = await overlay.show(backgrounds: backgrounds, scWindows: scWindows, windowPickerMode: true)
            guard case .captured(let image, let sourceRect, let scale) = result else { return }

            Defaults[.lastCaptureRect] = StoredRect(sourceRect)
            await finalize(image: image, sourceRect: sourceRect, scaleFactor: scale, profileDestinations: profileDestinations)
        } catch { showError(error) }
    }

    // MARK: - Scroll Capture

    private func runScrollCapture() async {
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

            let scale = NSScreen.main?.backingScaleFactor ?? 2.0
            let scroller = ScrollCapturer()
            let image    = try await scroller.capture(window: window, scrollToTop: true)

            await finalize(image: image, sourceRect: window.frame, scaleFactor: scale)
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

    // MARK: - Shared finalize

    private let maskRenderer = MaskRenderer()

    private func finalize(image: CGImage, sourceRect: CGRect, scaleFactor: CGFloat, profileDestinations: [String]? = nil) async {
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
            let masks = Defaults[.staticMasks].filter(\.enabled)
            let maskedImage: CGImage
            if masks.isEmpty {
                maskedImage = image
            } else {
                maskedImage = try maskRenderer.render(
                    image: image, masks: masks, scaleFactor: scaleFactor)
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
            if optSet.contains(.imageBorder)   { afterCaptureTasks.append(ImageBorderTask())    }
            if optSet.contains(.watermark)     { afterCaptureTasks.append(WatermarkTask())      }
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
                PinToScreenPanel.pin(image: finalImage)
            }

            // Uploads — one service, one completion path, for every destination.
            UploadService.shared.uploadImage(
                finalImage,
                filename: ctx.outputURLs.first?.lastPathComponent ?? "screenshot.png",
                options: optSet,
                historyID: histItem.id)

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

            if optSet.contains(.ocr) {
                Task {
                    let langs = Defaults[.ocrLanguages]
                    do {
                        let text = try await OCRProcessor(languages: langs).recognizeText(in: finalImage)
                        OCRResultPanel.shared.show(text: text)
                    } catch {
                        OCRResultPanel.shared.show(text: "OCR failed: \(error.localizedDescription)")
                    }
                }
            }

        } catch { showError(error) }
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
        let name = Defaults[.captureSoundName]
        NSSound(named: name.isEmpty ? "Grab" : name)?.play()
    }

    private func showError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Capture failed"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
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
