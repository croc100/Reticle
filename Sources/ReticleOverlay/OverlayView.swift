import AppKit
import Combine
import CoreImage
import ReticleCapture
import ReticleCore
import ScreenCaptureKit
import UniformTypeIdentifiers

// MARK: - Delegate

@MainActor
protocol OverlayViewDelegate: AnyObject {
    func overlayView(_ view: OverlayView, didFinish image: CGImage,
                     sourceRect: CGRect, scaleFactor: CGFloat)
    func overlayViewDidCancel(_ view: OverlayView)
}

// MARK: - OverlayView

/// Not final, so a test can record which areas are asked to redraw.
class OverlayView: NSView {

    weak var delegate: OverlayViewDelegate?
    var viewModel: OverlayViewModel? {
        didSet {
            // Mouse moves only redraw what follows the cursor, so a change made in
            // the toolbar has to ask for its own redraw.
            modelObserver = viewModel?.objectWillChange.sink { [weak self] _ in self?.needsDisplay = true }
        }
    }
    private var modelObserver: AnyCancellable?
    var scWindows: [SCWindow] = []

    private var baseCGImage: CGImage
    private var scaleFactor: CGFloat = 2.0

    private var dragStart: NSPoint?
    private var inProgressAnnotation: Annotation?
    private var liveSelectionRect: NSRect?
    private var hoveredWindowRect: NSRect?
    private var mousePos: NSPoint = .zero
    private var selectedAnnotation: Annotation?
    /// Multi-select set — populated by Shift+click in the select tool.
    private var selectedAnnotations: Set<ObjectIdentifier> = []
    private var moveOrigin: NSPoint?
    private var dragDidPushUndo = false
    private var activeHandle: Int?   // 0-7 = rect handle index, 10-11 = line endpoint index
    private var hoveredHandle: Int? = nil  // index of handle under cursor (for hover glow)

    // Freehand / Polygon region
    /// Saves the window rect that was hovered at mouseDown so mouseUp can use it for single-click capture.
    private var clickedWindowRect: NSRect? = nil
    private var freehandPoints: [NSPoint] = []
    private var isPolygonMode: Bool = false   // true = click-to-add-point; false = drag-to-draw
    private var editingTextField: NSTextField?
    private var eraserDidPushUndo = false
    private var editingObserver: NSObjectProtocol?
    /// The dark backing behind the text being typed.
    private var editingBox: NSBox?

    /// ShareX-style look-and-feel options, read once when the overlay opens.
    private let options = RegionCaptureOptions.current
    /// False while the cursor is on another display's overlay, so this one stops
    /// drawing a stale crosshair and loupe.
    private var mouseInside = false
    /// Dash phase of the animated ("marching ants") selection border.
    private var antsPhase: CGFloat = 0
    private var antsTimer: Timer?

    /// Identifies one rendered blur/pixellate output.
    ///
    /// `baseCGImage` is fixed for the overlay's lifetime, so a render stays
    /// valid as long as the annotation's geometry and strength are unchanged.
    private struct EffectKey: Hashable {
        let annotation: ObjectIdentifier
        let rect: CGRect
        let strength: CGFloat
        let scale: CGFloat
    }

    /// Rendered blur/pixellate output, reused across redraws.
    ///
    /// `draw(_:)` runs on every mouse move, and both effects re-ran their Core
    /// Image filter from scratch each time, for every such annotation on
    /// screen — so hovering with three blurs placed meant three Gaussian blurs
    /// per frame over pixels that had not changed.
    private var effectCache: [EffectKey: CGImage] = [:]
    /// Keys touched by the current `draw(_:)`, used to prune the cache so a
    /// dragged annotation does not leave a render behind on every frame.
    private var effectKeysThisFrame: Set<EffectKey> = []

    init(backgroundImage: CGImage, scaleFactor: CGFloat) {
        self.baseCGImage = backgroundImage
        self.scaleFactor = scaleFactor
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    /// The first click on a second display's overlay must start a selection,
    /// not just make that window key.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: - Mouse tracking across displays

    // `mouseMoved` normally reaches only the key window, so overlays on other displays
    // never saw the cursor: no crosshair, no loupe, no window highlight there. An
    // always-active tracking area delivers moves to every display's overlay.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
            owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) {
        mouseInside = true
        // Keyboard (Esc, Enter, arrows) follows the display the cursor is on.
        if window?.isKeyWindow == false, editingTextField == nil {
            window?.makeKey()
            window?.makeFirstResponder(self)
        }
        mousePos = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        mouseInside = false
        hoveredWindowRect = nil
        needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { stopAnimations(); return }
        if let w = window {
            let p = w.mouseLocationOutsideOfEventStream
            mouseInside = w.contentView.map { $0.bounds.contains($0.convert(p, from: nil)) } ?? false
            mousePos = convert(p, from: nil)
        }
        startAnimationsIfNeeded()
    }

    // MARK: - Marching ants

    private func startAnimationsIfNeeded() {
        guard options.animatedBorder, antsTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 20.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.antsPhase = (self.antsPhase + 1).truncatingRemainder(dividingBy: 8)
                // Only repaint the border, and only when there is one on screen.
                if let border = self.borderedRect {
                    self.redraw(from: border.insetBy(dx: -2, dy: -2), leaving: border.insetBy(dx: 2, dy: 2))
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        antsTimer = timer
    }

    /// Stops the border animation timer. Called when the overlay is torn down.
    func stopAnimations() {
        antsTimer?.invalidate()
        antsTimer = nil
    }

    // MARK: - Partial redraws
    //
    // The frozen screen is up to 15 million pixels. Painting all of them for every
    // mouse move is what made selecting lag on large displays.

    /// The rect drawn with an animated border, if any.
    private var borderedRect: NSRect? {
        if let sel = viewModel?.selectionRect ?? liveSelectionRect, sel.width > 2, sel.height > 2 { return sel }
        guard viewModel?.activeTool == .region else { return nil }
        return hoveredWindowRect.map(toViewRect)
    }

    private func redraw(_ area: NSRect) {
        let visible = area.intersection(bounds)
        guard !visible.isEmpty else { return }
        // Whole pixels: the dim is see-through, and an edge drawn twice would show.
        setNeedsDisplay(backingAlignedRect(visible, options: .alignAllEdgesOutward))
    }

    /// Redraws `outer` except for `inner`, which has to lie inside it.
    private func redraw(from outer: NSRect, leaving inner: NSRect) {
        guard !inner.isEmpty else { redraw(outer); return }
        redraw(NSRect(x: outer.minX, y: outer.minY, width: outer.width, height: inner.minY - outer.minY))
        redraw(NSRect(x: outer.minX, y: inner.maxY, width: outer.width, height: outer.maxY - inner.maxY))
        redraw(NSRect(x: outer.minX, y: inner.minY, width: inner.minX - outer.minX, height: inner.height))
        redraw(NSRect(x: inner.maxX, y: inner.minY, width: outer.maxX - inner.maxX, height: inner.height))
    }

    /// Redraws what differs between two states of a selection being dragged.
    private func redrawSelection(from old: NSRect?, to new: NSRect) {
        let old = old ?? new
        // Further than the handles reach from the edge they sit on.
        let reach: CGFloat = 6
        redraw(from: old.union(new).insetBy(dx: -reach, dy: -reach),
               leaving: old.intersection(new).insetBy(dx: reach, dy: reach))
        if options.showInfo {
            for rect in [old, new] {
                redraw(sizeLabel(for: rect, showCoords: true).frame.insetBy(dx: -2, dy: -2))
            }
        }
    }

    /// Everything drawn relative to the cursor.
    private func cursorAreas() -> [NSRect] {
        guard let vm = viewModel, vm.activeTool == .region, mouseInside else { return [] }
        var areas: [NSRect] = []
        if options.showScreenCrosshair {
            areas.append(NSRect(x: 0, y: mousePos.y - 2, width: bounds.width, height: 4))
            areas.append(NSRect(x: mousePos.x - 2, y: 0, width: 4, height: bounds.height))
        }
        if vm.selectionRect == nil, options.showMagnifier || options.showInfo {
            areas.append(loupeLayout(at: mousePos).frame.insetBy(dx: -4, dy: -4))
        }
        return areas
    }

    /// ShareX-style selection outline: black line with white dashes running over it.
    private func strokeSelectionBorder(_ rect: NSRect, ctx: CGContext) {
        let r = rect.insetBy(dx: 0.5, dy: 0.5)
        ctx.saveGState()
        ctx.setLineWidth(1)
        if options.animatedBorder {
            ctx.setStrokeColor(NSColor.black.cgColor)
            ctx.stroke(r)
            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setLineDash(phase: antsPhase, lengths: [4, 4])
            ctx.stroke(r)
        } else {
            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setLineWidth(1.5)
            ctx.stroke(rect.insetBy(dx: 0.75, dy: 0.75))
        }
        ctx.restoreGState()
    }

    func requestFinish() {
        // Text still being typed is part of the picture.
        if editingTextField != nil { window?.makeFirstResponder(self) }
        guard let vm = viewModel, let sel = vm.selectionRect else { return }
        // Apply crop if the user set one
        let effectiveSel: NSRect
        if let crop = vm.cropRect {
            let intersection = crop.intersection(sel)
            effectiveSel = intersection.isEmpty ? sel : intersection
        } else {
            effectiveSel = sel
        }
        // Derive scale from actual image/view ratio rather than the stored scaleFactor.
        // On non-standard HiDPI configurations (e.g. "More Space" mode on MacBook Pro)
        // NSScreen.backingScaleFactor ≠ image.width / view.width, causing coordinate drift.
        let effectiveSF = bounds.width > 0 ? CGFloat(baseCGImage.width) / bounds.width : scaleFactor
        guard let final = vm.renderFinalImage(baseCGImage: baseCGImage,
                                              selectionRect: effectiveSel,
                                              scaleFactor: effectiveSF) else { return }
        delegate?.overlayView(self, didFinish: final, sourceRect: toScreen(effectiveSel), scaleFactor: effectiveSF)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext,
              let vm = viewModel else { return }

        effectKeysThisFrame.removeAll(keepingCapacity: true)

        drawBackground(in: ctx)

        let displaySel = vm.selectionRect ?? liveSelectionRect
        if let sel = displaySel, sel.width > 2, sel.height > 2 {
            dim(outside: sel)
            strokeSelectionBorder(sel, ctx: ctx)
            drawHandles(sel, ctx: ctx)
            if options.showInfo { drawSizeLabel(sel, showCoords: true) }
        } else if let win = hoveredWindowRect, vm.activeTool == .region {
            let winView = toViewRect(win)   // AppKit screen coords → flipped view coords
            dim(outside: winView)
            strokeSelectionBorder(winView, ctx: ctx)
            if options.showInfo { drawSizeLabel(winView) }
        } else {
            dim(outside: nil)
        }

        // Collect spotlights separately — drawn as a unified overlay at end
        let spotlights = vm.annotations.compactMap { $0 as? SpotlightAnnotation }
        for ann in vm.annotations where !(ann is SpotlightAnnotation) { drawAnnotation(ann) }
        // Draw in-progress annotation only if it is NOT already in vm.annotations (avoids double-draw)
        if let ip = inProgressAnnotation, !(ip is SpotlightAnnotation),
           !vm.annotations.contains(where: { $0 === ip }) { drawAnnotation(ip) }

        // Spotlight overlay (dark with holes)
        var allSpotlights = spotlights
        if let sp = inProgressAnnotation as? SpotlightAnnotation { allSpotlights.append(sp) }
        if !allSpotlights.isEmpty { drawSpotlightOverlay(allSpotlights) }

        // Crop preview overlay
        if let crop = vm.cropRect, !crop.isEmpty {
            if let sel = vm.selectionRect {
                NSGraphicsContext.saveGraphicsState()
                let dimPath = NSBezierPath(rect: sel)
                dimPath.append(NSBezierPath(rect: crop))
                dimPath.windingRule = .evenOdd
                NSColor.black.withAlphaComponent(0.4).setFill()
                dimPath.fill()
                NSGraphicsContext.restoreGraphicsState()
            }
            NSColor.systemYellow.setStroke()
            let cropPath = NSBezierPath(rect: crop)
            cropPath.lineWidth = 2
            cropPath.setLineDash([6, 4], count: 2, phase: 0)
            cropPath.stroke()
        }

        if vm.activeTool == .region, mouseInside {
            // Screen-wide crosshair (ShareX: "Show screen wide crosshair", off by default)
            if options.showScreenCrosshair {
                ctx.saveGState()
                ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.5).cgColor)
                ctx.setLineWidth(0.5); ctx.beginPath()
                ctx.move(to: .init(x: 0, y: mousePos.y))
                ctx.addLine(to: .init(x: bounds.width, y: mousePos.y))
                ctx.move(to: .init(x: mousePos.x, y: 0))
                ctx.addLine(to: .init(x: mousePos.x, y: bounds.height))
                ctx.strokePath()
                ctx.restoreGState()
            }

            // Magnifier loupe (before final selection)
            if vm.selectionRect == nil, options.showMagnifier || options.showInfo {
                drawMagnifier(at: mousePos, in: ctx)
            }
        }

        // Freehand / Polygon region drawing
        if vm.activeTool == .freehand, !freehandPoints.isEmpty {
            drawFreehandOverlay(ctx: ctx)
        }

        // Selection handles for the currently selected annotation (select tool)
        if vm.activeTool == .select {
            // Draw multi-select highlight for all selected annotations
            if !selectedAnnotations.isEmpty {
                for ann in vm.annotations where selectedAnnotations.contains(ObjectIdentifier(ann)) {
                    drawMultiSelectHighlight(for: ann, in: ctx)
                }
            }
            if let sel = selectedAnnotation {
                drawSelectionHandles(for: sel, in: ctx)
            }
        }

        // Keep only what this frame actually drew, so the cache tracks what is
        // on screen instead of accumulating a render per drag frame.
        if effectCache.count != effectKeysThisFrame.count {
            effectCache = effectCache.filter { effectKeysThisFrame.contains($0.key) }
        }
    }

    /// Dims the view outside `hole`, or all of it when `hole` is nil.
    ///
    /// An even-odd path so the dim covers only the pixels that stay dark.
    /// Filling the whole view and then painting the background back over the
    /// selection drew the selected pixels three times, on every frame.
    private func dim(outside hole: NSRect?) {
        guard options.dimStrength > 0 else { return }
        let shade = NSColor.black.withAlphaComponent(options.dimStrength)
        guard let hole, !hole.isEmpty else {
            shade.setFill()
            NSBezierPath(rect: bounds).fill()
            return
        }
        let path = NSBezierPath(rect: bounds)
        path.append(NSBezierPath(rect: hole))
        path.windingRule = .evenOdd
        shade.setFill()
        path.fill()
    }

    // CGImage from CIImage(cvPixelBuffer:) has row 0 at the BOTTOM (CG / CIImage convention).
    // In an isFlipped NSView, ctx.draw() would put row 0 at the visual top → upside-down.
    // Fix: cancel the view's flip (translate+scale) so the context is back to CG convention
    // (y=0=bottom), then draw. The pre-existing device-space clip from `clip` is unaffected.
    private func drawBackground(in ctx: CGContext, clippedTo clip: CGRect? = nil) {
        ctx.saveGState()
        if let clip { ctx.clip(to: clip) }
        let h = bounds.height
        ctx.translateBy(x: 0, y: h)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(baseCGImage, in: CGRect(origin: .zero, size: bounds.size))
        ctx.restoreGState()
    }

    private func drawAnnotation(_ ann: Annotation) {
        if let blur = ann as? BlurAnnotation      { drawBlur(blur);     return }
        if let pix  = ann as? PixelateAnnotation  { drawPixelate(pix);  return }
        if let mag  = ann as? MagnifyAnnotation   { drawMagnify(mag);   return }
        ann.drawRotated(in: bounds)
    }

    private func drawBlur(_ ann: BlurAnnotation) {
        guard ann.rect.width > 4, ann.rect.height > 4 else { return }
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        let key = EffectKey(annotation: ObjectIdentifier(ann), rect: ann.rect,
                            strength: ann.radius, scale: scaleFactor)
        effectKeysThisFrame.insert(key)
        if let cached = effectCache[key] {
            drawCGImageFlipped(cached, in: ann.rect, ctx: ctx)
            return
        }

        // Expand source crop by radius so CIGaussianBlur has real neighbours at all edges.
        let r = ann.pixelRadius(scale: scaleFactor)
        let pr  = pixelRect(ann.rect)
        let imgBounds = CGRect(x: 0, y: 0, width: CGFloat(baseCGImage.width),
                               height: CGFloat(baseCGImage.height))
        let expanded  = pr.insetBy(dx: -r, dy: -r).intersection(imgBounds)
        guard !expanded.isEmpty, let cropped = baseCGImage.cropping(toBottomLeft: expanded) else { return }

        // Repeating the edge keeps the result solid. Left alone it fades out at the edge
        // of the crop, and what it should hide shows through.
        let ci = CIImage(cgImage: cropped).clampedToExtent()
        guard let f = CIFilter(name: "CIGaussianBlur") else { return }
        f.setValue(ci, forKey: kCIInputImageKey)
        f.setValue(r, forKey: kCIInputRadiusKey)
        guard let out = f.outputImage else { return }

        // The region we actually want is pr relative to expanded's origin.
        let innerRect = CGRect(x: pr.minX - expanded.minX,
                               y: pr.minY - expanded.minY,
                               width: pr.width, height: pr.height)
        guard let cg = OverlayViewModel.ciContext.createCGImage(out, from: innerRect) else { return }
        effectCache[key] = cg
        drawCGImageFlipped(cg, in: ann.rect, ctx: ctx)
    }

    private func drawPixelate(_ ann: PixelateAnnotation) {
        guard ann.rect.width > 4, ann.rect.height > 4 else { return }
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        let key = EffectKey(annotation: ObjectIdentifier(ann), rect: ann.rect,
                            strength: ann.pixelSize, scale: scaleFactor)
        effectKeysThisFrame.insert(key)
        if let cached = effectCache[key] {
            drawCGImageFlipped(cached, in: ann.rect, ctx: ctx)
            return
        }

        let pr = pixelRect(ann.rect)
        let imgBounds = CGRect(x: 0, y: 0, width: CGFloat(baseCGImage.width),
                               height: CGFloat(baseCGImage.height))
        guard !pr.intersection(imgBounds).isEmpty,
              let cropped = baseCGImage.cropping(toBottomLeft: pr.intersection(imgBounds)) else { return }
        // Repeating the edge keeps the partial blocks there solid. Left alone they come
        // out see-through, and a strip of what they should hide shows.
        let ci = CIImage(cgImage: cropped).clampedToExtent()
        guard let f = CIFilter(name: "CIPixellate") else { return }
        f.setValue(ci, forKey: kCIInputImageKey)
        f.setValue(ann.blockPixels(scale: scaleFactor), forKey: kCIInputScaleKey)
        guard let out = f.outputImage else { return }
        let sz = CGSize(width: pr.width, height: pr.height)
        guard let cg = OverlayViewModel.ciContext.createCGImage(
            out, from: CGRect(origin: .zero, size: sz)) else { return }
        effectCache[key] = cg
        drawCGImageFlipped(cg, in: ann.rect, ctx: ctx)
    }

    private func drawMagnify(_ ann: MagnifyAnnotation) {
        guard ann.rect.width > 4, ann.rect.height > 4 else { return }
        let srcW = ann.rect.width  / ann.scale
        let srcH = ann.rect.height / ann.scale
        let srcRect = NSRect(x: ann.rect.midX - srcW/2, y: ann.rect.midY - srcH/2, width: srcW, height: srcH)
        let pr = pixelRect(srcRect)
        guard let cropped = baseCGImage.cropping(toBottomLeft: pr),
              let ctx = NSGraphicsContext.current?.cgContext else {
            ann.draw(in: bounds); return
        }
        ctx.saveGState()
        NSBezierPath(ovalIn: ann.rect).addClip()
        drawCGImageFlipped(cropped, in: ann.rect, ctx: ctx)
        ctx.restoreGState()
        // Border
        ann.color.setStroke()
        let border = NSBezierPath(ovalIn: ann.rect)
        border.lineWidth = ann.lineWidth; border.stroke()
    }

    /// Draws `image` (row 0 = bottom, CIImage/CG convention) into `rect` in the flipped NSView.
    /// Cancels the view's flip transform before drawing — identical to `drawBackground(in:clippedTo:)`.
    private func drawCGImageFlipped(_ image: CGImage, in rect: NSRect, ctx: CGContext) {
        ctx.saveGState()
        // After this flip, the coordinate system matches baseCGImage (y=0=bottom).
        let h = bounds.height
        ctx.translateBy(x: 0, y: h)
        ctx.scaleBy(x: 1, y: -1)
        // Convert the annotation rect from flipped view coords to CG coords.
        let cgRect = CGRect(x: rect.minX, y: h - rect.maxY,
                            width: rect.width, height: rect.height)
        ctx.draw(image, in: cgRect)
        ctx.restoreGState()
    }

    private func drawSpotlightOverlay(_ spotlights: [SpotlightAnnotation]) {
        let fullPath = NSBezierPath(rect: bounds)
        for sp in spotlights { fullPath.append(NSBezierPath(ovalIn: sp.rect)) }
        fullPath.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(viewModel?.spotlightOpacity ?? 0.65).setFill()
        fullPath.fill()
        // Stroke border of each spotlight circle
        for sp in spotlights {
            sp.color.setStroke()
            let p = NSBezierPath(ovalIn: sp.rect)
            p.lineWidth = max(sp.lineWidth, 2); p.stroke()
        }
    }

    // Converts a view-coordinate rect (flipped, y=0=top) to a CGImage pixel rect (y=0=bottom).
    // Uses the actual image/view ratio rather than the stored scaleFactor so the mapping
    // stays accurate even when the display's HiDPI configuration differs from backingScaleFactor
    // (e.g. non-default resolutions on MacBook Pro 14"/16").
    private func pixelRect(_ r: NSRect) -> CGRect {
        let imgW = CGFloat(baseCGImage.width)
        let imgH = CGFloat(baseCGImage.height)
        let sfX = bounds.width  > 0 ? imgW / bounds.width  : scaleFactor
        let sfY = bounds.height > 0 ? imgH / bounds.height : scaleFactor
        return CGRect(x: r.minX * sfX,
                      y: imgH - r.maxY * sfY,
                      width: r.width * sfX,
                      height: r.height * sfY)
    }

    // MARK: - Freehand region

    private func drawFreehandOverlay(ctx: CGContext) {
        guard freehandPoints.count > 1 else { return }
        let path = NSBezierPath()
        path.move(to: freehandPoints[0])
        if freehandPoints.count > 2 {
            // Cardinal spline for smooth freehand
            for i in 1..<freehandPoints.count - 1 {
                let p0 = freehandPoints[max(0, i-1)]
                let p1 = freehandPoints[i]
                let p2 = freehandPoints[min(freehandPoints.count-1, i+1)]
                let cp1 = NSPoint(x: p1.x + (p2.x - p0.x)/6, y: p1.y + (p2.y - p0.y)/6)
                let cp2 = NSPoint(x: p2.x - (freehandPoints[min(freehandPoints.count-1, i+2)].x - p1.x)/6,
                                  y: p2.y - (freehandPoints[min(freehandPoints.count-1, i+2)].y - p1.y)/6)
                path.curve(to: p2, controlPoint1: cp1, controlPoint2: cp2)
            }
        } else {
            path.line(to: freehandPoints[1])
        }

        // Draw selected area clear + path stroke
        if freehandPoints.count > 3 {
            guard let closedPath = path.copy() as? NSBezierPath else { return }
            closedPath.close()
            NSGraphicsContext.saveGraphicsState()
            closedPath.addClip()
            drawBackground(in: ctx, clippedTo: nil)
            NSGraphicsContext.restoreGraphicsState()
        }

        // Path outline
        NSColor.white.setStroke()
        path.lineWidth = 1.5
        path.lineCapStyle = .round; path.lineJoinStyle = .round
        path.setLineDash([6, 3], count: 2, phase: 0)
        path.stroke()

        // Vertex dots in polygon mode
        if isPolygonMode {
            NSColor.systemBlue.setFill()
            for pt in freehandPoints {
                NSBezierPath(ovalIn: NSRect(x: pt.x-4, y: pt.y-4, width: 8, height: 8)).fill()
            }
        }

        // Closing line preview (polygon mode)
        if isPolygonMode, freehandPoints.count > 2 {
            let closeLine = NSBezierPath()
            closeLine.move(to: freehandPoints.last!); closeLine.line(to: freehandPoints[0])
            NSColor.white.withAlphaComponent(0.4).setStroke()
            closeLine.lineWidth = 1; closeLine.setLineDash([4, 4], count: 2, phase: 0); closeLine.stroke()
        }
    }

    private func finalizeFreehandRegion(vm: OverlayViewModel) {
        guard freehandPoints.count > 2 else { return }
        // Bounding rect of the freehand path → selection rect (ShareX also uses bounding rect)
        let minX = freehandPoints.map(\.x).min()!
        let maxX = freehandPoints.map(\.x).max()!
        let minY = freehandPoints.map(\.y).min()!
        let maxY = freehandPoints.map(\.y).max()!
        let bbox = NSRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        guard bbox.width > 5, bbox.height > 5 else { freehandPoints = []; return }
        vm.selectionRect = bbox
        freehandPoints = []
        isPolygonMode = false
    }

    private func drawHandles(_ rect: NSRect, ctx: CGContext) {
        let r: CGFloat = 4.5
        let pts: [CGPoint] = [
            CGPoint(x: rect.minX, y: rect.minY),  // TL
            CGPoint(x: rect.midX, y: rect.minY),  // TC
            CGPoint(x: rect.maxX, y: rect.minY),  // TR
            CGPoint(x: rect.maxX, y: rect.midY),  // MR
            CGPoint(x: rect.maxX, y: rect.maxY),  // BR
            CGPoint(x: rect.midX, y: rect.maxY),  // BC
            CGPoint(x: rect.minX, y: rect.maxY),  // BL
            CGPoint(x: rect.minX, y: rect.midY),  // ML
        ]
        for pt in pts {
            let circle = CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fillEllipse(in: circle)
            ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.45).cgColor)
            ctx.setLineWidth(0.75)
            ctx.strokeEllipse(in: circle)
        }
    }

    // MARK: - Annotation selection helpers

    /// 8 resize handle rects (TL,TC,TR,MR,BR,BC,BL,ML) in view coords.
    private func handleRects(for r: NSRect) -> [NSRect] {
        let s: CGFloat = 10; let hs = s / 2
        return [
            NSRect(x: r.minX-hs, y: r.minY-hs, width: s, height: s),   // 0 TL
            NSRect(x: r.midX-hs, y: r.minY-hs, width: s, height: s),   // 1 TC
            NSRect(x: r.maxX-hs, y: r.minY-hs, width: s, height: s),   // 2 TR
            NSRect(x: r.maxX-hs, y: r.midY-hs, width: s, height: s),   // 3 MR
            NSRect(x: r.maxX-hs, y: r.maxY-hs, width: s, height: s),   // 4 BR
            NSRect(x: r.midX-hs, y: r.maxY-hs, width: s, height: s),   // 5 BC
            NSRect(x: r.minX-hs, y: r.maxY-hs, width: s, height: s),   // 6 BL
            NSRect(x: r.minX-hs, y: r.midY-hs, width: s, height: s),   // 7 ML
        ]
    }

    /// Returns the annotation's axis-aligned bounding rect, or nil for line/arrow/point-based annotations.
    /// Delegates to the `boundingRect` property each annotation subclass now owns.
    private func annotationBoundingRect(_ ann: Annotation) -> NSRect? {
        ann.boundingRect
    }

    private func drawMultiSelectHighlight(for ann: Annotation, in ctx: CGContext) {
        ctx.saveGState()
        ctx.setStrokeColor(NSColor.systemBlue.withAlphaComponent(0.6).cgColor)
        ctx.setLineWidth(1.5)
        ctx.setLineDash(phase: 0, lengths: [5, 3])
        if let br = annotationBoundingRect(ann) {
            ctx.stroke(br.insetBy(dx: -2, dy: -2))
        }
        ctx.restoreGState()
    }

    private func drawSelectionHandles(for ann: Annotation, in ctx: CGContext) {
        ctx.saveGState()
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.8).cgColor)
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.setLineWidth(1)

        if let br = annotationBoundingRect(ann) {
            let c = ann.rotationCenter
            let θ = ann.rotation

            // Dashed selection border — drawn as the rotated quad
            if θ == 0 {
                ctx.setLineDash(phase: 0, lengths: [5, 3])
                ctx.stroke(br.insetBy(dx: -1, dy: -1))
                ctx.setLineDash(phase: 0, lengths: [])
            } else {
                // Rotate the four corners and draw the polygon
                let corners = [
                    CGPoint(x: br.minX - 1, y: br.minY - 1),
                    CGPoint(x: br.maxX + 1, y: br.minY - 1),
                    CGPoint(x: br.maxX + 1, y: br.maxY + 1),
                    CGPoint(x: br.minX - 1, y: br.maxY + 1),
                ]
                let rotated = corners.map { rotatePoint(NSPoint(x: $0.x, y: $0.y), around: c, by: θ) }
                ctx.setLineDash(phase: 0, lengths: [5, 3])
                ctx.beginPath()
                ctx.move(to: rotated[0]); rotated[1...].forEach { ctx.addLine(to: $0) }
                ctx.closePath(); ctx.strokePath()
                ctx.setLineDash(phase: 0, lengths: [])
            }

            // 8 resize handles — white circles with blue stroke; hover handle glows
            for (idx, hr) in handleRects(for: br).enumerated() {
                let rotatedCenter = rotatePoint(NSPoint(x: hr.midX, y: hr.midY), around: c, by: θ)
                let r: CGFloat = 5
                let circle = CGRect(x: rotatedCenter.x - r, y: rotatedCenter.y - r,
                                    width: r * 2, height: r * 2)
                // Hover glow ring
                if hoveredHandle == idx {
                    ctx.setFillColor(NSColor.systemBlue.withAlphaComponent(0.25).cgColor)
                    ctx.fillEllipse(in: circle.insetBy(dx: -3, dy: -3))
                }
                ctx.setFillColor(NSColor.white.cgColor)
                ctx.fillEllipse(in: circle)
                ctx.setStrokeColor(NSColor.systemBlue.cgColor)
                ctx.setLineWidth(1.5)
                ctx.strokeEllipse(in: circle)
            }

            // Rotation handle — circle above the top-centre, offset by rotation
            if ann.isRotatable {
                let topCenter = NSPoint(x: br.midX, y: br.minY - 28)
                let rh = rotatePoint(topCenter, around: c, by: θ)
                let stemEnd = rotatePoint(NSPoint(x: br.midX, y: br.minY), around: c, by: θ)
                // Stem line
                ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.8).cgColor)
                ctx.setLineWidth(1.5)
                ctx.setLineDash(phase: 0, lengths: [3, 2])
                ctx.beginPath(); ctx.move(to: stemEnd); ctx.addLine(to: rh); ctx.strokePath()
                ctx.setLineDash(phase: 0, lengths: [])
                // Handle circle — white fill + blue stroke, matches resize handles
                let hr = CGRect(x: rh.x - 6, y: rh.y - 6, width: 12, height: 12)
                // Hover glow
                if hoveredHandle == 20 {
                    ctx.setFillColor(NSColor.systemBlue.withAlphaComponent(0.25).cgColor)
                    ctx.fillEllipse(in: hr.insetBy(dx: -3, dy: -3))
                }
                ctx.setFillColor(NSColor.white.cgColor)
                ctx.fillEllipse(in: hr)
                ctx.setStrokeColor(NSColor.systemBlue.cgColor)
                ctx.setLineWidth(1.5)
                ctx.strokeEllipse(in: hr)
            }

        } else if let line = ann as? LineAnnotation {
            for pt in [line.start, line.end] {
                ctx.fill(CGRect(x: pt.x-5, y: pt.y-5, width: 10, height: 10))
            }
        } else if let arr = ann as? ArrowAnnotation {
            for pt in [arr.start, arr.end] {
                ctx.fill(CGRect(x: pt.x-5, y: pt.y-5, width: 10, height: 10))
            }
        }
        ctx.restoreGState()
    }

    /// Hit-tests an annotation accounting for its rotation.
    private func hitTestAnnotation(_ ann: Annotation, point: NSPoint) -> Bool {
        guard ann.isRotatable, ann.rotation != 0 else { return ann.hitTest(point) }
        let local = unrotatePoint(point, around: ann.rotationCenter, by: ann.rotation)
        return ann.hitTest(local)
    }

    private func rotatePoint(_ point: NSPoint, around center: NSPoint, by theta: CGFloat) -> NSPoint {
        Rotation.rotate(point, around: center, by: theta)
    }

    /// Inverse of `rotatePoint` — used to un-rotate a hit-test point into the annotation's local space.
    private func unrotatePoint(_ point: NSPoint, around center: NSPoint, by theta: CGFloat) -> NSPoint {
        Rotation.rotate(point, around: center, by: -theta)
    }

    /// Transforms a delta vector (dx, dy) from screen space into the annotation's unrotated local space.
    /// Used when resizing a rotated annotation via a handle drag.
    private func unrotateVec(dx: CGFloat, dy: CGFloat, by theta: CGFloat) -> (dx: CGFloat, dy: CGFloat) {
        let local = Rotation.rotate(NSPoint(x: dx, y: dy), around: .zero, by: -theta)
        return (local.x, local.y)
    }

    private func applyRectResize(ann: Annotation, handle: Int, dx: CGFloat, dy: CGFloat,
                                 proportional: Bool = false) {
        func resized(_ r: NSRect) -> NSRect {
            var x = r.minX; var y = r.minY; var w = r.width; var h = r.height
            var ddx = dx, ddy = dy
            // Proportional resize: constrain the larger delta to match aspect ratio
            if proportional {
                let ratio = r.width > 0 ? r.height / r.width : 1
                switch handle {
                case 0, 2, 4, 6: // corners — use whichever axis moved more
                    let bigger = abs(ddx) > abs(ddy) ? abs(ddx) : abs(ddy)
                    ddx = ddx < 0 ? -bigger : bigger
                    ddy = ddy < 0 ? -bigger * ratio : bigger * ratio
                default: break
                }
            }
            switch handle {
            case 0: x += ddx; y += ddy; w -= ddx; h -= ddy   // TL
            case 1:            y += ddy;            h -= ddy   // TC
            case 2:            y += ddy; w += ddx;  h -= ddy   // TR
            case 3:                      w += ddx              // MR
            case 4:                      w += ddx;  h += ddy   // BR
            case 5:                                 h += ddy   // BC
            case 6: x += ddx;            w -= ddx;  h += ddy   // BL
            case 7: x += ddx;            w -= ddx              // ML
            default: break
            }
            return NSRect(x: x, y: y, width: max(8, w), height: max(8, h))
        }
        if let r = ann as? RectResizable { r.rect = resized(r.rect) }
    }

    private func applyLineResize(ann: Annotation, endpointIdx: Int, dx: CGFloat, dy: CGFloat) {
        switch ann {
        case let a as LineAnnotation:
            if endpointIdx == 0 { a.start.x += dx; a.start.y += dy }
            else                { a.end.x   += dx; a.end.y   += dy }
        case let a as ArrowAnnotation:
            if endpointIdx == 0 { a.start.x += dx; a.start.y += dy }
            else                { a.end.x   += dx; a.end.y   += dy }
        default: break
        }
    }

    /// Samples the sRGB value of one pixel from `image` at pixel coordinate (x, y).
    private func samplePixelColor(from image: CGImage, x: Int, y: Int) -> NSColor? {
        guard x >= 0, y >= 0, x < image.width, y < image.height else { return nil }
        var raw = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(
            data: &raw, width: 1, height: 1,
            bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        // Draw the image offset so pixel (x,y) lands at position (0,0) in the 1×1 context.
        // CGImage y=0=bottom; image.height - y - 1 flips to the visual row.
        ctx.draw(image, in: CGRect(x: -CGFloat(x),
                                   y: -CGFloat(image.height - y - 1),
                                   width: CGFloat(image.width),
                                   height: CGFloat(image.height)))
        let r = CGFloat(raw[0]) / 255
        let g = CGFloat(raw[1]) / 255
        let b = CGFloat(raw[2]) / 255
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }

    private static let sizeLabelPadding = NSSize(width: 8, height: 5)

    private func sizeLabel(for rect: NSRect, showCoords: Bool) -> (text: NSAttributedString, frame: NSRect) {
        let sf = scaleFactor
        let text: String
        if showCoords {
            let w = Int(rect.width * sf); let h = Int(rect.height * sf)
            let x = Int(rect.minX * sf); let y = Int(rect.minY * sf)
            text = "\(w) × \(h)  (\(x), \(y))"
        } else {
            text = "\(Int(rect.width * sf)) × \(Int(rect.height * sf))"
        }
        let str = NSAttributedString(
            string: text,
            attributes: [.font: NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold),
                         .foregroundColor: NSColor.white])
        let sz = str.size()
        let labelW = sz.width + Self.sizeLabelPadding.width * 2
        let labelH = sz.height + Self.sizeLabelPadding.height * 2
        // Smart placement: prefer below selection, flip above when near bottom edge
        let spaceBelow = bounds.height - rect.maxY
        let ly: CGFloat = spaceBelow >= labelH + 8 ? rect.maxY + 6 : rect.minY - labelH - 6
        let lx = max(2, min(rect.midX - labelW / 2, bounds.width - labelW - 2))
        return (str, NSRect(x: lx, y: ly, width: labelW, height: labelH))
    }

    private func drawSizeLabel(_ rect: NSRect, showCoords: Bool = false) {
        let (str, bgRect) = sizeLabel(for: rect, showCoords: showCoords)
        // Dark frosted pill background
        let pill = NSBezierPath(roundedRect: bgRect, xRadius: 5, yRadius: 5)
        NSColor.black.withAlphaComponent(0.72).setFill()
        pill.fill()
        // Subtle white border for depth
        NSColor.white.withAlphaComponent(0.12).setStroke()
        pill.lineWidth = 0.5; pill.stroke()
        str.draw(at: NSPoint(x: bgRect.minX + Self.sizeLabelPadding.width,
                             y: bgRect.minY + Self.sizeLabelPadding.height))
    }

    // ShareX-style pixel magnifier with coordinate readout.
    // Crops pixelCount×pixelCount pixels from baseCGImage around the cursor,
    // scales them up with nearest-neighbor, overlays a grid and crosshair.
    /// Creates a styled annotation text field positioned at `frame`.
    /// Uses a dark semi-transparent NSBox wrapper so it looks native against the overlay.
    private func makeAnnotationTextField(frame: NSRect, color: NSColor, font: NSFont,
                                         placeholder: String) -> NSTextField {
        let field = NSTextField(frame: frame)
        field.isBordered = false
        field.drawsBackground = false
        field.textColor = color
        field.font = font
        field.placeholderString = placeholder
        // Accessibility: keep default focus ring so keyboard users see focus
        field.focusRingType = .default
        // Dark pill backing via a sibling view (NSBox)
        let box = NSBox(frame: frame.insetBy(dx: -4, dy: -4))
        box.boxType = .custom
        box.cornerRadius = 6
        box.borderWidth = 0.5
        box.borderColor = NSColor.white.withAlphaComponent(0.18)
        box.fillColor = NSColor.black.withAlphaComponent(0.68)
        addSubview(box)
        editingBox = box
        addSubview(field)
        return field
    }

    private static let loupeTextAttributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .medium), .foregroundColor: NSColor.white,
    ]
    private static let loupePadding = NSSize(width: 5, height: 4)
    private static let swatchSize: CGFloat = 12
    private static let swatchGap: CGFloat = 5

    private struct LoupeLayout {
        /// The loupe and the readout under it.
        let frame: NSRect
        /// Side of the loupe, 0 when it is turned off.
        let loupeSide: CGFloat
        let readoutWidth: CGFloat
        let lineHeight: CGFloat
        /// The pixel under the cursor, counted from the top left.
        let pixel: CGPoint
        let coordinates: NSAttributedString
    }

    private func loupeLayout(at pos: NSPoint) -> LoupeLayout {
        // ShareX defaults: 15 source pixels per side, 10 pt per pixel, round loupe.
        let magW = options.showMagnifier
            ? CGFloat(options.magnifierPixelCount) * CGFloat(options.magnifierPixelSize) : 0
        let magH = magW

        // Map the cursor to image pixels with the real image/view ratio.
        let sfX = bounds.width  > 0 ? CGFloat(baseCGImage.width) / bounds.width  : scaleFactor
        let sfY = bounds.height > 0 ? CGFloat(baseCGImage.height) / bounds.height : scaleFactor
        let pixel = CGPoint(x: (pos.x * sfX).rounded(.down), y: (pos.y * sfY).rounded(.down))

        let attrs = Self.loupeTextAttributes
        let coordStr = NSAttributedString(string: "X: \(Int(pixel.x)) Y: \(Int(pixel.y))", attributes: attrs)
        // Any colour is as wide as any other in a monospaced font.
        let hexWidth = NSAttributedString(string: "#000000", attributes: attrs).size().width
        let cpad = Self.loupePadding.width
        let lineH = max(coordStr.size().height, Self.swatchSize) + Self.loupePadding.height * 2
        let hudW = options.showInfo
            ? max(magW, coordStr.size().width + cpad * 2,
                  Self.swatchSize + Self.swatchGap + hexWidth + cpad * 2)
            : 0
        let hudH: CGFloat = options.showInfo ? lineH * 2 + 2 : 0
        let blockW = max(magW, hudW)
        let blockH = magH + (options.showMagnifier && options.showInfo ? 3 : 0) + hudH

        // Position below-right of the cursor; flip sides to stay on this display.
        let gap: CGFloat = 20
        var mx = pos.x + gap
        var my = pos.y + gap
        if mx + blockW > bounds.width  - 8 { mx = pos.x - gap - blockW }
        if my + blockH > bounds.height - 8 { my = pos.y - gap - blockH }
        return LoupeLayout(frame: NSRect(x: mx, y: my, width: blockW, height: blockH),
                           loupeSide: magW, readoutWidth: hudW, lineHeight: lineH,
                           pixel: pixel, coordinates: coordStr)
    }

    private func drawMagnifier(at pos: NSPoint, in ctx: CGContext) {
        let layout = loupeLayout(at: pos)
        let pixelCount = options.magnifierPixelCount   // odd, clamped in RegionCaptureOptions
        let zoom = CGFloat(options.magnifierPixelSize)
        let half = pixelCount / 2
        let showLoupe = options.showMagnifier
        let magW = layout.loupeSide
        let magH = magW
        let (mx, my) = (layout.frame.minX, layout.frame.minY)

        // Cursor pixel and the loupe's source square, in top-down pixel coords.
        let imgW = CGFloat(baseCGImage.width)
        let imgH = CGFloat(baseCGImage.height)
        let (cx, cyTop) = (layout.pixel.x, layout.pixel.y)
        let srcTop = CGRect(x: cx - CGFloat(half), y: cyTop - CGFloat(half),
                            width: CGFloat(pixelCount), height: CGFloat(pixelCount))
        let visibleTop = srcTop.intersection(CGRect(x: 0, y: 0, width: imgW, height: imgH))
        guard !visibleTop.isNull, !visibleTop.isEmpty else { return }
        // `cropping(to:)` counts from the top, like this rect.
        guard let cropped = baseCGImage.cropping(to: visibleTop) else { return }

        let pixelColor: NSColor = samplePixelColor(
            from: cropped, x: Int(cx - visibleTop.minX), y: Int(cyTop - visibleTop.minY)
        ) ?? .gray
        var rC: CGFloat = 0, gC: CGFloat = 0, bC: CGFloat = 0
        pixelColor.usingColorSpace(.sRGB)?.getRed(&rC, green: &gC, blue: &bC, alpha: nil)
        let hex = String(format: "#%02X%02X%02X", Int(rC * 255), Int(gC * 255), Int(bC * 255))
        let coordStr = layout.coordinates
        let hexStr   = NSAttributedString(string: hex, attributes: Self.loupeTextAttributes)
        let cpad = Self.loupePadding.width
        let (swatchSize, swatchGap) = (Self.swatchSize, Self.swatchGap)
        let (lineH, hudW) = (layout.lineHeight, layout.readoutWidth)
        let hudH = lineH * 2 + 2
        let magRect = CGRect(x: mx, y: my, width: magW, height: magH)

        if showLoupe {
            let shape: CGPath = options.squareMagnifier
                ? CGPath(rect: magRect, transform: nil)
                : CGPath(ellipseIn: magRect, transform: nil)

            // ── Zoomed pixels (nearest-neighbour), clipped to the loupe shape ──
            ctx.saveGState()
            ctx.addPath(shape); ctx.clip()
            ctx.setFillColor(NSColor.black.cgColor); ctx.fill(magRect)   // off-image area
            ctx.interpolationQuality = .none
            // Where the visible part of the crop lands inside the loupe (edge of screen).
            let dst = CGRect(x: mx + (visibleTop.minX - srcTop.minX) * zoom,
                             y: my + (visibleTop.minY - srcTop.minY) * zoom,
                             width: visibleTop.width * zoom, height: visibleTop.height * zoom)
            drawCGImageFlipped(cropped, in: dst, ctx: ctx)

            // ── Grid lines ────────────────────────────────────────────────
            ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.25).cgColor)
            ctx.setLineWidth(0.5)
            for i in 1..<pixelCount {
                let x = mx + CGFloat(i) * zoom
                ctx.move(to: CGPoint(x: x, y: my)); ctx.addLine(to: CGPoint(x: x, y: my + magH))
                let y = my + CGFloat(i) * zoom
                ctx.move(to: CGPoint(x: mx, y: y)); ctx.addLine(to: CGPoint(x: mx + magW, y: y))
            }
            ctx.strokePath()

            // ── Centre crosshair bars (light-blue tint, ShareX style) ──────
            let cpx = mx + CGFloat(half) * zoom
            let cpy = my + CGFloat(half) * zoom
            ctx.setFillColor(NSColor(red: 0.6, green: 0.88, blue: 1.0, alpha: 0.45).cgColor)
            ctx.fill(CGRect(x: mx, y: cpy, width: cpx - mx, height: zoom))
            ctx.fill(CGRect(x: cpx + zoom, y: cpy, width: mx + magW - cpx - zoom, height: zoom))
            ctx.fill(CGRect(x: cpx, y: my, width: zoom, height: cpy - my))
            ctx.fill(CGRect(x: cpx, y: cpy + zoom, width: zoom, height: my + magH - cpy - zoom))

            // ── Centre pixel highlight (black outer + white inner border) ──
            ctx.setStrokeColor(NSColor.black.cgColor); ctx.setLineWidth(1.5)
            ctx.stroke(CGRect(x: cpx - 1, y: cpy - 1, width: zoom + 2, height: zoom + 2))
            ctx.setStrokeColor(NSColor.white.cgColor); ctx.setLineWidth(0.5)
            ctx.stroke(CGRect(x: cpx, y: cpy, width: zoom - 1, height: zoom - 1))
            ctx.restoreGState()

            // ── Loupe border (white outer, black inner) ────────────────────
            ctx.saveGState()
            ctx.addPath(shape)
            ctx.setStrokeColor(NSColor.white.cgColor); ctx.setLineWidth(3); ctx.strokePath()
            ctx.addPath(shape)
            ctx.setStrokeColor(NSColor.black.cgColor); ctx.setLineWidth(1); ctx.strokePath()
            ctx.restoreGState()
        }

        guard options.showInfo else { return }

        // ── Info HUD under the loupe — pixel coordinate + HEX colour ──────
        let hudX = mx
        let hudY = showLoupe ? my + magH + 3 : my
        let hudRect = NSRect(x: hudX, y: hudY, width: hudW, height: hudH)
        NSColor.black.withAlphaComponent(0.78).setFill()
        NSBezierPath(roundedRect: hudRect, xRadius: 4, yRadius: 4).fill()
        NSColor.white.withAlphaComponent(0.1).setStroke()
        let pill = NSBezierPath(roundedRect: hudRect, xRadius: 4, yRadius: 4)
        pill.lineWidth = 0.5; pill.stroke()

        // Row 1 — coordinates (view is flipped: smaller y is higher on screen)
        coordStr.draw(at: NSPoint(x: hudX + cpad, y: hudY + (lineH - coordStr.size().height) / 2))

        // Row 2 — colour swatch + HEX
        let r2Y = hudY + lineH + 2
        let swatchRect = NSRect(x: hudX + cpad, y: r2Y + (lineH - swatchSize) / 2,
                                width: swatchSize, height: swatchSize)
        pixelColor.setFill()
        NSBezierPath(roundedRect: swatchRect, xRadius: 2, yRadius: 2).fill()
        NSColor.white.withAlphaComponent(0.4).setStroke()
        let swatchPath = NSBezierPath(roundedRect: swatchRect, xRadius: 2, yRadius: 2)
        swatchPath.lineWidth = 0.5; swatchPath.stroke()
        hexStr.draw(at: NSPoint(x: hudX + cpad + swatchSize + swatchGap,
                                y: r2Y + (lineH - hexStr.size().height) / 2))
    }

    override func mouseDown(with event: NSEvent) {
        guard let vm = viewModel else { return }
        let pt = convert(event.locationInWindow, from: nil)
        dragStart = pt

        // Double-click: finalize capture or close polygon
        if event.clickCount == 2 {
            if vm.activeTool == .region, vm.selectionRect != nil {
                requestFinish(); return
            }
            if vm.activeTool == .freehand, isPolygonMode, freehandPoints.count > 2 {
                finalizeFreehandRegion(vm: vm); return
            }
        }

        // Freehand: Shift key → polygon mode (click-to-add vertices)
        if vm.activeTool == .freehand {
            isPolygonMode = event.modifierFlags.contains(.shift)
        }

        switch vm.activeTool {
        case .freehand:
            if isPolygonMode {
                // Polygon mode: each click adds a vertex (Shift was pressed at start)
                freehandPoints.append(pt)
            } else {
                // Freehand mode: drag draws free path
                freehandPoints = [pt]
            }
        case .region:
            // Save the window under the cursor so a single click captures it immediately (ShareX behaviour).
            clickedWindowRect = hoveredWindowRect
            liveSelectionRect = nil; hoveredWindowRect = nil
        case .select:
            // Check if clicking on a resize/endpoint/rotation handle of the currently selected annotation
            activeHandle = nil
            if let sel = selectedAnnotation {
                if let br = annotationBoundingRect(sel) {
                    let c = sel.rotationCenter; let θ = sel.rotation
                    // Rotation handle check (index 20) — must come before resize handles
                    if sel.isRotatable {
                        let rotHandleCenter = rotatePoint(NSPoint(x: br.midX, y: br.minY - 28), around: c, by: θ)
                        if hypot(pt.x - rotHandleCenter.x, pt.y - rotHandleCenter.y) < 10 {
                            activeHandle = 20; moveOrigin = pt; needsDisplay = true; return
                        }
                    }
                    // Resize handle check — un-rotate the click into annotation local space first
                    let localPt = unrotatePoint(pt, around: c, by: θ)
                    if let hi = handleRects(for: br).firstIndex(where: { $0.contains(localPt) }) {
                        activeHandle = hi; moveOrigin = pt; needsDisplay = true; return
                    }
                } else if let line = sel as? LineAnnotation {
                    let handles = [NSRect(x: line.start.x-5, y: line.start.y-5, width: 10, height: 10),
                                   NSRect(x: line.end.x-5, y: line.end.y-5, width: 10, height: 10)]
                    if let hi = handles.firstIndex(where: { $0.contains(pt) }) {
                        activeHandle = hi + 10; moveOrigin = pt; needsDisplay = true; return
                    }
                } else if let arr = sel as? ArrowAnnotation {
                    let handles = [NSRect(x: arr.start.x-5, y: arr.start.y-5, width: 10, height: 10),
                                   NSRect(x: arr.end.x-5, y: arr.end.y-5, width: 10, height: 10)]
                    if let hi = handles.firstIndex(where: { $0.contains(pt) }) {
                        activeHandle = hi + 10; moveOrigin = pt; needsDisplay = true; return
                    }
                }
            }
            // Hit test with rotation-aware lookup
            let hit = vm.annotations.last(where: { hitTestAnnotation($0, point: pt) })
            if event.modifierFlags.contains(.shift), let h = hit {
                // Shift+click: toggle membership in multi-selection
                let id = ObjectIdentifier(h)
                if selectedAnnotations.contains(id) { selectedAnnotations.remove(id) }
                else { selectedAnnotations.insert(id) }
                // Keep selectedAnnotation on the last-clicked for handle display
                selectedAnnotation = h
            } else {
                selectedAnnotations.removeAll()
                selectedAnnotation = hit
            }
            moveOrigin = pt
        case .freehandArrow:
            let fa = FreehandArrowAnnotation(color: vm.strokeColor, lineWidth: vm.lineWidth)
            fa.lineStyle = vm.lineStyle
            fa.addPoint(pt); vm.pushUndo(); vm.annotations.append(fa)
        case .text:
            beginTextInput(at: pt, vm: vm)
        case .textOutline:
            beginTextOutlineInput(at: pt, vm: vm)
        case .textBackground:
            beginTextBackgroundInput(at: pt, vm: vm)
        case .step:
            // Place the step and keep a reference so drag can attach a leader line
            let step = StepAnnotation(center: pt, number: vm.nextStepNumber, color: vm.strokeColor)
            vm.addAnnotation(step)
            inProgressAnnotation = step   // reuse inProgressAnnotation to track during drag
        case .rect:
            let r = RectAnnotation(rect: .init(origin: pt, size: .zero),
                                   color: vm.strokeColor, lineWidth: vm.lineWidth)
            r.lineStyle = vm.lineStyle; inProgressAnnotation = r
        case .ellipse:
            let e = EllipseAnnotation(rect: .init(origin: pt, size: .zero),
                                      color: vm.strokeColor, lineWidth: vm.lineWidth)
            e.lineStyle = vm.lineStyle; inProgressAnnotation = e
        case .line:
            let l = LineAnnotation(start: pt, end: pt,
                                   color: vm.strokeColor, lineWidth: vm.lineWidth)
            l.lineStyle = vm.lineStyle; inProgressAnnotation = l
        case .arrow:
            let a = ArrowAnnotation(start: pt, end: pt,
                                    color: vm.strokeColor, lineWidth: vm.lineWidth)
            a.lineStyle = vm.lineStyle; inProgressAnnotation = a
        case .highlight:
            inProgressAnnotation = HighlightAnnotation(rect: .init(origin: pt, size: .zero),
                                                       color: vm.highlightColor, opacity: vm.highlightOpacity)
        case .pen:
            let pen = PenAnnotation(color: vm.strokeColor, lineWidth: vm.lineWidth)
            pen.lineStyle = vm.lineStyle
            pen.addPoint(pt); vm.pushUndo(); vm.annotations.append(pen)
            inProgressAnnotation = nil
        case .ruler:
            inProgressAnnotation = RulerAnnotation(start: pt, end: pt, color: vm.strokeColor,
                                                   lineWidth: vm.lineWidth, scaleFactor: scaleFactor)
        case .blur:
            inProgressAnnotation = BlurAnnotation(rect: .init(origin: pt, size: .zero),
                                                  radius: vm.blurRadius)
        case .pixelate:
            inProgressAnnotation = PixelateAnnotation(rect: .init(origin: pt, size: .zero),
                                                      pixelSize: vm.pixelateSize)
        case .blackout:
            inProgressAnnotation = BlackoutAnnotation(rect: .init(origin: pt, size: .zero))
        case .speechBalloon:
            inProgressAnnotation = SpeechBalloonAnnotation(
                rect: .init(origin: pt, size: .zero), color: vm.strokeColor,
                fontSize: vm.fontSize, tailDirection: vm.balloonTailDirection)
        case .spotlight:
            inProgressAnnotation = SpotlightAnnotation(
                rect: .init(origin: pt, size: .zero), color: vm.strokeColor, lineWidth: vm.lineWidth)
        case .magnify:
            inProgressAnnotation = MagnifyAnnotation(
                rect: .init(origin: pt, size: .zero),
                scale: vm.magnifyScale, color: vm.strokeColor, lineWidth: vm.lineWidth)
        case .emoji:
            beginEmojiInput(at: pt, vm: vm)
        case .cursor:
            vm.addAnnotation(CursorAnnotation(origin: pt, size: vm.cursorSize))
        case .image:
            openImagePicker(at: pt, vm: vm)
        case .crop:
            vm.cropRect = nil
        case .eraser:
            if !eraserDidPushUndo { vm.pushUndo(); eraserDidPushUndo = true }
            eraseAnnotation(at: pt, vm: vm)
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let vm = viewModel else { return }
        let cur = convert(event.locationInWindow, from: nil)

        switch vm.activeTool {
        case .freehand:
            if !isPolygonMode {
                // Freehand drag: add smoothed points
                let last = freehandPoints.last ?? cur
                let dist = hypot(cur.x - last.x, cur.y - last.y)
                if dist > 3 { freehandPoints.append(cur) }
            } else {
                // Polygon: update the "rubber-band" last point while dragging
                if freehandPoints.count > 1 { freehandPoints[freehandPoints.count - 1] = cur }
            }
        case .region:
            guard let start = dragStart else { return }
            let old = liveSelectionRect, new = makeRect(start, cur)
            liveSelectionRect = new
            redrawSelection(from: old, to: new)
            return
        case .select:
            guard let ann = selectedAnnotation, let o = moveOrigin else { break }
            let dx = cur.x - o.x; let dy = cur.y - o.y; moveOrigin = cur
            // Once per drag, before anything moves, so ⌘Z takes back the whole drag.
            if !dragDidPushUndo { vm.pushUndo(); dragDidPushUndo = true }
            if let h = activeHandle {
                if h == 20 {
                    // Rotation handle: compute visual clockwise angle from center → mouse
                    let c = ann.rotationCenter
                    ann.rotation = atan2(cur.y - c.y, cur.x - c.x) + .pi / 2
                } else if h < 10 {
                    // Resize in annotation-local (unrotated) space
                    let localDelta = unrotateVec(dx: dx, dy: dy, by: ann.rotation)
                    applyRectResize(ann: ann, handle: h, dx: localDelta.dx, dy: localDelta.dy,
                                    proportional: event.modifierFlags.contains(.shift))
                } else {
                    applyLineResize(ann: ann, endpointIdx: h - 10, dx: dx, dy: dy)
                }
            } else {
                moveAnnotation(ann, dx: dx, dy: dy)
                // Also move all other annotations in the multi-selection
                if !selectedAnnotations.isEmpty {
                    for other in vm.annotations
                        where ObjectIdentifier(other) != ObjectIdentifier(ann) &&
                              selectedAnnotations.contains(ObjectIdentifier(other)) {
                        moveAnnotation(other, dx: dx, dy: dy)
                    }
                }
            }
        case .rect:
            if let s = dragStart {
                let r = event.modifierFlags.contains(.shift) ? makeSquare(s, cur) : makeRect(s, cur)
                let ann = RectAnnotation(rect: r, color: vm.strokeColor, lineWidth: vm.lineWidth)
                ann.lineStyle = vm.lineStyle; inProgressAnnotation = ann
            }
        case .ellipse:
            if let s = dragStart {
                let r = event.modifierFlags.contains(.shift) ? makeSquare(s, cur) : makeRect(s, cur)
                let ann = EllipseAnnotation(rect: r, color: vm.strokeColor, lineWidth: vm.lineWidth)
                ann.lineStyle = vm.lineStyle; inProgressAnnotation = ann
            }
        case .line:
            if let s = dragStart {
                let end = event.modifierFlags.contains(.shift) ? angleSnapped(from: s, to: cur) : cur
                let ann = LineAnnotation(start: s, end: end, color: vm.strokeColor, lineWidth: vm.lineWidth)
                ann.lineStyle = vm.lineStyle; inProgressAnnotation = ann
            }
        case .arrow:
            if let s = dragStart {
                let end = event.modifierFlags.contains(.shift) ? angleSnapped(from: s, to: cur) : cur
                let ann = ArrowAnnotation(start: s, end: end, color: vm.strokeColor, lineWidth: vm.lineWidth)
                ann.lineStyle = vm.lineStyle; inProgressAnnotation = ann
            }
        case .highlight:
            if let s = dragStart { inProgressAnnotation = HighlightAnnotation(rect: makeRect(s, cur), color: vm.highlightColor, opacity: vm.highlightOpacity) }
        case .ruler:
            if let s = dragStart {
                let end = event.modifierFlags.contains(.shift) ? angleSnapped(from: s, to: cur) : cur
                inProgressAnnotation = RulerAnnotation(start: s, end: end, color: vm.strokeColor,
                                                       lineWidth: vm.lineWidth, scaleFactor: scaleFactor)
            }
        case .pen:
            (vm.annotations.last as? PenAnnotation)?.addPoint(cur)
        case .freehandArrow:
            (vm.annotations.last as? FreehandArrowAnnotation)?.addPoint(cur)
        case .blur:
            if let s = dragStart { inProgressAnnotation = BlurAnnotation(rect: makeRect(s, cur), radius: vm.blurRadius) }
        case .pixelate:
            if let s = dragStart { inProgressAnnotation = PixelateAnnotation(rect: makeRect(s, cur), pixelSize: vm.pixelateSize) }
        case .blackout:
            if let s = dragStart { inProgressAnnotation = BlackoutAnnotation(rect: makeRect(s, cur)) }
        case .speechBalloon:
            if let s = dragStart { inProgressAnnotation = SpeechBalloonAnnotation(
                rect: makeRect(s, cur), color: vm.strokeColor,
                fontSize: vm.fontSize, tailDirection: vm.balloonTailDirection) }
        case .spotlight:
            if let s = dragStart { inProgressAnnotation = SpotlightAnnotation(
                rect: makeRect(s, cur), color: vm.strokeColor, lineWidth: vm.lineWidth) }
        case .magnify:
            if let s = dragStart { inProgressAnnotation = MagnifyAnnotation(
                rect: makeRect(s, cur), scale: vm.magnifyScale, color: vm.strokeColor, lineWidth: vm.lineWidth) }
        case .crop:
            if let s = dragStart, let sel = vm.selectionRect {
                let raw = makeRect(s, cur)
                let clipped = raw.intersection(sel)
                vm.cropRect = clipped.isEmpty ? nil : clipped
            }
        case .eraser:
            eraseAnnotation(at: cur, vm: vm)
        case .step:
            // Drag from the just-placed step to set a leader line tip
            (inProgressAnnotation as? StepAnnotation)?.leaderEnd = cur
        case .text, .textOutline, .textBackground, .emoji, .cursor, .image: break
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let vm = viewModel else { return }
        switch vm.activeTool {
        case .freehand:
            if !isPolygonMode, freehandPoints.count > 3 {
                finalizeFreehandRegion(vm: vm)
            }
        case .region:
            if let live = liveSelectionRect, live.width > 5, live.height > 5 {
                // Drag to select → immediately capture (ShareX behaviour: no Done button needed).
                vm.selectionRect = live
                clickedWindowRect = nil; liveSelectionRect = nil
                requestFinish(); return
            } else if let win = clickedWindowRect ?? hoveredWindowRect {
                // Single click on a hovered window → immediately capture.
                vm.selectionRect = toViewRect(win)
                clickedWindowRect = nil; liveSelectionRect = nil
                requestFinish(); return
            }
            clickedWindowRect = nil; liveSelectionRect = nil
        case .select:
            moveOrigin = nil; activeHandle = nil; dragDidPushUndo = false
        case .pen, .freehandArrow:
            break
        case .ruler, .rect, .ellipse, .line, .arrow, .highlight, .blur, .pixelate, .blackout, .spotlight, .magnify:
            // A click without a drag drew nothing worth keeping, or undoing.
            let end = convert(event.locationInWindow, from: nil)
            if let ann = inProgressAnnotation, let start = dragStart,
               hypot(end.x - start.x, end.y - start.y) > 2 {
                vm.addAnnotation(ann)
                // Keep the current tool active (sticky/toggle mode) so the user can
                // draw multiple annotations of the same type without re-clicking the icon.
                // Switch to .select manually to resize/move the placed annotation.
            }
            inProgressAnnotation = nil
            selectedAnnotation = nil
        case .speechBalloon:
            if let ann = inProgressAnnotation as? SpeechBalloonAnnotation,
               ann.rect.width > 20, ann.rect.height > 20 {
                vm.addAnnotation(ann)
                beginBalloonTextInput(balloon: ann, vm: vm)
                selectedAnnotation = ann; vm.activeTool = .select
            }
            inProgressAnnotation = nil
        case .eraser:
            eraserDidPushUndo = false
        case .step:
            inProgressAnnotation = nil   // leader drag finished
        case .text, .textOutline, .textBackground, .emoji, .cursor, .image, .crop:
            break
        }
        dragStart = nil; needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) {
        var areas = cursorAreas()
        let highlighted = hoveredWindowRect
        mousePos = convert(event.locationInWindow, from: nil)
        mouseInside = bounds.contains(mousePos)
        if viewModel?.activeTool == .region { updateHoveredWindow() }
        updateHoveredHandle(at: mousePos)
        if hoveredWindowRect != highlighted {
            needsDisplay = true
        } else {
            areas += cursorAreas()
            areas.forEach(redraw)
        }
    }

    /// Updates `hoveredHandle` based on cursor proximity to the selected annotation's handles.
    private func updateHoveredHandle(at pt: NSPoint) {
        guard let vm = viewModel, vm.activeTool == .select,
              let sel = selectedAnnotation,
              let br = annotationBoundingRect(sel) else {
            if hoveredHandle != nil { hoveredHandle = nil; needsDisplay = true }
            return
        }
        let c = sel.rotationCenter; let θ = sel.rotation
        // Check rotation handle first
        if sel.isRotatable {
            let rotHandleCenter = rotatePoint(NSPoint(x: br.midX, y: br.minY - 28), around: c, by: θ)
            if hypot(pt.x - rotHandleCenter.x, pt.y - rotHandleCenter.y) < 10 {
                if hoveredHandle != 20 { hoveredHandle = 20; needsDisplay = true }
                return
            }
        }
        // Check resize handles
        let localPt = unrotatePoint(pt, around: c, by: θ)
        let newHover = handleRects(for: br).firstIndex(where: {
            $0.insetBy(dx: -3, dy: -3).contains(localPt)
        })
        if newHover != hoveredHandle { hoveredHandle = newHover; needsDisplay = true }
    }

    /// ShareX: right-click while dragging drops the selection in progress;
    /// right-click otherwise cancels the capture.
    override func rightMouseDown(with event: NSEvent) {
        if viewModel?.activeTool == .region, dragStart != nil || liveSelectionRect != nil {
            dragStart = nil; liveSelectionRect = nil; clickedWindowRect = nil
            updateHoveredWindow()
            needsDisplay = true
            return
        }
        delegate?.overlayViewDidCancel(self)
    }

    /// ShareX: arrow keys move the cursor one pixel for precise selection
    /// (Shift moves ten). Only while picking a region, before a selection exists.
    private func nudgeCursor(keyCode: UInt16, shift: Bool) -> Bool {
        guard viewModel?.activeTool == .region, viewModel?.selectionRect == nil,
              editingTextField == nil, let w = window else { return false }
        let step: CGFloat = shift ? 10 : 1 / max(1, w.backingScaleFactor)   // one device pixel
        var dx: CGFloat = 0, dy: CGFloat = 0   // AppKit space: +y is up
        switch keyCode {
        case 123: dx = -step
        case 124: dx = step
        case 125: dy = -step
        case 126: dy = step
        default: return false
        }
        let current = NSEvent.mouseLocation
        let target = NSPoint(x: current.x + dx, y: current.y + dy)
        // CGWarpMouseCursorPosition takes Quartz (top-left origin) coordinates.
        let primaryH = NSScreen.screens.first?.frame.height ?? w.frame.maxY
        CGWarpMouseCursorPosition(CGPoint(x: target.x, y: primaryH - target.y))
        CGAssociateMouseAndMouseCursorPosition(1)   // no input freeze after the warp
        let local = convert(w.convertPoint(fromScreen: target), from: nil)
        mousePos = local
        mouseInside = bounds.contains(local)
        if let s = dragStart { liveSelectionRect = makeRect(s, local) } else { updateHoveredWindow() }
        needsDisplay = true
        return true
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {   // ESC
            if editingTextField != nil { window?.makeFirstResponder(self) }
            else if viewModel?.showsShortcutHelp == true { viewModel?.showsShortcutHelp = false }
            else { delegate?.overlayViewDidCancel(self) }
            return
        }
        if event.keyCode == 36 || event.keyCode == 76 { requestFinish(); return }  // Return/Enter
        if (123...126).contains(event.keyCode),
           nudgeCursor(keyCode: event.keyCode, shift: event.modifierFlags.contains(.shift)) { return }
        // ⌘Z / ⇧⌘Z — undo and redo (a live text field keeps its own undo)
        if event.keyCode == 6 && event.modifierFlags.contains(.command) && editingTextField == nil,
           let vm = viewModel {
            if event.modifierFlags.contains(.shift) { vm.redo() } else { vm.undo() }
            selectedAnnotation = nil; selectedAnnotations.removeAll()
            needsDisplay = true; return
        }
        // ⌘C / ⌘S — finish straight to the clipboard or to a file.
        if event.modifierFlags.contains(.command), editingTextField == nil, let vm = viewModel,
           let character = event.charactersIgnoringModifiers?.lowercased().first,
           character == "c" || character == "s" {
            guard vm.hasSelection else { return }
            vm.finishIntent = character == "c" ? .copyOnly : .saveOnly
            requestFinish()
            return
        }
        if handleToolShortcut(event) { return }
        if (event.keyCode == 51 || event.keyCode == 117), let vm = viewModel {
            guard selectedAnnotation != nil || !selectedAnnotations.isEmpty else { return }
            vm.pushUndo()
            if !selectedAnnotations.isEmpty {
                vm.annotations.removeAll { selectedAnnotations.contains(ObjectIdentifier($0)) }
                selectedAnnotations.removeAll()
                selectedAnnotation = nil
            } else if let sel = selectedAnnotation {
                vm.annotations.removeAll { $0 === sel }
                selectedAnnotation = nil
            }
            needsDisplay = true; return
        }
        super.keyDown(with: event)
    }

    /// Single-key tool switching, plus `?` for the cheat sheet.
    ///
    /// Only fires with no command/option/control held and no text field open, so
    /// typing into an annotation never changes the tool under the user.
    private func handleToolShortcut(_ event: NSEvent) -> Bool {
        guard editingTextField == nil, let vm = viewModel else { return false }
        let blocking: NSEvent.ModifierFlags = [.command, .option, .control]
        guard event.modifierFlags.isDisjoint(with: blocking) else { return false }
        guard let character = event.charactersIgnoringModifiers?.first else { return false }

        if character == "?" {
            vm.showsShortcutHelp.toggle()
            return true
        }
        guard let tool = AnnotationTool.forShortcut(character), vm.offers(tool) else { return false }
        vm.activeTool = tool
        selectedAnnotation = nil
        selectedAnnotations.removeAll()
        needsDisplay = true
        return true
    }

    private func beginTextInput(at pt: NSPoint, vm: OverlayViewModel) {
        guard editingTextField == nil else { return }
        let field = makeAnnotationTextField(
            frame: NSRect(x: pt.x, y: pt.y, width: 200, height: vm.fontSize + 14),
            color: vm.strokeColor,
            font: NSFont.systemFont(ofSize: vm.fontSize, weight: .semibold),
            placeholder: "Type…")
        editingTextField = field; window?.makeFirstResponder(field)
        editingObserver = NotificationCenter.default.addObserver(
            forName: NSControl.textDidEndEditingNotification, object: field, queue: .main
        ) { [weak self, weak field] _ in
            guard let self, let field else { return }
            let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            field.removeFromSuperview(); self.editingTextField = nil
            self.editingBox?.removeFromSuperview(); self.editingBox = nil
            if !text.isEmpty {
                vm.addAnnotation(TextAnnotation(origin: pt, text: text,
                                                color: vm.strokeColor, fontSize: vm.fontSize))
            }
            self.needsDisplay = true
            if let obs = self.editingObserver { NotificationCenter.default.removeObserver(obs) }
            self.editingObserver = nil
        }
    }

    private func beginTextOutlineInput(at pt: NSPoint, vm: OverlayViewModel) {
        guard editingTextField == nil else { return }
        let field = makeAnnotationTextField(
            frame: NSRect(x: pt.x, y: pt.y, width: 200, height: vm.fontSize + 14),
            color: vm.strokeColor,
            font: NSFont.systemFont(ofSize: vm.fontSize, weight: .semibold),
            placeholder: "Outlined text…")
        editingTextField = field; window?.makeFirstResponder(field)
        editingObserver = NotificationCenter.default.addObserver(
            forName: NSControl.textDidEndEditingNotification, object: field, queue: .main
        ) { [weak self, weak field] _ in
            guard let self, let field else { return }
            let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            field.removeFromSuperview(); self.editingTextField = nil
            self.editingBox?.removeFromSuperview(); self.editingBox = nil
            if !text.isEmpty {
                vm.addAnnotation(TextOutlineAnnotation(origin: pt, text: text, color: vm.strokeColor, fontSize: vm.fontSize))
            }
            self.needsDisplay = true
            if let obs = self.editingObserver { NotificationCenter.default.removeObserver(obs) }
            self.editingObserver = nil
        }
    }

    private func beginTextBackgroundInput(at pt: NSPoint, vm: OverlayViewModel) {
        guard editingTextField == nil else { return }
        let field = makeAnnotationTextField(
            frame: NSRect(x: pt.x, y: pt.y, width: 200, height: vm.fontSize + 14),
            color: vm.strokeColor,
            font: NSFont.systemFont(ofSize: vm.fontSize, weight: .semibold),
            placeholder: "Background text…")
        editingTextField = field; window?.makeFirstResponder(field)
        editingObserver = NotificationCenter.default.addObserver(
            forName: NSControl.textDidEndEditingNotification, object: field, queue: .main
        ) { [weak self, weak field] _ in
            guard let self, let field else { return }
            let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            field.removeFromSuperview(); self.editingTextField = nil
            self.editingBox?.removeFromSuperview(); self.editingBox = nil
            if !text.isEmpty {
                // Background is complementary to stroke: dark label ↔ light bg
                let bg: NSColor = vm.strokeColor.isLight ? .black : .white
                vm.addAnnotation(TextBackgroundAnnotation(origin: pt, text: text, color: vm.strokeColor,
                                                          fontSize: vm.fontSize, backgroundColor: bg))
            }
            self.needsDisplay = true
            if let obs = self.editingObserver { NotificationCenter.default.removeObserver(obs) }
            self.editingObserver = nil
        }
    }

    private func beginBalloonTextInput(balloon: SpeechBalloonAnnotation, vm: OverlayViewModel) {
        guard editingTextField == nil else { return }
        let pad: CGFloat = 10
        let fieldRect = balloon.rect.insetBy(dx: pad, dy: pad)
        let field = NSTextField(frame: fieldRect)
        field.isBordered = false; field.drawsBackground = false
        field.textColor = balloon.color
        field.font = NSFont.systemFont(ofSize: balloon.fontSize, weight: .regular)
        field.placeholderString = "Type…"
        field.focusRingType = .default
        addSubview(field); editingTextField = field; window?.makeFirstResponder(field)
        editingObserver = NotificationCenter.default.addObserver(
            forName: NSControl.textDidEndEditingNotification, object: field, queue: .main
        ) { [weak self, weak field, weak balloon] _ in
            guard let self, let field, let balloon else { return }
            let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty {
                vm.undo()
            } else {
                balloon.text = text
            }
            field.removeFromSuperview(); self.editingTextField = nil
            self.editingBox?.removeFromSuperview(); self.editingBox = nil
            self.needsDisplay = true
            if let obs = self.editingObserver { NotificationCenter.default.removeObserver(obs) }
            self.editingObserver = nil
        }
    }

    private func updateHoveredWindow() {
        guard options.detectWindows, let w = window else { hoveredWindowRect = nil; return }
        let sp = w.convertToScreen(NSRect(origin: mousePos.unflipped(in: bounds), size: .zero)).origin
        // `sp` is AppKit space and SCWindow.frame is Quartz space; compare like with like.
        // Comparing them directly picked the window mirrored across the screen's middle.
        // Topmost first, so the first match is the one that can be seen.
        let hit = scWindows.lazy
            .map(\.appKitFrame)
            .first { $0.contains(sp) && $0.width > 10 && $0.height > 10 }
        // Clip to this display so a window spanning two screens highlights per screen.
        hoveredWindowRect = hit.map { $0.intersection(w.frame) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    private func moveAnnotation(_ ann: Annotation, dx: CGFloat, dy: CGFloat) {
        // Rect-based annotations — use the RectResizable protocol to avoid a type switch.
        if let r = ann as? RectResizable { r.rect = r.rect.offsetBy(dx: dx, dy: dy); return }
        // Remaining annotation types that store custom geometry.
        switch ann {
        case let a as ArrowAnnotation:
            a.start = .init(x: a.start.x+dx, y: a.start.y+dy)
            a.end   = .init(x: a.end.x+dx,   y: a.end.y+dy)
        case let l as LineAnnotation:
            l.start = .init(x: l.start.x+dx, y: l.start.y+dy)
            l.end   = .init(x: l.end.x+dx,   y: l.end.y+dy)
        case let ru as RulerAnnotation:
            ru.start = .init(x: ru.start.x+dx, y: ru.start.y+dy)
            ru.end   = .init(x: ru.end.x+dx,   y: ru.end.y+dy)
        case let t as TextAnnotation:
            t.origin = .init(x: t.origin.x+dx, y: t.origin.y+dy)
        case let t as TextOutlineAnnotation:
            t.origin = .init(x: t.origin.x+dx, y: t.origin.y+dy)
        case let t as TextBackgroundAnnotation:
            t.origin = .init(x: t.origin.x+dx, y: t.origin.y+dy)
        case let p as PenAnnotation:
            p.points = p.points.map { .init(x: $0.x+dx, y: $0.y+dy) }
        case let fa as FreehandArrowAnnotation:
            fa.points = fa.points.map { .init(x: $0.x+dx, y: $0.y+dy) }
        case let s as StepAnnotation:
            s.center = .init(x: s.center.x+dx, y: s.center.y+dy)
        case let em as EmojiAnnotation:
            em.origin = .init(x: em.origin.x+dx, y: em.origin.y+dy)
        case let cu as CursorAnnotation:
            cu.origin = .init(x: cu.origin.x+dx, y: cu.origin.y+dy)
        case let im as ImageAnnotation:
            im.origin = .init(x: im.origin.x+dx, y: im.origin.y+dy)
        default: break
        }
    }

    private func beginEmojiInput(at pt: NSPoint, vm: OverlayViewModel) {
        guard editingTextField == nil else { return }
        let field = NSTextField(frame: NSRect(x: pt.x, y: pt.y, width: 80, height: CGFloat(vm.emojiSize) + 16))
        field.isBordered = false; field.drawsBackground = false
        field.textColor = .white
        field.font = NSFont.systemFont(ofSize: vm.emojiSize)
        field.placeholderString = "🙂"
        field.focusRingType = .default
        field.alignment = .center
        let box = NSBox(frame: field.frame.insetBy(dx: -4, dy: -4))
        box.boxType = .custom; box.cornerRadius = 8; box.borderWidth = 0.5
        box.borderColor = NSColor.white.withAlphaComponent(0.18)
        box.fillColor = NSColor.black.withAlphaComponent(0.68)
        addSubview(box); editingBox = box; addSubview(field); editingTextField = field; window?.makeFirstResponder(field)
        editingObserver = NotificationCenter.default.addObserver(
            forName: NSControl.textDidEndEditingNotification, object: field, queue: .main
        ) { [weak self, weak field] _ in
            guard let self, let field else { return }
            let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            field.removeFromSuperview(); self.editingTextField = nil
            self.editingBox?.removeFromSuperview(); self.editingBox = nil
            if !text.isEmpty {
                vm.addAnnotation(EmojiAnnotation(origin: pt, emoji: text, fontSize: vm.emojiSize))
            }
            self.needsDisplay = true
            if let obs = self.editingObserver { NotificationCenter.default.removeObserver(obs) }
            self.editingObserver = nil
        }
    }

    /// Smart Eraser: radius-based brush that trims pen/freehandArrow strokes point-by-point;
    /// fully removes other annotation types if the brush center hits them.
    private func eraseAnnotation(at pt: NSPoint, vm: OverlayViewModel, radius: CGFloat = 16) {
        var didChange = false

        vm.annotations = vm.annotations.compactMap { ann -> Annotation? in
            // Pen stroke — remove points inside the eraser circle
            if let pen = ann as? PenAnnotation {
                let before = pen.points.count
                pen.points = pen.points.filter { hypot($0.x - pt.x, $0.y - pt.y) > radius }
                if pen.points.count != before { didChange = true }
                return pen.points.count > 1 ? pen : nil
            }
            // Freehand arrow — same treatment
            if let fa = ann as? FreehandArrowAnnotation {
                let before = fa.points.count
                fa.points = fa.points.filter { hypot($0.x - pt.x, $0.y - pt.y) > radius }
                if fa.points.count != before { didChange = true }
                return fa.points.count > 1 ? fa : nil
            }
            // All other annotations — whole-annotation erase if hit
            if ann.hitTest(pt) { didChange = true; return nil }
            return ann
        }

        if didChange { needsDisplay = true }
    }

    private func openImagePicker(at pt: NSPoint, vm: OverlayViewModel) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .gif, .tiff, .heic]
        panel.canChooseFiles = true; panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        // The overlay covers everything at the usual level.
        if let window { panel.level = window.level }
        panel.begin { [weak self] result in
            guard result == .OK, let url = panel.url,
                  let img = NSImage(contentsOf: url) else { return }
            Task { @MainActor [weak self, weak vm] in
                guard let self, let vm else { return }
                vm.addAnnotation(ImageAnnotation(origin: pt, image: img))
                self.needsDisplay = true
            }
        }
    }

    private func toScreen(_ r: NSRect) -> CGRect {
        guard let w = window else { return r }
        return w.convertToScreen(NSRect(x: r.minX, y: bounds.height - r.maxY,
                                        width: r.width, height: r.height))
    }

    private func toViewRect(_ s: CGRect) -> NSRect {
        guard let w = window else { return s }
        let l = CGRect(x: s.minX - w.frame.minX, y: s.minY - w.frame.minY,
                       width: s.width, height: s.height)
        return NSRect(x: l.minX, y: bounds.height - l.maxY, width: l.width, height: l.height)
    }

    private func makeRect(_ a: NSPoint, _ b: NSPoint) -> NSRect {
        NSRect(x: min(a.x,b.x), y: min(a.y,b.y), width: abs(b.x-a.x), height: abs(b.y-a.y))
    }

    /// Square-constrained rect (Shift key for rect/ellipse).
    private func makeSquare(_ a: NSPoint, _ b: NSPoint) -> NSRect {
        let side = min(abs(b.x - a.x), abs(b.y - a.y))
        let x = b.x >= a.x ? a.x : a.x - side
        let y = b.y >= a.y ? a.y : a.y - side
        return NSRect(x: x, y: y, width: side, height: side)
    }

    /// Snaps `to` to the nearest 45° direction from `from` (Shift-constrained line/arrow).
    private func angleSnapped(from a: NSPoint, to b: NSPoint) -> NSPoint {
        let dx = b.x - a.x, dy = b.y - a.y
        let len = hypot(dx, dy)
        guard len > 0 else { return b }
        let angle = atan2(dy, dx)
        let snapped = (angle / (.pi / 4)).rounded() * (.pi / 4)
        return NSPoint(x: a.x + len * cos(snapped), y: a.y + len * sin(snapped))
    }
}

private extension NSPoint {
    func unflipped(in bounds: NSRect) -> NSPoint { NSPoint(x: x, y: bounds.height - y) }
}

private extension NSColor {
    /// Returns true when the perceived luminance is above 0.5 (i.e. colour is light).
    var isLight: Bool {
        guard let c = usingColorSpace(.deviceRGB) else { return false }
        let r = c.redComponent, g = c.greenComponent, b = c.blueComponent
        return 0.299 * r + 0.587 * g + 0.114 * b > 0.5
    }
}

