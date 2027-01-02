// judge masks dir originX originY scale anchorX anchorY | judge scroll file scale full|part | judge media file tone|silent
import AVFoundation
import AppKit
import CoreImage
func find(_ d: String) -> String? { (try? FileManager.default.subpathsOfDirectory(atPath: d))?.first { $0.hasSuffix(".png") }.map { d + "/" + $0 } }
func cg(_ f: String) -> CGImage { CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(URL(fileURLWithPath: f) as CFURL, nil)!, 0, nil)! }
struct Px { var p: [UInt8]; let w, h: Int
  init(_ i: CGImage) { w = i.width; h = i.height; p = [UInt8](repeating: 0, count: w * h * 4)
    let info = CGImageAlphaInfo.premultipliedLast.rawValue
    CGContext(data: &p, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info)!.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h)) }
  func c(_ x: Int, _ y: Int, _ k: Int) -> Int { Int(p[(y * w + x) * 4 + k]) } }
let a = CommandLine.arguments; var good = true
func say(_ ok: Bool, _ s: String) { print("  \(ok ? "PASS" : "FAIL") \(s)"); if !ok { good = false } }
switch a[1] {
case "masks":
  let n = a[2], ox = Double(a[3])!, oy = Double(a[4])!, sc = Double(a[5])!, ax = Double(a[6])!, ay = Double(a[7])!
  guard let mf = find(n + "-masked"), let bf = find(n + "-plain") else { say(false, "\(n): no capture"); break }
  let bi = cg(bf), m = Px(cg(mf)), b = Px(bi); print("\(n) \(m.w)x\(m.h)"); guard m.w == b.w, m.h == b.h else { say(false, "sizes differ"); break }
  let all = CGRect(x: 0, y: 0, width: m.w, height: m.h)
  func r(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect { CGRect(x: (ax + x - ox) * sc, y: (ay + y - oy) * sc, width: w * sc, height: h * sc).intersection(all).integral }
  let R = [r(100, 60, 120, 60), r(260.5, 60.5, 100, 60), r(100, 160, 240, 100), r(380, 160, 240, 100)]
  guard !R.contains(where: { $0.isEmpty || $0.isNull }) else { say(false, "mask outside the picture"); break }
  for (k, q) in R.prefix(2).enumerated() { var miss = 0, over = 0
    for y in max(0, Int(q.minY) - 20)..<min(m.h, Int(q.maxY) + 20) { for x in max(0, Int(q.minX) - 20)..<min(m.w, Int(q.maxX) + 20) {
      let black = m.c(x, y, 0) + m.c(x, y, 1) + m.c(x, y, 2) == 0, inside = q.contains(CGPoint(x: x, y: y)); if inside && !black { miss += 1 }; if !inside && black { over += 1 } } }
    say(miss == 0 && over == 0, "solid \(k): \(miss) uncovered, \(over) too many") }
  let area = r(40, 20, 640, 300); var changed = 0
  for y in Int(area.minY)..<Int(area.maxY) { for x in Int(area.minX)..<Int(area.maxX) where !R.contains(where: { $0.contains(CGPoint(x: x, y: y)) }) { for k in 0..<3 where abs(m.c(x, y, k) - b.c(x, y, k)) > 3 { changed += 1; break } } }
  say(changed == 0, "outside the masks: \(changed) pixels changed")
  let ctx = CIContext()
  for (name, q) in [("blur", R[2]), ("pixelate", R[3])] { let blur = name == "blur", e: CGFloat = blur ? 20 : 0
    let ex = q.insetBy(dx: -e, dy: -e).intersection(all), crop = bi.cropping(to: ex)!
    let f = CIFilter(name: blur ? "CIGaussianBlur" : "CIPixellate")!; f.setValue(CIImage(cgImage: crop).clampedToExtent(), forKey: kCIInputImageKey)
    if blur { f.setValue(20, forKey: kCIInputRadiusKey) } else { f.setValue(16, forKey: kCIInputScaleKey); f.setValue(CIVector(x: ex.width / 2, y: ex.height / 2), forKey: kCIInputCenterKey) }
    let want = Px(ctx.createCGImage(f.outputImage!, from: CGRect(x: q.minX - ex.minX, y: ex.maxY - q.maxY, width: q.width, height: q.height))!); var s = 0
    for y in 0..<want.h { for x in 0..<want.w { for k in 0..<3 { s += abs(want.c(x, y, k) - m.c(x + Int(q.minX), y + Int(q.minY), k)) } } }
    let d = Double(s) / Double(want.w * want.h * 3); say(d < 1.5, String(format: "%@ differs from the filter by %.2f", name, d)) }
case "scroll":
  guard let f = find(a[2]) else { say(false, "no capture"); break }
  let i = Px(cg(f)), sc = Int(a[3])!; print("\(a[2]) \(i.w)x\(i.h)"); var runs: [(Int, Int)] = [], headers = 0, was = false
  for y in 0..<i.h { let x = 60 * sc, q = (i.c(x, y, 0), i.c(x, y, 1), i.c(x, y, 2))
    let red = q.0 > 170 && q.1 < 60 && q.2 < 60; if red && !was { headers += 1 }; was = red
    guard abs(q.2 - 128) < 14, (q.0 - 34) >= 0, (q.1 - 34) >= 0, !red else { continue }
    let n = Int((Double(q.0 - 40) / 12).rounded()) + 16 * Int((Double(q.1 - 40) / 12).rounded())
    if let l = runs.last, l.0 == n { runs[runs.count - 1].1 += 1 } else { runs.append((n, 1)) } }
  let seq = runs.map(\.0), short = runs.dropLast().filter { abs($0.1 - 40 * sc) > 2 }; print("  rows \(seq.first ?? -1)...\(seq.last ?? -1), \(seq.count) in all, headers \(headers)")
  say(seq == Array(0..<seq.count), "rows in order, none missing or repeated"); say(short.isEmpty, "every row whole (\(short.prefix(4)))"); say(headers == 1, "header once")
  if a[4] == "full" { say(seq.last == 149, "reached the end") } else { say(seq.count > 8 && seq.count < 145, "stopped part way and kept the rest") }
default:
  let asset = AVURLAsset(url: URL(fileURLWithPath: a[2])); let t = asset.duration.seconds; say(t > 2.5, String(format: "plays, %.1f s", t))
  let g = AVAssetImageGenerator(asset: asset); if let f = try? g.copyCGImage(at: CMTime(seconds: 1, preferredTimescale: 600), actualTime: nil) { let p = Px(f); var lo = 255, hi = 0; for k in stride(from: 0, to: p.p.count, by: 997) { lo = min(lo, Int(p.p[k])); hi = max(hi, Int(p.p[k])) }; say(hi - lo > 60, "has a picture \(p.w)x\(p.h)") } else { say(false, "no frame") }
  guard let track = asset.tracks(withMediaType: .audio).first else { say(a[3] == "silent", "no sound track"); break }
  let rd = try! AVAssetReader(asset: asset), o = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false, AVNumberOfChannelsKey: 1, AVSampleRateKey: 48000])
  rd.add(o); rd.startReading(); var v: [Double] = []
  while let sb = o.copyNextSampleBuffer(), let bb = CMSampleBufferGetDataBuffer(sb) { let n = CMBlockBufferGetDataLength(bb); var d = [Int16](repeating: 0, count: n / 2); CMBlockBufferCopyDataBytes(bb, atOffset: 0, dataLength: n, destination: &d); v += d.map { Double($0) / 32768 } }
  func level(_ hz: Double, _ s: ArraySlice<Double>) -> Double { var re = 0.0, im = 0.0; for (k, x) in s.enumerated() { let w = 2 * Double.pi * hz * Double(k) / 48000; re += x * cos(w); im += x * sin(w) }; return 2 * sqrt(re * re + im * im) / Double(max(s.count, 1)) }
  let mid = v.dropFirst(v.count / 3).prefix(48000), on = level(1000, mid), off = level(1730, mid); print(String(format: "  sound %.1f s, 1000 Hz %.4f, 1730 Hz %.4f", Double(v.count) / 48000, on, off))
  say(on > 0.01 && on > off * 10, "the tone that was played is in the recording"); say(abs(Double(v.count) / 48000 - t) < 0.7, "sound as long as the picture")
}
exit(good ? 0 : 1)
