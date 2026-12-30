import Defaults
import ReticleCore
import ReticleRecorder
import SwiftUI

/// Screen recording options in Settings → Output.
struct RecordingSettingsSection: View {
    @Default(.recordingFormatRaw) private var format
    @Default(.recordingFPS) private var fps
    @Default(.recordingSound) private var sound
    @Default(.recordingUpload) private var upload
    @Default(.recordingCopyPathToClipboard) private var copyPath
    @Default(.recordingShowNotification) private var notify
    @Default(.recordingRevealInFinder) private var reveal

    var body: some View {
        Section("Screen Recording") {
            Picker("Format", selection: $format) {
                Text("MP4").tag(RecordingFormat.mp4.rawValue)
                Text("GIF  (up to 30 seconds, no sound)").tag(RecordingFormat.gif.rawValue)
            }
            if format == RecordingFormat.mp4.rawValue {
                Picker("Frames per second", selection: $fps) {
                    ForEach([10, 15, 24, 30, 60], id: \.self) { Text("\($0)").tag($0) }
                }
                Picker("Sound", selection: $sound) {
                    ForEach(RecordingSound.available, id: \.self) { sound in
                        switch sound {
                        case .none: Text("None").tag(sound.rawValue)
                        case .system: Text("What the Mac plays").tag(sound.rawValue)
                        case .microphone: Text("Microphone").tag(sound.rawValue)
                        }
                    }
                }
            }
            Toggle("Upload when finished", isOn: $upload)
            Toggle("Copy file path when finished", isOn: $copyPath)
                .disabled(upload)
            Toggle("Show notification", isOn: $notify)
            Toggle("Reveal in Finder", isOn: $reveal)
        }
    }
}
