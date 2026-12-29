import AppIntents

/// Spoken and searchable phrases for the actions, so they show up in Spotlight
/// and Siri without the user building a Shortcut first.
struct ReticleShortcuts: AppShortcutsProvider {

    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: CaptureScreenshotIntent(),
            phrases: [
                "Take a screenshot with \(.applicationName)",
                "Capture with \(.applicationName)",
            ],
            shortTitle: "Capture Screenshot",
            systemImageName: "camera.viewfinder")

        AppShortcut(
            intent: CaptureAndUploadIntent(),
            phrases: [
                "Capture and upload with \(.applicationName)",
                "Share a screenshot with \(.applicationName)",
            ],
            shortTitle: "Capture and Upload",
            systemImageName: "arrow.up.circle")

        AppShortcut(
            intent: ScanQRCodeIntent(),
            phrases: [
                "Scan a QR code with \(.applicationName)",
            ],
            shortTitle: "Scan QR Code",
            systemImageName: "qrcode.viewfinder")

        AppShortcut(
            intent: StartRecordingIntent(),
            phrases: [
                "Start recording with \(.applicationName)",
            ],
            shortTitle: "Start Recording",
            systemImageName: "record.circle")

        AppShortcut(
            intent: StopRecordingIntent(),
            phrases: [
                "Stop recording with \(.applicationName)",
            ],
            shortTitle: "Stop Recording",
            systemImageName: "stop.circle")
    }
}
