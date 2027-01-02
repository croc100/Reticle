// Test branch only. Runs commands from /tmp/vt/command through the app's own code.
import AppKit
import Defaults
import ReticleCapture
import ReticleCore

@MainActor enum VTHook {
    static let root = URL(fileURLWithPath: "/tmp/vt")
    static func log(_ text: String) {
        let url = root.appendingPathComponent("hook.log")
        let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        try? (old + text + "\n").write(to: url, atomically: true, encoding: .utf8)
    }
    static func start() {
        Defaults[.captureSoundEnabled] = false
        Defaults[.recordingShowNotification] = false
        Defaults[.afterCaptureOptions] = [.saveToFile]
        log("start screen=\(CGPreflightScreenCaptureAccess()) ax=\(AXIsProcessTrusted())")
        Task { @MainActor in
            let file = root.appendingPathComponent("command")
            while true {
                try? await Task.sleep(nanoseconds: 200_000_000)
                guard let line = try? String(contentsOf: file, encoding: .utf8) else { continue }
                try? FileManager.default.removeItem(at: file)
                await run(line.split(whereSeparator: \.isWhitespace).map(String.init))
                try? Data().write(to: root.appendingPathComponent("done"))
            }
        }
    }
    static func folder(_ name: String) -> URL {
        let url = root.appendingPathComponent("out/\(name)")
        try? FileManager.default.removeItem(at: url)
        Defaults[.screenshotsDirectory] = url
        return url
    }
    static func wait(_ url: URL, _ seconds: Double) async {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            try? await Task.sleep(nanoseconds: 250_000_000)
            if let found = try? FileManager.default.subpathsOfDirectory(atPath: url.path), found.contains(where: { $0.contains(".") }) {
                try? await Task.sleep(nanoseconds: 700_000_000)
                log("ok \(url.lastPathComponent)")
                return
            }
        }
        log("TIMEOUT \(url.lastPathComponent)")
    }
    static func run(_ a: [String]) async {
        let c = CaptureCoordinator.shared
        func n(_ i: Int) -> CGFloat { CGFloat(Double(a[i]) ?? 0) }
        switch a[0] {
        case "masks":
            var masks: [MaskRegion] = []
            for i in stride(from: 1, to: a.count - 1, by: 2) {
                let (x, y) = (n(i), n(i + 1))
                masks += [
                    MaskRegion(rule: .rect(CGRect(x: x + 100, y: y + 60, width: 120, height: 60)), style: .solidFill(red: 0, green: 0, blue: 0)),
                    MaskRegion(rule: .rect(CGRect(x: x + 260.5, y: y + 60.5, width: 100, height: 60)), style: .solidFill(red: 0, green: 0, blue: 0)),
                    MaskRegion(rule: .rect(CGRect(x: x + 100, y: y + 160, width: 240, height: 100)), style: .blur(radius: 20)),
                    MaskRegion(rule: .rect(CGRect(x: x + 380, y: y + 160, width: 240, height: 100)), style: .pixelate(blockSize: 16)),
                ]
            }
            Defaults[.staticMasks] = masks
        case "display":
            let out = folder(a[1]); c.captureDisplay(displayID: CGDirectDisplayID(n(2))); await wait(out, 20)
        case "all":
            let out = folder(a[1]); c.captureAllScreens(); await wait(out, 20)
        case "region":
            let out = folder(a[1])
            Defaults[.lastCaptureRect] = StoredRect(ScreenGeometry.appKitRect(fromQuartz: CGRect(x: n(2), y: n(3), width: n(4), height: n(5))))
            c.captureLastRegion(); await wait(out, 20)
        case "scroll":
            let out = folder(a[1])
            do {
                let (_, windows) = try await DisplayProvider().fetchContent()
                guard let window = windows.first(where: { $0.title == "VT page" }) else { log("no page window"); return }
                await WindowRaiser.raise(window)
                let status = ScrollStatusPanel(above: window.appKitFrame), scroller = ScrollCapturer()
                scroller.shouldStop = { status.isStopped }
                let image = try await scroller.capture(window: window, scrollToTop: true)
                log("stopped by Esc: \(status.isStopped)")
                status.close()
                try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
                try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("s.png"))
                log("ok \(a[1])")
            } catch { log("scroll error \(error)") }
        case "record":
            let out = folder(a[1]), r = ScreenRecorderController.shared
            Defaults[.recordingSound] = a[2]
            if a[3] == "region" { r.startRegion(CGRect(x: 100, y: 100, width: 400, height: 300)) } else { r.startInteractive() }
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            r.stop(); await wait(out, 20)
            try? await Task.sleep(nanoseconds: 2_000_000_000)
        case "upload":
            let out = folder(a[1]), home = NSHomeDirectory()
            Defaults[.s3ProviderID] = "minio"; Defaults[.s3Endpoint] = "http://localhost:9000"; Defaults[.s3PathStyle] = true
            Defaults[.s3Bucket] = "shots"; Defaults[.s3AccessKeyID] = "vtuser"; Defaults[.s3KeyPrefix] = "my shots/"
            try? Secrets.set("vtpassword", for: .s3SecretAccessKey)
            Defaults[.customHTTPURL] = "http://localhost:8099/up"; Defaults[.customHTTPResponsePath] = "data.link"
            Defaults[.sftpHost] = "localhost"; Defaults[.sftpPort] = 2222; Defaults[.sftpUsername] = NSUserName()
            Defaults[.sftpPrivateKeyPath] = "/tmp/vt/key"; Defaults[.sftpRemotePath] = "/tmp/vt/sftp/"
            Defaults[.sftpHostKeySHA256] = (try? String(contentsOfFile: "/tmp/vt/fingerprint", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            Defaults[.afterCaptureOptions] = [.saveToFile, .uploadToS3, .uploadCustomHTTP, .uploadToSFTP]
            _ = home
            c.captureCurrentScreen(); await wait(out, 20)
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            Defaults[.afterCaptureOptions] = [.saveToFile]
            log("clipboard: \(NSPasteboard.general.string(forType: .string) ?? "-")")
        default: log("unknown \(a[0])")
        }
    }
}
