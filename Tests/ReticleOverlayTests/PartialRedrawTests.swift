import AppKit
import XCTest
@testable import ReticleOverlay

/// Mouse moves redraw only part of the overlay. What was left alone has to be
/// what a full redraw would have put there, or the old loupe and border stay behind.
@MainActor
final class PartialRedrawTests: XCTestCase {

    private final class RecordingView: OverlayView {
        var dirty: [NSRect] = []

        override func setNeedsDisplay(_ invalidRect: NSRect) {
            dirty.append(invalidRect)
            super.setNeedsDisplay(invalidRect)
        }

        override var needsDisplay: Bool {
            get { super.needsDisplay }
            set {
                if newValue { dirty.append(bounds) }
                super.needsDisplay = newValue
            }
        }
    }

    private let size = NSSize(width: 1000, height: 700)
    private var window: NSWindow?
    private var scale: CGFloat { window?.backingScaleFactor ?? 1 }

    override func tearDown() {
        window = nil
        super.tearDown()
    }

    private func makeContext() throws -> CGContext {
        try XCTUnwrap(CGContext(
            data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    }

    private func makeView() throws -> (view: RecordingView, model: OverlayViewModel) {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        self.window = window

        // Nothing repeats, so a patch left over from another place shows.
        let background = try makeContext()
        for index in 0..<400 {
            let shade = CGFloat(index % 23) / 23
            background.setFillColor(red: shade, green: 1 - shade, blue: CGFloat(index % 7) / 7, alpha: 1)
            background.fill(CGRect(x: index % 20 * 50, y: index / 20 * 35, width: 50, height: 35)
                .applying(CGAffineTransform(scaleX: scale, y: scale)))
        }
        let view = RecordingView(backgroundImage: try XCTUnwrap(background.makeImage()), scaleFactor: scale)
        window.contentView = view
        let model = OverlayViewModel()
        view.viewModel = model
        return (view, model)
    }

    /// Draws the view the way AppKit does: clipped to the areas that asked for it.
    private func paint(_ view: NSView, areas: [NSRect], into context: CGContext) {
        guard !areas.isEmpty else { return }
        context.saveGState()
        context.translateBy(x: 0, y: size.height * scale)
        context.scaleBy(x: scale, y: -scale)
        context.clip(to: areas)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        view.draw(view.bounds)
        NSGraphicsContext.restoreGraphicsState()
        context.restoreGState()
    }

    /// Pixels that differ visibly between two contexts of the same layout.
    private func differences(_ left: CGContext, _ right: CGContext) throws -> Int {
        let count = left.bytesPerRow * left.height
        let first = try XCTUnwrap(left.data).assumingMemoryBound(to: UInt8.self)
        let second = try XCTUnwrap(right.data).assumingMemoryBound(to: UInt8.self)
        return (0..<count).reduce(0) { $0 + (abs(Int(first[$1]) - Int(second[$1])) > 2 ? 1 : 0) }
    }

    private func event(_ type: NSEvent.EventType, at point: NSPoint) throws -> NSEvent {
        // Window coordinates count from the bottom.
        try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: NSPoint(x: point.x, y: size.height - point.y), modifierFlags: [],
            timestamp: 0, windowNumber: window?.windowNumber ?? 0, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1))
    }

    /// Runs `steps`, painting after each only what it asked for, and compares
    /// with a full redraw every time.
    private func check(
        _ view: RecordingView, steps: [(name: String, run: () throws -> Void)]
    ) throws {
        let screen = try makeContext()
        paint(view, areas: [view.bounds], into: screen)
        for step in steps {
            view.dirty = []
            try step.run()
            paint(view, areas: view.dirty, into: screen)
            let full = try makeContext()
            paint(view, areas: [view.bounds], into: full)
            XCTAssertEqual(try differences(screen, full), 0, step.name)
        }
    }

    /// Middle, then each corner, where the loupe changes sides, then a small step.
    private let path = [
        NSPoint(x: 400, y: 300), NSPoint(x: 407, y: 302.5), NSPoint(x: 990, y: 690), NSPoint(x: 5, y: 690),
        NSPoint(x: 995, y: 4), NSPoint(x: 3, y: 3), NSPoint(x: 500, y: 350),
    ]

    func testMovingTheCursorLeavesNothingBehind() throws {
        let (view, _) = try makeView()
        try check(view, steps: path.map { point in
            ("move to \(point)", { view.mouseMoved(with: try self.event(.mouseMoved, at: point)) })
        })
    }

    func testMovingWithTheScreenCrosshairLeavesNothingBehind() throws {
        let key = "regionShowScreenCrosshair"
        let before = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(before, forKey: key) }
        UserDefaults.standard.set(true, forKey: key)
        let (view, _) = try makeView()
        try check(view, steps: path.map { point in
            ("move to \(point)", { view.mouseMoved(with: try self.event(.mouseMoved, at: point)) })
        })
    }

    func testDraggingASelectionLeavesNothingBehind() throws {
        let (view, _) = try makeView()
        let start = NSPoint(x: 400, y: 300)
        // Growing, shrinking, crossing the start, and edges the label moves away from.
        let ends = [
            NSPoint(x: 401, y: 301), NSPoint(x: 405, y: 330), NSPoint(x: 700, y: 500.5), NSPoint(x: 720, y: 510),
            NSPoint(x: 600, y: 420), NSPoint(x: 995, y: 695), NSPoint(x: 200, y: 100), NSPoint(x: 4, y: 3),
            NSPoint(x: 390, y: 295),
        ]
        let drags = ends.map { point in
            ("drag to \(point)", { view.mouseDragged(with: try self.event(.leftMouseDragged, at: point)) })
        }
        try check(view, steps: [
            ("move", { view.mouseMoved(with: try self.event(.mouseMoved, at: start)) }),
            ("press", { view.mouseDown(with: try self.event(.leftMouseDown, at: start)) }),
        ] + drags)
    }

    func testMovingRedrawsASmallPart() throws {
        let (view, _) = try makeView()
        view.mouseMoved(with: try event(.mouseMoved, at: NSPoint(x: 400, y: 300)))
        view.dirty = []
        view.mouseMoved(with: try event(.mouseMoved, at: NSPoint(x: 410, y: 305)))
        XCTAssertFalse(view.dirty.isEmpty)
        let area = view.dirty.reduce(0) { $0 + $1.width * $1.height }
        XCTAssertLessThan(area, size.width * size.height / 4)
    }

    /// The toolbar changes the model, and nothing else tells the view.
    func testAChangeInTheModelRedrawsEverything() throws {
        let (view, model) = try makeView()
        view.dirty = []
        model.activeTool = .arrow
        XCTAssertTrue(view.dirty.contains(view.bounds))
    }
}
