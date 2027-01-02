import AppKit
import Combine
import SwiftUI
import CoreGraphics
import ScreenCaptureKit
import ReticleCapture
import ReticleCore

// MARK: - Result type

public enum OverlayResult: Sendable {
    case captured(image: CGImage, sourceRect: CGRect, scaleFactor: CGFloat)
    case cancelled
}

// MARK: - Controller

@MainActor
public final class OverlayWindowController {
    private var windows: [OverlayNSWindow] = []
    private var overlayViews: [OverlayView] = []
    private var toolbarHostingView: NSView?
    private var helpHostingView: NSView?
    private var continuation: CheckedContinuation<OverlayResult, Never>?
    private var viewModel = OverlayViewModel()
    private var helpObserver: AnyCancellable?
    private var toolObserver: AnyCancellable?

    /// What the user asked for when they finished — Done runs the pipeline,
    /// ⌘C and ⌘S short-circuit it.  Read it after ``show(backgrounds:)`` returns.
    public private(set) var finishIntent: CaptureIntent = .pipeline

    public init() {}

    // MARK: - Public API

    public func show(
        backgrounds: [(frame: CGRect, image: CGImage)],
        scWindows: [SCWindow] = [],
        windowPickerMode: Bool = false
    ) async -> OverlayResult {
        await withCheckedContinuation { cont in
            self.continuation = cont
            self.present(backgrounds: backgrounds, scWindows: scWindows, windowPickerMode: windowPickerMode)
        }
    }

    /// Open an existing image for annotation editing.
    /// The overlay is presented as a regular (non-fullscreen) window.
    /// The full image area is pre-selected so annotation tools work immediately.
    public func showEditor(image: CGImage, scaleFactor: CGFloat = 1) async -> OverlayResult {
        await withCheckedContinuation { cont in
            self.continuation = cont
            self.presentEditor(image: image, scaleFactor: scaleFactor)
        }
    }

    // MARK: - Present (Editor)

    private func presentEditor(image: CGImage, scaleFactor: CGFloat) {
        let ptW = CGFloat(image.width)  / scaleFactor
        let ptH = CGFloat(image.height) / scaleFactor

        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            tearDown(result: .cancelled)
            return
        }
        // The toolbar is wider than most images, so it gets a strip of the screen
        // above the window instead of a place inside it.
        let visible = screen.visibleFrame
        let space = CGSize(width: visible.width * 0.9, height: visible.height - Self.toolbarStrip - 48)
        let fitScale = min(1, space.width / ptW, space.height / ptH)
        let imageSize = NSSize(width: (ptW * fitScale).rounded(), height: (ptH * fitScale).rounded())
        // Room for the shortcut help around a small image.
        let content = NSSize(width: max(imageSize.width, 560), height: max(imageSize.height, 360))

        let window = NSWindow(
            contentRect: NSRect(
                x: (visible.midX - content.width / 2).rounded(),
                y: (visible.minY + (visible.height - Self.toolbarStrip - 28 - content.height) / 2).rounded(),
                width: content.width, height: content.height),
            // Fixed size: annotations are stored in view points, so resizing
            // the window would move them relative to the image.
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered, defer: false
        )
        window.backgroundColor = .underPageBackgroundColor
        window.title = "Edit Image — Reticle"
        window.isReleasedWhenClosed = false

        viewModel = OverlayViewModel()
        viewModel.isEditor = true
        viewModel.activeTool = .arrow
        finishIntent = .pipeline
        viewModel.onDone   = { [weak self] in self?.handleDone() }
        viewModel.onCancel = { [weak self] in self?.finish(with: .cancelled) }

        let view = OverlayView(backgroundImage: image, scaleFactor: scaleFactor)
        view.delegate = self
        view.viewModel = viewModel
        view.frame = NSRect(
            x: ((content.width - imageSize.width) / 2).rounded(),
            y: ((content.height - imageSize.height) / 2).rounded(),
            width: imageSize.width, height: imageSize.height)
        window.contentView!.addSubview(view)
        window.makeFirstResponder(view)

        // Pre-select the entire image so annotation tools are immediately active
        // (the view's size, not the image's: a large image is shown scaled down).
        viewModel.selectionRect = view.bounds

        let strip = NSPanel(
            contentRect: NSRect(
                x: visible.minX, y: visible.maxY - Self.toolbarStrip,
                width: visible.width, height: Self.toolbarStrip),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        strip.backgroundColor = .clear
        strip.isOpaque = false
        strip.hasShadow = false
        strip.isReleasedWhenClosed = false
        addToolbar(to: strip, screen: nil, helpIn: window)

        window.makeKeyAndOrderFront(nil)
        window.addChildWindow(strip, ordered: .above)
        editorToolbar = strip
        NSApp.activate(ignoringOtherApps: true)

        overlayViews.append(view)
        editorWindow = window
        editorScale = scaleFactor

        // The close button has to end the edit.  Without this the caller waited
        // forever, and every later capture was refused as "already capturing".
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.finishIntent = self.viewModel.finishIntent
                self.tearDown(result: .cancelled)
            }
        }
    }

    /// Height for the tools, their options and the shadow around them.
    private static let toolbarStrip: CGFloat = 160
    private var editorToolbar: NSPanel?
    private var editorWindow: NSWindow?
    private var editorScale: CGFloat?
    private var closeObserver: NSObjectProtocol?

    // MARK: - Present

    private func present(backgrounds: [(frame: CGRect, image: CGImage)], scWindows: [SCWindow], windowPickerMode: Bool = false) {
        viewModel = OverlayViewModel()
        finishIntent = .pipeline
        viewModel.windowPickerMode = windowPickerMode
        let pickable = PickableWindows.among(scWindows)
        viewModel.onDone   = { [weak self] in self?.handleDone() }
        viewModel.onCancel = { [weak self] in self?.finish(with: .cancelled) }

        let cursorScreen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
                           ?? NSScreen.main

        for (frame, image) in backgrounds {
            let scale = NSScreen.screens.first(where: { $0.frame == frame })?.backingScaleFactor ?? 2.0
            let window = OverlayNSWindow(frame: frame)
            let view = OverlayView(backgroundImage: image, scaleFactor: scale)
            view.scWindows = pickable
            view.delegate = self
            view.viewModel = viewModel
            view.frame = window.contentView!.bounds
            view.autoresizingMask = [.width, .height]
            window.contentView!.addSubview(view)
            window.makeFirstResponder(view)
            window.makeKeyAndOrderFront(nil)
            windows.append(window)
            overlayViews.append(view)

            // Toolbar not shown in window-picker mode (click-to-capture, no annotation)
            if !windowPickerMode, frame == cursorScreen?.frame ?? frame {
                addToolbar(to: window, screen: NSScreen.screens.first(where: { $0.frame == frame }))
            }
        }
        guard !windows.isEmpty else {
            tearDown(result: .cancelled)
            return
        }
        NSCursor.crosshair.set()
    }

    // MARK: - Toolbar

    private func addToolbar(to window: NSWindow, screen: NSScreen?, helpIn helpWindow: NSWindow? = nil) {
        let safeTop: CGFloat = screen?.safeAreaInsets.top ?? 0
        let w = window.contentView!.bounds.width
        let h = window.contentView!.bounds.height

        let toolbarView = OverlayToolbarView(vm: viewModel, isNarrow: w < OverlayToolbarView.fullWidth)
        let hosting = ToolbarHostingView(rootView: toolbarView)
        hosting.wantsLayer = true

        // Temporarily place offscreen so SwiftUI can compute intrinsic size
        hosting.frame = NSRect(x: 0, y: h + 300, width: w, height: 200)
        window.contentView!.addSubview(hosting)
        hosting.layoutSubtreeIfNeeded()

        let fit = hosting.fittingSize
        let toolbarW = fit.width > 10 ? fit.width : min(w - 40, 900)
        let toolbarH = fit.height > 10 ? fit.height : 72
        let startX   = ((w - toolbarW) / 2).rounded()
        let finalY   = h - safeTop - toolbarH - 4
        let startY   = h + toolbarH

        hosting.frame = NSRect(x: startX, y: startY, width: toolbarW, height: toolbarH)
        hosting.autoresizingMask = [.minXMargin, .maxXMargin]
        toolbarHostingView = hosting

        addShortcutHelp(to: helpWindow ?? window)
        // `@Published` reports before the change, so wait for the view to follow.
        toolObserver = viewModel.$activeTool.dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.fitToolbar() }

        // Dock-like spring slide-in (overshoot cubic bezier)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.55
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.34, 1.56, 0.64, 1.0)
            ctx.allowsImplicitAnimation = true
            hosting.animator().frame.origin.y = finalY
        }
    }

    /// Keeps the toolbar's top edge and middle in place when its options change.
    private func fitToolbar() {
        guard let toolbar = toolbarHostingView else { return }
        toolbar.layoutSubtreeIfNeeded()
        let size = toolbar.fittingSize
        guard size.width > 10, size.height > 10, size != toolbar.frame.size else { return }
        toolbar.frame = NSRect(
            x: (toolbar.frame.midX - size.width / 2).rounded(), y: toolbar.frame.maxY - size.height,
            width: size.width, height: size.height)
    }

    /// The cheat sheet lives in its own hosting view so toggling it never
    /// resizes the toolbar, which is laid out from its fitting size.
    private func addShortcutHelp(to window: NSWindow) {
        guard let contentView = window.contentView else { return }
        let hosting = NSHostingView(rootView: ShortcutHelpView(vm: viewModel))
        hosting.frame = NSRect(
            origin: .zero,
            size: hosting.fittingSize == .zero ? NSSize(width: 520, height: 320) : hosting.fittingSize)
        hosting.setFrameOrigin(NSPoint(
            x: ((contentView.bounds.width - hosting.frame.width) / 2).rounded(),
            y: ((contentView.bounds.height - hosting.frame.height) / 2).rounded()))
        hosting.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin]
        hosting.isHidden = true
        contentView.addSubview(hosting)
        helpHostingView = hosting

        helpObserver = viewModel.$showsShortcutHelp
            .removeDuplicates()
            .sink { [weak hosting] showing in hosting?.isHidden = !showing }
    }

    // MARK: - Done

    private func handleDone() {
        for view in overlayViews {
            if view.viewModel?.selectionRect != nil {
                view.requestFinish()
                return
            }
        }
        // No selection — nothing to do
    }

    // MARK: - Finish

    private func finish(with result: OverlayResult) {
        finishIntent = viewModel.finishIntent
        helpObserver = nil
        // Slide toolbar out
        if let th = toolbarHostingView {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.2
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                let target = th.superview?.bounds.height ?? 0
                th.animator().frame.origin.y = target
            }, completionHandler: { [weak self] in
                self?.tearDown(result: result)
            })
        } else {
            tearDown(result: result)
        }
    }

    private func tearDown(result: OverlayResult) {
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = nil
        helpObserver = nil
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        if let editorToolbar {
            editorWindow?.removeChildWindow(editorToolbar)
            editorToolbar.orderOut(nil)
        }
        editorToolbar = nil
        if NSColorPanel.sharedColorPanelExists {
            NSColorPanel.shared.close()
            NSColorPanel.shared.level = .floating
        }
        editorWindow?.orderOut(nil)
        editorWindow = nil
        editorScale = nil
        overlayViews.forEach { $0.stopAnimations() }
        overlayViews.removeAll()
        toolbarHostingView = nil
        toolObserver = nil
        NSCursor.arrow.set()
        continuation?.resume(returning: result)
        continuation = nil
    }
}

// MARK: - OverlayViewDelegate

extension OverlayWindowController: OverlayViewDelegate {
    func overlayView(_ view: OverlayView, didFinish image: CGImage,
                     sourceRect: CGRect, scaleFactor: CGFloat) {
        // The editor may show a large image scaled down, which says nothing about
        // the resolution it was captured at.
        finish(with: .captured(image: image, sourceRect: sourceRect,
                               scaleFactor: editorScale ?? scaleFactor))
    }

    func overlayViewDidCancel(_ view: OverlayView) {
        finish(with: .cancelled)
    }
}

/// Takes a click while the image has the keyboard, instead of only waking up.
private final class ToolbarHostingView: NSHostingView<OverlayToolbarView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - NSWindow subclass

private final class OverlayNSWindow: NSWindow {
    init(frame: CGRect) {
        super.init(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.maximumWindow)))
        backgroundColor = .clear; isOpaque = false; hasShadow = false
        ignoresMouseEvents = false; acceptsMouseMovedEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    }
    override var canBecomeKey: Bool  { true }
    override var canBecomeMain: Bool { true }
}
