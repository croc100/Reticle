// stage pattern | stage page | stage cover
import AppKit
import WebKit
final class P: NSView { var seed: UInt64 = 1; override var isFlipped: Bool { true }
  override func draw(_ r: NSRect) { var s = seed
    func n() -> CGFloat { s = s &* 6364136223846793005 &+ 1442695040888963407; return CGFloat((s >> 33) % 200 + 40) / 255 }
    for y in stride(from: 0, to: bounds.height, by: 20) { for x in stride(from: 0, to: bounds.width, by: 20) {
      NSColor(srgbRed: n(), green: n(), blue: n(), alpha: 1).setFill(); NSRect(x: x, y: y, width: 20, height: 20).fill() } } } }
let app = NSApplication.shared; app.setActivationPolicy(.regular); var keep: [NSWindow] = []
switch CommandLine.arguments[1] {
case "pattern":
  for (i, s) in NSScreen.screens.enumerated() {
    let w = NSWindow(contentRect: s.frame, styleMask: .borderless, backing: .buffered, defer: false)
    let v = P(); v.seed = UInt64(i + 7); w.contentView = v; w.level = .statusBar; w.setFrame(s.frame, display: true); w.orderFrontRegardless(); keep.append(w) }
case "page":
  let w = NSWindow(contentRect: NSRect(x: 100, y: 60, width: 700, height: 560), styleMask: [.titled], backing: .buffered, defer: false)
  w.title = "VT page"; let web = WKWebView(frame: w.contentView!.bounds); web.autoresizingMask = [.width, .height]; w.contentView!.addSubview(web)
  var rows = ""; for i in 0..<150 { rows += "<div style='height:40px;display:flex'><i style='width:200px;background:rgb(\(40 + i % 16 * 12),\(40 + i / 16 * 12),128)'></i><b style='padding:8px'>Row \(i) — \(i * 7919 % 1000)</b></div>" }
  web.loadHTMLString("<body style='margin:0;font:16px sans-serif;background:#fff'><div style='position:sticky;top:0;height:50px;background:#c00;color:#fff'>Sticky header</div>\(rows)</body>", baseURL: nil)
  w.orderFrontRegardless(); app.activate(ignoringOtherApps: true); keep.append(w)
default:
  let w = NSWindow(contentRect: NSRect(x: 200, y: 100, width: 500, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
  w.title = "VT cover"; w.backgroundColor = .green; w.orderFrontRegardless(); app.activate(ignoringOtherApps: true); keep.append(w)
}
app.run()
