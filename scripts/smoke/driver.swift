// Drives the real app on a Mac with a screen: shows a test picture, sends mouse
// and key events, and compares images. Used by run.sh.
import AppKit

let args = CommandLine.arguments
func number(_ index: Int) -> CGFloat { CGFloat(Double(args[index]) ?? 0) }

func post(_ type: CGEventType, _ point: CGPoint) {
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?
        .post(tap: .cghidEventTap)
    usleep(40_000)
}

func load(_ path: String) -> (pixels: [UInt8], width: Int, height: Int)? {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
    var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let context = CGContext(
        data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8,
        bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return (pixels, image.width, image.height)
}

final class Pattern: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let size: CGFloat = 60
        for row in 0...Int(bounds.height / size) {
            for column in 0...Int(bounds.width / size) {
                NSColor(srgbRed: CGFloat(column * 37 % 200 + 40) / 255,
                        green: CGFloat(row * 53 % 200 + 40) / 255,
                        blue: CGFloat((row * 7 + column * 11) % 200 + 40) / 255, alpha: 1).setFill()
                let cell = NSRect(x: CGFloat(column) * size, y: CGFloat(row) * size, width: size, height: size)
                cell.fill()
                ("\(column),\(row)" as NSString).draw(
                    at: NSPoint(x: cell.minX + 6, y: cell.minY + 20),
                    withAttributes: [.font: NSFont.boldSystemFont(ofSize: 16), .foregroundColor: NSColor.white])
            }
        }
    }
}

switch args[1] {
case "pattern":
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let frame = NSScreen.screens[0].frame
    let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = Pattern(frame: frame)
    // Behind every ordinary window, even after a click on it.
    window.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    window.orderFrontRegardless()
    app.run()
case "drag":
    let (from, to) = (CGPoint(x: number(2), y: number(3)), CGPoint(x: number(4), y: number(5)))
    post(.mouseMoved, from)
    post(.leftMouseDown, from)
    for step in 1...10 {
        let part = CGFloat(step) / 10
        post(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part))
    }
    post(.leftMouseUp, to)
case "click":
    let point = CGPoint(x: number(2), y: number(3))
    post(.mouseMoved, point); post(.leftMouseDown, point); post(.leftMouseUp, point)
case "key":
    var flags: CGEventFlags = []
    for name in args.dropFirst(3) {
        switch name {
        case "cmd": flags.insert(.maskCommand)
        case "shift": flags.insert(.maskShift)
        case "ctrl": flags.insert(.maskControl)
        default: flags.insert(.maskAlternate)
        }
    }
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(args[2]) ?? 0, keyDown: down)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
        usleep(60_000)
    }
case "crop":
    // crop in.png out.png x y width height, from the top left
    let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: args[2]) as CFURL, nil)!
    let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
    let part = image.cropping(to: CGRect(x: number(4), y: number(5), width: number(6), height: number(7)))!
    let out = CGImageDestinationCreateWithURL(URL(fileURLWithPath: args[3]) as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(out, part, nil)
    CGImageDestinationFinalize(out)
case "compare":
    guard let first = load(args[2]), let second = load(args[3]) else { print("FAIL unreadable"); exit(1) }
    print("sizes \(first.width)x\(first.height) \(second.width)x\(second.height)")
    let width = min(first.width, second.width), height = min(first.height, second.height)
    var total = 0
    for y in 0..<height {
        for x in 0..<width {
            for channel in 0..<3 {
                total += abs(Int(first.pixels[(y * first.width + x) * 4 + channel])
                    - Int(second.pixels[(y * second.width + x) * 4 + channel]))
            }
        }
    }
    let difference = Double(total) / Double(width * height * 3)
    let sameSize = abs(first.width - second.width) <= 2 && abs(first.height - second.height) <= 2
    print("mean difference \(difference)")
    print(difference < 12 && sameSize ? "PASS" : "FAIL")
    exit(difference < 12 && sameSize ? 0 : 1)
default:
    print("screen \(NSScreen.screens.map { "\($0.frame) x\($0.backingScaleFactor)" })")
}
