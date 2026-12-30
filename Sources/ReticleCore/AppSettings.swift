import AppKit
import Foundation
import Defaults

// MARK: - Geometry helpers (Codable wrappers for Defaults)

public struct StoredRect: Codable, Sendable, Defaults.Serializable {
    public var x, y, width, height: Double
    public init(_ r: CGRect) { x = r.minX; y = r.minY; width = r.width; height = r.height }
    public var cgRect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}

public struct SavedRegion: Identifiable, Codable, Sendable, Defaults.Serializable {
    public let id: UUID
    public var name: String
    public var rect: StoredRect
    public init(id: UUID = UUID(), name: String, rect: CGRect) {
        self.id = id; self.name = name; self.rect = StoredRect(rect)
    }
}

// MARK: - Defaults Keys

public extension Defaults.Keys {

    // MARK: Output

    /// Directory where screenshots are saved.
    static let screenshotsDirectory = Key<URL>(
        "screenshotsDirectory",
        default: FileManager.default
            .urls(for: .picturesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Reticle")
    )

    /// Filename token pattern (see NameParser for supported tokens).
    static let filenamePattern = Key<String>(
        "filenamePattern",
        default: "%year%-%month%-%day%_%hour%%minute%%second%_%counter%.png"
    )

    /// Number behind %counter%, one higher for every saved capture.
    static let filenameCounter = Key<Int>("filenameCounter", default: 0)

    // MARK: Sound

    /// Play shutter sound after a successful capture.
    static let captureSoundEnabled = Key<Bool>("captureSoundEnabled", default: true)

    /// NSSound name to play. Empty string = system "Grab" sound.
    static let captureSoundName = Key<String>("captureSoundName", default: "")

    // MARK: Hotkeys — Region capture
    // ⌘⇧2 (keyCode 19 = '2', mods 768 = cmdKey|shiftKey).
    // ⌘⇧3 / ⌘⇧4 are macOS system shortcuts — ⌘⇧2 slots in right next to them.

    static let regionHotkeyKeyCode  = Key<UInt32>("regionHotkeyKeyCode",  default: 19)
    static let regionHotkeyMods     = Key<UInt32>("regionHotkeyMods",     default: 768)

    // MARK: Hotkeys — Full-screen capture (⌃⌘3; Carbon 4352, keyCode 20 = '3')

    static let fullscreenHotkeyKeyCode = Key<UInt32>("fullscreenHotkeyKeyCode", default: 20)
    static let fullscreenHotkeyMods    = Key<UInt32>("fullscreenHotkeyMods",    default: 4352)

    // MARK: Hotkeys — Last Region / Window Picker (no default = 0/0 = disabled)

    static let lastRegionHotkeyKeyCode   = Key<UInt32>("lastRegionHotkeyKeyCode",   default: 0)
    static let lastRegionHotkeyMods      = Key<UInt32>("lastRegionHotkeyMods",      default: 0)
    static let windowPickerHotkeyKeyCode = Key<UInt32>("windowPickerHotkeyKeyCode", default: 0)
    static let windowPickerHotkeyMods    = Key<UInt32>("windowPickerHotkeyMods",    default: 0)
    // Unassigned by default, like the two above: picking a combination for the
    // user risks colliding with one they or the system already use.
    static let activeWindowHotkeyKeyCode = Key<UInt32>("activeWindowHotkeyKeyCode", default: 0)
    static let activeWindowHotkeyMods    = Key<UInt32>("activeWindowHotkeyMods",    default: 0)

    // MARK: Capture behaviour

    /// Seconds to wait before capture fires (0 = immediate).
    static let captureDelay = Key<Int>("captureDelay", default: 0)

    // MARK: Capture history / saved regions

    /// Last successfully captured region in screen coordinates.
    static let lastCaptureRect = Key<StoredRect?>("lastCaptureRect", default: nil)

    /// User-saved named regions.
    static let savedRegions = Key<[SavedRegion]>("savedRegions", default: [])

    // MARK: After Capture pipeline

    /// Ordered list of tasks to execute after every capture.
    static let afterCaptureOptions = Key<[AfterCaptureOption]>(
        "afterCaptureOptions",
        default: [.copyToClipboard, .saveToFile, .showNotification]
    )

    // MARK: OCR

    /// BCP-47 language codes for OCR (empty = auto-detect).
    static let ocrLanguages = Key<[String]>("ocrLanguages", default: [])

    // MARK: Upload

    /// Imgur Client ID for anonymous image uploads.
    static let imgurClientID = Key<String>("imgurClientID", default: "")

    // MARK: S3 Upload

    static let s3Bucket            = Key<String>("s3Bucket",            default: "")
    static let s3Region            = Key<String>("s3Region",            default: "us-east-1")
    static let s3AccessKeyID       = Key<String>("s3AccessKeyID",       default: "")
    // The secret access key lives in the keychain — see Secrets / SecretKey.s3SecretAccessKey.
    static let s3KeyPrefix         = Key<String>("s3KeyPrefix",         default: "")
    static let s3PublicURLTemplate = Key<String>("s3PublicURLTemplate", default: "")
    static let s3PathStyle         = Key<Bool>("s3PathStyle",           default: false)
    /// Host of an S3-compatible service. Empty means Amazon.
    static let s3Endpoint          = Key<String>("s3Endpoint",          default: "")
    /// Raw value of `S3Provider`; drives what Settings pre-fills, nothing else.
    static let s3ProviderID        = Key<String>("s3ProviderID",        default: "aws")

    // MARK: Custom HTTP Upload

    static let customHTTPMethod          = Key<String>("customHTTPMethod",          default: "POST")
    static let customHTTPURL             = Key<String>("customHTTPURL",             default: "")
    static let customHTTPFileField       = Key<String>("customHTTPFileField",       default: "file")
    static let customHTTPResponsePath    = Key<String>("customHTTPResponsePath",    default: "")
    // Headers ("Key: Value" per line) live in the keychain — see SecretKey.customHTTPHeaders.

    // MARK: Custom Uploaders (ShareX .sxcu)

    /// Named custom upload destinations, imported from `.sxcu` files or typed in.
    static let customUploaders = Key<[StoredCustomUploader]>("customUploaders", default: [])

    /// `id` of the custom uploader the Custom HTTP destination should use.
    /// Empty string = use the manual Custom HTTP fields above.
    static let activeCustomUploaderID = Key<String>("activeCustomUploaderID", default: "")

    // MARK: URL Shortener

    /// Raw value of `ShortenerService`: "none", "isgd", "vgd", "tinyURL", "custom".
    static let urlShortenerService = Key<String>("urlShortenerService", default: "none")
    /// Request URL for the custom shortener, with `{url}` for the long link.
    static let customShortenerURLTemplate = Key<String>("customShortenerURLTemplate", default: "")
    /// Where the short link sits in the reply, e.g. `{json:shorturl}`. Empty = whole body.
    static let customShortenerResponseTemplate = Key<String>("customShortenerResponseTemplate", default: "")

    // MARK: Spotlight

    /// Publish captures to Spotlight so they are searchable from anywhere.
    static let spotlightIndexingEnabled = Key<Bool>("spotlightIndexingEnabled", default: true)

    /// Read the text in each capture and index it, so "that error message from
    /// last year" is findable.  Reads the final, redacted image — never the raw frame.
    static let spotlightIndexOCRText = Key<Bool>("spotlightIndexOCRText", default: true)

    // MARK: Clipboard History

    /// How many clipboard entries to keep (10–200).
    static let clipboardHistoryLimit = Key<Int>("clipboardHistoryLimit", default: 30)

    /// Keep watching the clipboard while Reticle runs.
    static let clipboardHistoryEnabled = Key<Bool>("clipboardHistoryEnabled", default: true)

    // MARK: Drop Zone

    /// Show the floating drop target that uploads anything dropped on it.
    static let dropZoneVisible = Key<Bool>("dropZoneVisible", default: false)

    // MARK: Watched Folders

    /// Paths of folders whose new files are uploaded.
    static let watchedFolders = Key<[String]>("watchedFolders", default: [])

    /// File types to upload from them, such as "png, jpg". Empty means all.
    static let watchedFolderTypes = Key<String>("watchedFolderTypes", default: "")

    // MARK: Watermark

    /// Text template for the watermark (supports NameParser tokens such as %year%, %app%, etc.).
    static let watermarkText       = Key<String>("watermarkText",       default: "")
    /// One of: topLeft, topCenter, topRight, middleLeft, center, middleRight, bottomLeft, bottomCenter, bottomRight
    static let watermarkPosition   = Key<String>("watermarkPosition",   default: "bottomRight")
    /// Point size of the watermark text (before scale-factor multiplication).
    static let watermarkFontSize   = Key<Double>("watermarkFontSize",   default: 14.0)
    /// Alpha 0–1 (0 = invisible, 1 = fully opaque).
    static let watermarkOpacity    = Key<Double>("watermarkOpacity",    default: 0.65)
    /// Hex colour string without '#', e.g. "FFFFFF" for white.
    static let watermarkColorHex   = Key<String>("watermarkColorHex",   default: "FFFFFF")
    /// When true a semi-transparent dark pill is drawn behind the text for legibility.
    static let watermarkBackground = Key<Bool>("watermarkBackground",   default: false)

    // MARK: Upload link format

    /// Format for the URL copied to the clipboard after upload.
    /// One of: "url", "html", "markdown", "bbcode"
    static let uploadLinkFormat = Key<String>("uploadLinkFormat", default: "url")

    // MARK: SFTP Upload

    static let sftpHost           = Key<String>("sftpHost",           default: "")
    static let sftpPort           = Key<Int>("sftpPort",               default: 22)
    static let sftpUsername       = Key<String>("sftpUsername",        default: "")
    // The password lives in the keychain — see Secrets / SecretKey.sftpPassword.
    static let sftpPrivateKeyPath = Key<String>("sftpPrivateKeyPath",  default: "")
    /// Remote directory to upload into, e.g. "/var/www/screenshots/".
    static let sftpRemotePath     = Key<String>("sftpRemotePath",      default: "/")
    /// Base URL to prepend to the filename for the public link, e.g. "https://cdn.example.com/screenshots/".
    static let sftpPublicURL      = Key<String>("sftpPublicURL",       default: "")
    /// Optional SHA256 fingerprint of the server's host key ("SHA256:…" as printed by
    /// `ssh-keygen -lf`). Empty = verify against ~/.ssh/known_hosts.
    static let sftpHostKeySHA256  = Key<String>("sftpHostKeySHA256",   default: "")

    // MARK: Output Format

    /// File format for saved screenshots: "png", "jpeg", "tiff", "webp".
    static let outputFormat  = Key<String>("outputFormat",  default: "png")
    /// JPEG compression quality 0.0–1.0.
    static let jpegQuality   = Key<Double>("jpegQuality",   default: 0.9)

    // MARK: Image Border / Shadow

    /// Width of the solid border in points (before scale-factor multiplication).
    static let borderWidth      = Key<Double>("borderWidth",      default: 4.0)
    /// Hex colour string for the border fill, e.g. "000000" for black.
    static let borderColorHex   = Key<String>("borderColorHex",   default: "000000")
    /// Alpha of the border colour.
    static let borderOpacity    = Key<Double>("borderOpacity",    default: 1.0)
    /// When true a soft drop shadow is added around the image.
    static let borderShadow     = Key<Bool>("borderShadow",       default: false)
    /// Blur radius of the drop shadow in pixels.
    static let borderShadowBlur = Key<Double>("borderShadowBlur", default: 20.0)

    // MARK: Screen Recording

    /// Output format raw value: "mp4" or "gif".
    static let recordingFormatRaw   = Key<String>("recordingFormatRaw",   default: "mp4")
    /// Frames per second for screen recording (10–60).
    static let recordingFPS         = Key<Int>("recordingFPS",             default: 30)
    /// Sound recorded with the picture (MP4 only): "none", "system" or "microphone".
    static let recordingSound = Key<String>("recordingSound", default: "none")
    /// Upload the recording once it is finished.
    static let recordingUpload = Key<Bool>("recordingUpload", default: false)
    /// Copy the output file path to the clipboard after recording finishes.
    static let recordingCopyPathToClipboard = Key<Bool>("recordingCopyPathToClipboard", default: true)
    /// Show a desktop notification when the recording file is ready.
    static let recordingShowNotification    = Key<Bool>("recordingShowNotification",    default: true)
    /// Reveal the output file in Finder after recording finishes.
    static let recordingRevealInFinder      = Key<Bool>("recordingRevealInFinder",      default: false)

    // MARK: Workflow Profiles

    /// User-defined capture workflow profiles.
    static let workflowProfiles = Key<[StoredWorkflowProfile]>("workflowProfiles", default: [])

    // MARK: Auto Capture

    static let autoCaptureEnabled  = Key<Bool>("autoCaptureEnabled",  default: false)
    static let autoCaptureInterval = Key<Int>("autoCaptureInterval",   default: 5)
    static let autoCaptureMode     = Key<AutoCaptureMode>("autoCaptureMode", default: .activeScreen)

    // MARK: Static Mask

    /// Rules applied to every capture automatically before the output pipeline runs.
    static let staticMasks = Key<[MaskRegion]>("staticMasks", default: [])

    // MARK: PII Auto-Redaction

    /// Pattern names that are active. Empty = none active, i.e. redaction is off —
    /// untoggling every pattern in Settings turns the feature off rather than on.
    static let piiEnabledPatterns = Key<[String]>(
        "piiEnabledPatterns",
        default: ["email", "phone_intl", "credit_card", "iban", "jwt", "aws_key", "github_pat", "hex_secret"]
    )
    /// "blur", "pixelate", or "solidFill"
    static let piiRedactionStyle  = Key<String>("piiRedactionStyle",  default: "blur")
    static let piiBlurRadius      = Key<Double>("piiBlurRadius",      default: 20.0)
    static let piiPixelateSize    = Key<Double>("piiPixelateSize",    default: 10.0)
}

// MARK: - Auto Capture Mode

public enum AutoCaptureMode: String, CaseIterable, Codable, Sendable, Defaults.Serializable {
    case activeScreen = "activeScreen"
    case fullScreen   = "fullScreen"
    case lastRegion   = "lastRegion"

    public var title: String {
        switch self {
        case .activeScreen: return "Screen Under Pointer"
        case .fullScreen:   return "Full Screen (All Displays)"
        case .lastRegion:   return "Last Region"
        }
    }
}

// MARK: - Stored Custom Uploader

/// A named custom upload destination.
///
/// The `.sxcu` text is kept verbatim rather than exploded into fields, so an
/// imported ShareX config round-trips exactly and a future parser improvement
/// applies to configs that are already imported.
public struct StoredCustomUploader: Identifiable, Codable, Sendable, Defaults.Serializable {
    public let id: UUID
    public var name: String
    /// Raw ShareX custom-uploader JSON. Empty once the JSON has been moved to
    /// the keychain (it holds API keys); read it with `Secrets.uploaderJSON(for:)`.
    public var json: String

    public init(id: UUID = UUID(), name: String, json: String) {
        self.id = id
        self.name = name
        self.json = json
    }
}

// MARK: - Workflow Profile (lightweight, Defaults-serializable)

/// Lightweight representation of a workflow profile stored in Defaults.
/// Uses the same field names as ReticleWorkflow.WorkflowProfile for easy migration.
public struct StoredWorkflowProfile: Identifiable, Codable, Sendable, Defaults.Serializable {
    public let id: UUID
    public var name: String
    public var keyCode: UInt32
    public var modifiers: UInt32
    /// Raw value of WorkflowCaptureMode
    public var captureMode: String
    /// Raw values of OutputDestination
    public var outputDestinations: [String]
    public var enabled: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        keyCode: UInt32 = 0,
        modifiers: UInt32 = 0,
        captureMode: String = "region",
        outputDestinations: [String] = ["clipboard"],
        enabled: Bool = true
    ) {
        self.id = id; self.name = name
        self.keyCode = keyCode; self.modifiers = modifiers
        self.captureMode = captureMode
        self.outputDestinations = outputDestinations
        self.enabled = enabled
    }
}

// MARK: - Carbon modifier helpers

/// Converts Carbon-style modifier flags (stored in Defaults) ↔ NSEvent.ModifierFlags.
public enum CarbonModifiers {
    // Carbon modifier constants
    static let cmdKey:   UInt32 = 1 << 8   // 256
    static let shiftKey: UInt32 = 1 << 9   // 512
    static let optKey:   UInt32 = 1 << 11  // 2048
    static let ctrlKey:  UInt32 = 1 << 12  // 4096

    public static func toNSFlags(_ carbon: UInt32) -> NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if carbon & cmdKey   != 0 { flags.insert(.command) }
        if carbon & shiftKey != 0 { flags.insert(.shift) }
        if carbon & optKey   != 0 { flags.insert(.option) }
        if carbon & ctrlKey  != 0 { flags.insert(.control) }
        return flags
    }

    public static func fromNSFlags(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var carbon: UInt32 = 0
        if flags.contains(.command) { carbon |= cmdKey }
        if flags.contains(.shift)   { carbon |= shiftKey }
        if flags.contains(.option)  { carbon |= optKey }
        if flags.contains(.control) { carbon |= ctrlKey }
        return carbon
    }

    /// Human-readable string like "⌘⇧".
    public static func symbol(_ carbon: UInt32) -> String {
        var s = ""
        if carbon & ctrlKey  != 0 { s += "⌃" }
        if carbon & optKey   != 0 { s += "⌥" }
        if carbon & shiftKey != 0 { s += "⇧" }
        if carbon & cmdKey   != 0 { s += "⌘" }
        return s
    }
}
