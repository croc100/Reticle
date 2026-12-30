import AudioToolbox
import Foundation

/// Finds the file behind the sound chosen in Settings.
public enum ShutterSound {

    /// "Grab" is the system's own screenshot sound. It is not one of the alert
    /// sounds, so `NSSound(named:)` does not find it.
    private static let screenshotSounds = [
        "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Screen Capture.aif",
        "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Grab.aif",
        "/System/Library/Sounds/Tink.aiff",
    ]

    /// - Parameter name: a sound name from Settings; empty means the default.
    public static func url(named name: String) -> URL? {
        let paths = name.isEmpty || name == "Grab"
            ? screenshotSounds
            : ["/System/Library/Sounds/\(name).aiff"]
        return paths.first { FileManager.default.fileExists(atPath: $0) }
            .map { URL(fileURLWithPath: $0) }
    }

    /// Plays the sound without waiting for it.
    ///
    /// The system plays it, not Reticle. `NSSound` opens the audio device from
    /// inside the app, which on some devices makes macOS ask for the microphone
    /// and holds the app up until that is answered.
    public static func play(named name: String) {
        guard let url = url(named: name) else { return }
        var sound: SystemSoundID = 0
        guard AudioServicesCreateSystemSoundID(url as CFURL, &sound) == kAudioServicesNoError else { return }
        let played = sound
        AudioServicesPlaySystemSoundWithCompletion(played) { AudioServicesDisposeSystemSoundID(played) }
    }
}
