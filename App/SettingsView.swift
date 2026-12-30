import SwiftUI
import Defaults
import HotKey
import ServiceManagement
import UniformTypeIdentifiers
import ReticleCore
import ReticlePipeline
import ReticleVision
import ReticleUploaders

// MARK: - Root

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralTab()
                .tabItem { Label("General",   systemImage: "gearshape") }
            HotkeysTab()
                .tabItem { Label("Hotkeys",   systemImage: "keyboard") }
            RegionCaptureTab()
                .tabItem { Label("Region Capture", systemImage: "viewfinder") }
            OutputTab()
                .tabItem { Label("Output",    systemImage: "square.and.arrow.down") }
            PipelineTab()
                .tabItem { Label("Pipeline",  systemImage: "arrow.triangle.2.circlepath") }
            RegionsTab()
                .tabItem { Label("Regions",   systemImage: "rectangle.dashed") }
            StaticMaskTab()
                .tabItem { Label("Masks",     systemImage: "eye.slash") }
            WorkflowsTab()
                .tabItem { Label("Workflows", systemImage: "flowchart") }
        }
        .frame(width: 660, height: 460)
    }
}

// MARK: - General Tab

private struct GeneralTab: View {
    @Default(.spotlightIndexingEnabled) var spotlightIndexingEnabled
    @Default(.spotlightIndexOCRText)    var spotlightIndexOCRText
    @Default(.clipboardHistoryEnabled) var clipboardHistoryEnabled
    @Default(.clipboardHistoryLimit)   var clipboardHistoryLimit
    @Default(.captureSoundEnabled)  var soundEnabled
    @Default(.captureSoundName)     var soundName
    @Default(.captureDelay)         var captureDelay
    @Default(.autoCaptureEnabled)   var autoCaptureEnabled
    @Default(.autoCaptureInterval)  var autoCaptureInterval
    @Default(.autoCaptureMode)      var autoCaptureMode

    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    private let sounds = ["", "Grab", "Glass", "Blow", "Funk", "Pop", "Tink"]

    var body: some View {
        Form {
            Section("System") {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { enabled in
                        Task {
                            do {
                                if enabled { try SMAppService.mainApp.register() }
                                else { try await SMAppService.mainApp.unregister() }
                            } catch {
                                launchAtLogin = !enabled
                            }
                        }
                    }
            }

            Section("Sound") {
                Toggle("Play sound after capture", isOn: $soundEnabled)
                if soundEnabled {
                    Picker("Sound", selection: $soundName) {
                        ForEach(sounds, id: \.self) { name in
                            Text(name.isEmpty ? "Default (Grab)" : name).tag(name)
                        }
                    }
                    .onChange(of: soundName) { new in
                        NSSound(named: new.isEmpty ? "Grab" : new)?.play()
                    }
                }
            }

            Section("Spotlight") {
                Toggle("Make captures searchable in Spotlight", isOn: $spotlightIndexingEnabled)
                    .onChange(of: spotlightIndexingEnabled) { _ in
                        CaptureHistoryManager.shared.reindexSpotlight()
                    }
                Toggle("Index the text inside captures", isOn: $spotlightIndexOCRText)
                    .disabled(!spotlightIndexingEnabled)
                Text("Text is read from the finished capture — after static masks and PII "
                     + "redaction — so anything Reticle hides is never indexed. Turning Spotlight "
                     + "off withdraws the captures already published.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Rebuild Index") { CaptureHistoryManager.shared.reindexSpotlight() }
                        .controlSize(.small)
                        .disabled(!spotlightIndexingEnabled)
                    Spacer()
                }
            }

            Section("Clipboard History") {
                Toggle("Watch the clipboard", isOn: $clipboardHistoryEnabled)
                Text("Opens with ⌘⇧V. History lives in memory only — quitting Reticle clears it.")
                    .font(.caption).foregroundStyle(.secondary)
                Stepper(
                    "Keep \(clipboardHistoryLimit) items",
                    value: $clipboardHistoryLimit, in: 10...200, step: 10)
                    .disabled(!clipboardHistoryEnabled)
                    .onChange(of: clipboardHistoryLimit) { _ in
                        ClipboardHistoryManager.shared.applyLimit()
                    }
            }

            Section("Capture Delay") {
                Stepper(value: $captureDelay, in: 0...10) {
                    if captureDelay == 0 {
                        Text("No delay")
                    } else {
                        Text("\(captureDelay) second\(captureDelay == 1 ? "" : "s")")
                    }
                }
                Text("Countdown shown before every capture")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Auto Capture") {
                Toggle("Repeat capture on a timer", isOn: $autoCaptureEnabled)
                    .onChange(of: autoCaptureEnabled) { enabled in
                        if enabled { AutoCaptureManager.shared.start() }
                        else       { AutoCaptureManager.shared.stop()  }
                    }
                if autoCaptureEnabled {
                    Stepper(value: $autoCaptureInterval, in: 1...3600) {
                        Text("Every \(autoCaptureInterval) second\(autoCaptureInterval == 1 ? "" : "s")")
                    }
                    Picker("Mode", selection: $autoCaptureMode) {
                        ForEach(AutoCaptureMode.allCases, id: \.self) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                }
            }

            WatchedFoldersSection()
        }
        .formStyle(.grouped)
        .padding()
    }
}

// MARK: - Region Capture Tab

/// The overlay's look and feel, named and laid out like ShareX's
/// Task settings → Region capture, so ShareX users find the same switches.
private struct RegionCaptureTab: View {
    @Default(.regionDimStrength)         var dimStrength
    @Default(.regionShowScreenCrosshair) var showScreenCrosshair
    @Default(.regionShowMagnifier)       var showMagnifier
    @Default(.regionSquareMagnifier)     var squareMagnifier
    @Default(.regionMagnifierPixelCount) var magnifierPixelCount
    @Default(.regionMagnifierPixelSize)  var magnifierPixelSize
    @Default(.regionShowInfo)            var showInfo
    @Default(.regionDetectWindows)       var detectWindows
    @Default(.regionAnimatedBorder)      var animatedBorder

    var body: some View {
        Form {
            Section("Screen") {
                LabeledContent("Background dim") {
                    HStack {
                        Slider(value: $dimStrength, in: 0...0.9, step: 0.05)
                        Text("\(Int((dimStrength * 100).rounded()))%")
                            .monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                }
                Toggle("Show screen-wide crosshair", isOn: $showScreenCrosshair)
                Toggle("Animated selection border", isOn: $animatedBorder)
            }

            Section("Magnifier") {
                Toggle("Show magnifier", isOn: $showMagnifier)
                if showMagnifier {
                    Toggle("Square magnifier", isOn: $squareMagnifier)
                    Stepper(value: $magnifierPixelCount, in: 5...31, step: 2) {
                        Text("Pixel count: \(magnifierPixelCount)")
                    }
                    Stepper(value: $magnifierPixelSize, in: 3...20) {
                        Text("Pixel size: \(magnifierPixelSize)")
                    }
                }
                Toggle("Show position, size and colour info", isOn: $showInfo)
            }

            Section("Selection") {
                Toggle("Detect windows (click to capture the window under the cursor)", isOn: $detectWindows)
                Text("Drag to select · Click a window to capture it · Arrow keys move the cursor by 1 px "
                     + "(⇧ for 10) · Right-click drops the selection, or cancels · Esc cancels")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Button("Reset to ShareX defaults") { RegionCaptureOptions.resetToShareXDefaults() }
            }
        }
        .formStyle(.grouped)
        .padding()
    }
}

// MARK: - Hotkeys Tab

private struct HotkeysTab: View {
    @Default(.regionHotkeyKeyCode)       var regionCode
    @Default(.regionHotkeyMods)          var regionMods
    @Default(.fullscreenHotkeyKeyCode)   var fullCode
    @Default(.fullscreenHotkeyMods)      var fullMods
    @Default(.lastRegionHotkeyKeyCode)   var lastCode
    @Default(.lastRegionHotkeyMods)      var lastMods
    @Default(.windowPickerHotkeyKeyCode) var winCode
    @Default(.windowPickerHotkeyMods)    var winMods
    @Default(.activeWindowHotkeyKeyCode) var activeWinCode
    @Default(.activeWindowHotkeyMods)    var activeWinMods
    @Default(.actionHotkeys)             var actionHotkeys
    @Default(.workflowProfiles)          var workflowProfiles

    private var duplicates: Set<StoredHotkey> {
        let main = [
            (regionCode, regionMods), (fullCode, fullMods), (lastCode, lastMods),
            (winCode, winMods), (activeWinCode, activeWinMods),
        ].map { StoredHotkey(keyCode: $0.0, modifiers: $0.1) }
        let workflows = workflowProfiles.filter(\.enabled)
            .map { StoredHotkey(keyCode: $0.keyCode, modifiers: $0.modifiers) }
        return StoredHotkey.duplicates(in: main + workflows + Array(actionHotkeys.values))
    }

    private func code(_ action: HotkeyAction) -> Binding<UInt32> {
        Binding(
            get: { actionHotkeys[action.rawValue]?.keyCode ?? 0 },
            set: { actionHotkeys[action.rawValue, default: .init()].keyCode = $0 })
    }

    private func mods(_ action: HotkeyAction) -> Binding<UInt32> {
        Binding(
            get: { actionHotkeys[action.rawValue]?.modifiers ?? 0 },
            set: { actionHotkeys[action.rawValue, default: .init()].modifiers = $0 })
    }

    var body: some View {
        Form {
            if !duplicates.isEmpty {
                Label("\(duplicates.map(label).sorted().joined(separator: ", ")) is used more than once. Only one of the actions will run.",
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            Section("Capture") {
                HotkeyRow(label: "Capture Region",       keyCode: $regionCode, modifiers: $regionMods)
                HotkeyRow(label: "Capture Current Screen", keyCode: $fullCode, modifiers: $fullMods)
                HotkeyRow(label: "Repeat Last Region",   keyCode: $lastCode,   modifiers: $lastMods)
                HotkeyRow(label: "Capture Active Window", keyCode: $activeWinCode,
                          modifiers: $activeWinMods)
                HotkeyRow(label: "Capture Window…",      keyCode: $winCode,    modifiers: $winMods)
                Text("Click a shortcut, then press the new keys. Delete removes it, Esc cancels.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Other Actions") {
                ForEach(HotkeyAction.allCases, id: \.self) { action in
                    HotkeyRow(label: action.title, keyCode: code(action), modifiers: mods(action))
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private func label(_ hotkey: StoredHotkey) -> String {
        CarbonModifiers.symbol(hotkey.modifiers)
            + (Key(carbonKeyCode: hotkey.keyCode)?.displayName.uppercased() ?? "?")
    }
}

// MARK: - Output Tab

private struct OutputTab: View {
    @Default(.screenshotsDirectory) var directory
    @Default(.filenamePattern)      var pattern
    @Default(.outputFormat)         var outputFormat
    @Default(.jpegQuality)          var jpegQuality

    var body: some View {
        Form {
            Section("Save Location") {
                HStack {
                    Text(directory.path(percentEncoded: false))
                        .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                    Spacer()
                    Button("Choose…") { pickDirectory() }
                }
            }

            Section("File Format") {
                Picker("Format", selection: Binding(
                    get: { LocalFileOutput.canEncode(outputFormat) ? outputFormat : "png" },
                    set: { outputFormat = $0 }
                )) {
                    Text("PNG  (lossless)").tag("png")
                    Text("JPEG (smaller)").tag("jpeg")
                    Text("TIFF (uncompressed)").tag("tiff")
                    if LocalFileOutput.canEncode("webp") {
                        Text("WebP (modern)").tag("webp")
                    }
                }
                .pickerStyle(.radioGroup)
                if outputFormat == "jpeg" {
                    LabeledContent("Quality") {
                        HStack {
                            Slider(value: $jpegQuality, in: 0.5...1.0, step: 0.05)
                                .frame(width: 150)
                            Text("\(Int(jpegQuality * 100))%")
                                .frame(width: 40, alignment: .trailing)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section {
                TextField("Pattern", text: $pattern).fontDesign(.monospaced)
                Text("Date: %year% %yy% %month% %mon% %day% %hour% %h12% %minute% %second% %ms% %pm% %unix% %weekday% %weeknum%\nCounter: %counter% %ix% %ia%   Random: %rn% %ra% %rx% %guid% %uuid%\nSystem: %un% %cn% %app%   Image: %width% %height%")
                    .font(.caption).foregroundStyle(.secondary)
                Text("The file extension is set automatically from the Format above.")
                    .font(.caption).foregroundStyle(.tertiary)
            } header: { Text("Filename Pattern") }

            RecordingSettingsSection()
        }
        .formStyle(.grouped)
        .padding()
    }

    private func pickDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Select"
        if panel.runModal() == .OK, let url = panel.url { directory = url }
    }
}

// MARK: - Pipeline Tab

private struct PipelineTab: View {
    @Default(.afterCaptureOptions) var options
    @Default(.ocrLanguages) var ocrLanguages
    @Default(.imgurClientID) var imgurClientID
    @Default(.s3Bucket)            var s3Bucket
    @Default(.s3Region)            var s3Region
    @Default(.s3AccessKeyID)       var s3AccessKeyID
    // Credentials are loaded from the keychain in onAppear, never from UserDefaults.
    @State private var s3SecretAccessKey = ""
    @Default(.s3KeyPrefix)         var s3KeyPrefix
    @Default(.s3PublicURLTemplate) var s3PublicURLTemplate
    @Default(.s3PathStyle)         var s3PathStyle
    @Default(.s3Endpoint)          var s3Endpoint
    @Default(.s3ProviderID)        var s3ProviderID
    @Default(.customHTTPMethod)       var customHTTPMethod
    @Default(.customHTTPURL)          var customHTTPURL
    @Default(.customHTTPFileField)    var customHTTPFileField
    @Default(.customHTTPResponsePath) var customHTTPResponsePath

    @State private var sftpTestState: ConnectionTestState = .idle
    @State private var s3TestState:   ConnectionTestState = .idle
    @State private var customHTTPHeadersRaw = ""
    @Default(.watermarkText)          var watermarkText
    @Default(.watermarkPosition)      var watermarkPosition
    @Default(.watermarkFontSize)      var watermarkFontSize
    @Default(.watermarkOpacity)       var watermarkOpacity
    @Default(.watermarkColorHex)      var watermarkColorHex
    @Default(.watermarkBackground)    var watermarkBackground
    @Default(.borderWidth)            var borderWidth
    @Default(.borderColorHex)         var borderColorHex
    @Default(.borderOpacity)          var borderOpacity
    @Default(.borderShadow)           var borderShadow
    @Default(.borderShadowBlur)       var borderShadowBlur
    @Default(.sftpHost)               var sftpHost
    @Default(.sftpPort)               var sftpPort
    @Default(.sftpUsername)           var sftpUsername
    @State private var sftpPassword = ""
    @State private var keychainError: String?
    @Default(.sftpPrivateKeyPath)     var sftpPrivateKeyPath
    @Default(.sftpRemotePath)         var sftpRemotePath
    @Default(.sftpPublicURL)          var sftpPublicURL
    @Default(.sftpHostKeySHA256)      var sftpHostKeySHA256
    @Default(.uploadLinkFormat)       var uploadLinkFormat

    private let outputTasks: [AfterCaptureOption]    = [.copyToClipboard, .saveToFile,
                                                        .uploadToImgur, .uploadToS3, .uploadToSFTP,
                                                        .uploadCustomHTTP, .shortenURL, .openUploadedURL]
    private let postSaveTasks: [AfterCaptureOption]  = [.revealInFinder, .copyFilePath, .openInViewer]
    private let notifyTasks: [AfterCaptureOption]    = [.showNotification]
    private let imageTasks: [AfterCaptureOption]     = [.ocr, .scanQRCode, .autoRedactPII, .watermark,
                                                        .imageBorder, .beautify, .print, .pinToScreen]

    /// The chosen provider, or "other" when the stored value is from a newer
    /// build than this one.
    private var s3Provider: S3Provider {
        S3Provider(rawValue: s3ProviderID) ?? .custom
    }

    /// Fills in what the service dictates and leaves the rest alone.  Region
    /// is only overwritten when the provider actually pins it, so switching
    /// provider does not wipe a region the user typed.
    private func applyS3Provider(_ provider: S3Provider) {
        s3ProviderID = provider.rawValue
        s3PathStyle = provider.prefersPathStyle
        if !provider.usesEndpoint { s3Endpoint = "" }
        if !provider.defaultRegion.isEmpty { s3Region = provider.defaultRegion }
    }

    var body: some View {
        Form {
            Section("Output") {
                ForEach(outputTasks, id: \.self) { opt in
                    PipelineRow(option: opt, options: $options)
                }
            }

            Section {
                ForEach(postSaveTasks, id: \.self) { opt in
                    PipelineRow(option: opt, options: $options)
                        .disabled(!options.contains(.saveToFile))
                }
                if !options.contains(.saveToFile) {
                    Text("Enable \"Save image to file\" to use these")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } header: { Text("After Save") }

            Section("Notification") {
                ForEach(notifyTasks, id: \.self) { opt in
                    PipelineRow(option: opt, options: $options)
                }
            }

            Section("Image Actions") {
                ForEach(imageTasks, id: \.self) { opt in
                    PipelineRow(option: opt, options: $options)
                }
            }

            if options.contains(.autoRedactPII) {
                PIISettingsSection()
            }

            if options.contains(.beautify) {
                Section("Beautify") { BeautifyControls() }
            }

            let hasAnyUpload = options.contains(.uploadToImgur) || options.contains(.uploadToS3)
                            || options.contains(.uploadToSFTP)  || options.contains(.uploadCustomHTTP)
            if hasAnyUpload {
                Section {
                    Picker("Link format", selection: $uploadLinkFormat) {
                        Text("Plain URL").tag("url")
                        Text("HTML  <img src=\"…\">").tag("html")
                        Text("Markdown  ![Screenshot](…)").tag("markdown")
                        Text("BBCode  [img]…[/img]").tag("bbcode")
                    }
                    Text("Controls what is placed on the clipboard after a successful upload.")
                        .font(.caption).foregroundStyle(.secondary)
                } header: { Text("Upload Link Format") }
            }

            if options.contains(.uploadToImgur) {
                Section {
                    HStack {
                        Text("Client ID")
                        TextField("your-imgur-client-id", text: $imgurClientID)
                            .textFieldStyle(.roundedBorder)
                    }
                    Link("Get a free Client ID →", destination: URL(string: "https://api.imgur.com/oauth2/addclient")!)
                        .font(.caption)
                } header: { Text("Imgur Settings") }
            }

            if options.contains(.uploadToSFTP) {
                Section {
                    LabeledContent("Host") {
                        TextField("sftp.example.com", text: $sftpHost)
                            .textFieldStyle(.roundedBorder)
                    }
                    LabeledContent("Port") {
                        TextField("22", value: $sftpPort, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 70)
                    }
                    LabeledContent("Username") {
                        TextField("user", text: $sftpUsername)
                            .textFieldStyle(.roundedBorder)
                    }
                    LabeledContent("Password") {
                        SecureField("Leave blank for key auth", text: $sftpPassword)
                            .textFieldStyle(.roundedBorder)
                            .onChange(of: sftpPassword) { saveSecret($0, for: .sftpPassword) }
                    }
                    LabeledContent("Private key") {
                        HStack {
                            TextField("/Users/you/.ssh/id_rsa  (optional)", text: $sftpPrivateKeyPath)
                                .textFieldStyle(.roundedBorder)
                            Button("Browse…") {
                                let panel = NSOpenPanel()
                                panel.canChooseFiles = true
                                panel.canChooseDirectories = false
                                panel.allowsMultipleSelection = false
                                panel.directoryURL = URL(fileURLWithPath: NSHomeDirectory() + "/.ssh")
                                if panel.runModal() == .OK, let url = panel.url {
                                    sftpPrivateKeyPath = url.path
                                }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    LabeledContent("Remote path") {
                        TextField("/var/www/screenshots/", text: $sftpRemotePath)
                            .textFieldStyle(.roundedBorder)
                    }
                    LabeledContent("Public URL") {
                        TextField("https://cdn.example.com/screenshots/  (for the clipboard link)", text: $sftpPublicURL)
                            .textFieldStyle(.roundedBorder)
                    }
                    LabeledContent("Host key") {
                        TextField("SHA256:…  (optional — empty uses ~/.ssh/known_hosts)", text: $sftpHostKeySHA256)
                            .textFieldStyle(.roundedBorder)
                            .fontDesign(.monospaced)
                    }
                    HStack {
                        Button("Test Connection") {
                            sftpTestState = .testing
                            let cfg = SFTPUploader.Config(
                                host: sftpHost, port: sftpPort, username: sftpUsername,
                                password: sftpPassword, privateKeyPath: sftpPrivateKeyPath,
                                remotePath: sftpRemotePath, hostKeySHA256: sftpHostKeySHA256)
                            Task {
                                do {
                                    try await SFTPUploader(config: cfg).testConnection()
                                    sftpTestState = .success("Connected")
                                } catch {
                                    sftpTestState = .failure(error.localizedDescription)
                                }
                            }
                        }
                        .disabled(sftpHost.isEmpty || sftpUsername.isEmpty || sftpTestState == .testing)
                        ConnectionTestBadge(state: sftpTestState)
                    }
                    Text("Reticle checks the server's host key before sending anything. Either connect once with "
                         + "ssh in Terminal so the server is in ~/.ssh/known_hosts, or paste the server's SHA256 "
                         + "host key fingerprint above. With a private key, the password is used as its passphrase; "
                         + "with neither, ssh-agent and your default keys are tried. The password is stored in your login keychain.")
                        .font(.caption).foregroundStyle(.secondary)
                    if let keychainError {
                        Text(keychainError).font(.caption).foregroundStyle(.red)
                    }
                } header: { Text("SFTP Settings") }
            }

            if options.contains(.uploadToS3) {
                Section {
                    Picker("Service", selection: Binding(
                        get: { s3Provider },
                        set: { applyS3Provider($0) }
                    )) {
                        ForEach(S3Provider.allCases, id: \.self) { provider in
                            Text(provider.displayName).tag(provider)
                        }
                    }
                    if s3Provider.usesEndpoint {
                        LabeledContent("Endpoint") {
                            TextField(s3Provider.endpointPlaceholder, text: $s3Endpoint)
                                .textFieldStyle(.roundedBorder)
                                .fontDesign(.monospaced)
                        }
                    }
                    Text(s3Provider.note)
                        .font(.caption).foregroundStyle(.secondary)
                    LabeledContent("Bucket") {
                        TextField("my-screenshots", text: $s3Bucket)
                            .textFieldStyle(.roundedBorder)
                    }
                    LabeledContent("Region") {
                        TextField("us-east-1", text: $s3Region)
                            .textFieldStyle(.roundedBorder)
                    }
                    LabeledContent("Access Key ID") {
                        TextField("AKIA…", text: $s3AccessKeyID)
                            .textFieldStyle(.roundedBorder)
                            .fontDesign(.monospaced)
                    }
                    LabeledContent("Secret Access Key") {
                        SecureField("••••••••", text: $s3SecretAccessKey)
                            .textFieldStyle(.roundedBorder)
                            .onChange(of: s3SecretAccessKey) { saveSecret($0, for: .s3SecretAccessKey) }
                    }
                    LabeledContent("Key Prefix") {
                        TextField("screenshots/  (optional)", text: $s3KeyPrefix)
                            .textFieldStyle(.roundedBorder)
                    }
                    LabeledContent("Public URL") {
                        TextField("https://cdn.example.com/  (optional)", text: $s3PublicURLTemplate)
                            .textFieldStyle(.roundedBorder)
                    }
                    Toggle("Path-style endpoint", isOn: $s3PathStyle)
                    HStack {
                        Button("Test Connection") {
                            s3TestState = .testing
                            let cfg = S3Uploader.Config(
                                bucket: s3Bucket, region: s3Region,
                                accessKeyID: s3AccessKeyID, secretAccessKey: s3SecretAccessKey,
                                endpoint: s3Endpoint,
                                keyPrefix: s3KeyPrefix, publicURLTemplate: s3PublicURLTemplate,
                                pathStyle: s3PathStyle)
                            Task {
                                do {
                                    try await S3Uploader(config: cfg).testConnection()
                                    s3TestState = .success("Connected")
                                } catch {
                                    s3TestState = .failure(error.localizedDescription)
                                }
                            }
                        }
                        .disabled(s3Bucket.isEmpty || s3AccessKeyID.isEmpty || s3TestState == .testing)
                        ConnectionTestBadge(state: s3TestState)
                    }
                    Text("Needs s3:PutObject permission. Leave Public URL blank to use the service's own HTTPS URL. The secret key is stored in your login keychain.")
                        .font(.caption).foregroundStyle(.secondary)
                    if let keychainError {
                        Text(keychainError).font(.caption).foregroundStyle(.red)
                    }
                } header: { Text("S3 Settings") }
            }

            if options.contains(.uploadCustomHTTP) {
                CustomUploaderSection()
            }

            if options.contains(.uploadCustomHTTP) {
                Section {
                    HStack(spacing: 8) {
                        Picker("Method", selection: $customHTTPMethod) {
                            Text("POST").tag("POST")
                            Text("PUT").tag("PUT")
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 100)
                        TextField("https://example.com/upload", text: $customHTTPURL)
                            .textFieldStyle(.roundedBorder)
                    }
                    LabeledContent("File field") {
                        TextField("file", text: $customHTTPFileField)
                            .textFieldStyle(.roundedBorder)
                    }
                    LabeledContent("Response path") {
                        TextField("data.url  (empty = whole response)", text: $customHTTPResponsePath)
                            .textFieldStyle(.roundedBorder)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Headers  (one per line: \"Key: Value\")")
                            .font(.subheadline)
                        TextEditor(text: $customHTTPHeadersRaw)
                            .font(.system(.caption, design: .monospaced))
                            .frame(minHeight: 60, maxHeight: 100)
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color(nsColor: .separatorColor)))
                            .onChange(of: customHTTPHeadersRaw) { saveSecret($0, for: .customHTTPHeaders) }
                        Text("Stored in your login keychain, since headers usually carry API keys.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text("Leave File field empty to send a raw PNG body instead of multipart form-data.")
                        .font(.caption).foregroundStyle(.secondary)
                } header: { Text("Custom HTTP Upload") }
                .disabled(!Defaults[.activeCustomUploaderID].isEmpty)
            }

            if options.contains(.shortenURL) {
                URLShortenerSection()
            }

            if options.contains(.ocr) {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Recognition Language")
                            .font(.subheadline)
                        let langs = OCRProcessor.supportedLanguages
                        Picker("Language", selection: Binding(
                            get: { ocrLanguages.first ?? "" },
                            set: { ocrLanguages = $0.isEmpty ? [] : [$0] }
                        )) {
                            Text("Auto-detect").tag("")
                            ForEach(langs, id: \.self) { lang in
                                Text(Locale.current.localizedString(forIdentifier: lang) ?? lang).tag(lang)
                            }
                        }
                    }
                } header: { Text("OCR Settings") }
            }

            if options.contains(.watermark) {
                Section {
                    LabeledContent("Text") {
                        TextField("%app% · %year%-%month%-%day%", text: $watermarkText)
                            .textFieldStyle(.roundedBorder)
                    }
                    Text("Supports NameParser tokens: %year%, %month%, %day%, %hour%, %minute%, %app%, %width%, %height%, …")
                        .font(.caption).foregroundStyle(.secondary)

                    LabeledContent("Position") {
                        Picker("", selection: $watermarkPosition) {
                            Text("Top Left").tag("topLeft")
                            Text("Top Center").tag("topCenter")
                            Text("Top Right").tag("topRight")
                            Text("Middle Left").tag("middleLeft")
                            Text("Center").tag("center")
                            Text("Middle Right").tag("middleRight")
                            Text("Bottom Left").tag("bottomLeft")
                            Text("Bottom Center").tag("bottomCenter")
                            Text("Bottom Right").tag("bottomRight")
                        }
                        .labelsHidden()
                    }

                    LabeledContent("Font size") {
                        HStack {
                            Slider(value: $watermarkFontSize, in: 8...48, step: 1)
                                .frame(width: 140)
                            Text("\(Int(watermarkFontSize)) pt")
                                .frame(width: 40, alignment: .trailing)
                                .foregroundStyle(.secondary)
                        }
                    }

                    LabeledContent("Opacity") {
                        HStack {
                            Slider(value: $watermarkOpacity, in: 0.1...1.0, step: 0.05)
                                .frame(width: 140)
                            Text("\(Int(watermarkOpacity * 100))%")
                                .frame(width: 40, alignment: .trailing)
                                .foregroundStyle(.secondary)
                        }
                    }

                    LabeledContent("Colour") {
                        HStack(spacing: 8) {
                            // Hex text field — keeps the stored value as a plain string.
                            TextField("FFFFFF", text: $watermarkColorHex)
                                .textFieldStyle(.roundedBorder)
                                .fontDesign(.monospaced)
                                .frame(width: 80)
                            // Live preview swatch.
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color(hex: watermarkColorHex) ?? .white)
                                .frame(width: 24, height: 24)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4)
                                        .stroke(Color(nsColor: .separatorColor), lineWidth: 0.5)
                                )
                        }
                    }

                    Toggle("Dark background pill", isOn: $watermarkBackground)
                } header: { Text("Watermark Settings") }
            }

            if options.contains(.imageBorder) {
                Section {
                    LabeledContent("Thickness") {
                        HStack {
                            Slider(value: $borderWidth, in: 1...40, step: 1)
                                .frame(width: 140)
                            Text("\(Int(borderWidth)) pt")
                                .frame(width: 44, alignment: .trailing)
                                .foregroundStyle(.secondary)
                        }
                    }

                    LabeledContent("Colour") {
                        HStack(spacing: 8) {
                            TextField("000000", text: $borderColorHex)
                                .textFieldStyle(.roundedBorder)
                                .fontDesign(.monospaced)
                                .frame(width: 80)
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color(hex: borderColorHex) ?? .black)
                                .frame(width: 24, height: 24)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4)
                                        .stroke(Color(nsColor: .separatorColor), lineWidth: 0.5)
                                )
                        }
                    }

                    LabeledContent("Opacity") {
                        HStack {
                            Slider(value: $borderOpacity, in: 0.1...1.0, step: 0.05)
                                .frame(width: 140)
                            Text("\(Int(borderOpacity * 100))%")
                                .frame(width: 44, alignment: .trailing)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Toggle("Drop shadow", isOn: $borderShadow)

                    if borderShadow {
                        LabeledContent("Shadow blur") {
                            HStack {
                                Slider(value: $borderShadowBlur, in: 4...60, step: 2)
                                    .frame(width: 140)
                                Text("\(Int(borderShadowBlur)) px")
                                    .frame(width: 44, alignment: .trailing)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: { Text("Border / Shadow Settings") }
            }
        }
        .formStyle(.grouped)
        .padding()
        .onAppear {
            s3SecretAccessKey = Secrets.get(.s3SecretAccessKey)
            sftpPassword = Secrets.get(.sftpPassword)
            customHTTPHeadersRaw = Secrets.get(.customHTTPHeaders)
        }
    }

    private func saveSecret(_ value: String, for key: SecretKey) {
        do {
            try Secrets.set(value, for: key)
            keychainError = nil
        } catch {
            keychainError = error.localizedDescription
        }
    }
}

private struct PipelineRow: View {
    let option: AfterCaptureOption
    @Binding var options: [AfterCaptureOption]

    private var isOn: Binding<Bool> {
        Binding(
            get: { options.contains(option) },
            set: { enabled in
                if enabled { if !options.contains(option) { options.append(option) } }
                else { options.removeAll { $0 == option } }
            }
        )
    }

    var body: some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 1) {
                Text(option.title)
                Text(option.description)
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Regions Tab

private struct RegionsTab: View {
    @Default(.savedRegions)    var savedRegions
    @Default(.lastCaptureRect) var lastCaptureRect

    @State private var newName: String = ""
    @State private var newX: String = "0"
    @State private var newY: String = "0"
    @State private var newW: String = "800"
    @State private var newH: String = "600"
    @State private var showAddForm = false

    var body: some View {
        VStack(spacing: 0) {
            // Toolbar
            HStack {
                if let last = lastCaptureRect {
                    Button("+ Add Last Region") {
                        newName = "Region \(savedRegions.count + 1)"
                        newX = String(Int(last.x)); newY = String(Int(last.y))
                        newW = String(Int(last.width)); newH = String(Int(last.height))
                        showAddForm = true
                    }
                }
                Button("+ Add Manual") { showAddForm = true }
                Spacer()
            }
            .padding(10)

            if showAddForm {
                addForm
                Divider()
            }

            if savedRegions.isEmpty {
                Spacer()
                Text("No saved regions")
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                List {
                    ForEach(savedRegions) { region in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(region.name).fontWeight(.medium)
                                Text("\(Int(region.rect.x)), \(Int(region.rect.y))  –  \(Int(region.rect.width)) × \(Int(region.rect.height))")
                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) { delete(region) } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.red)
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
    }

    private var addForm: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Name:").frame(width: 60, alignment: .trailing)
                TextField("Region name", text: $newName).frame(maxWidth: 160)
            }
            HStack {
                Text("X:").frame(width: 60, alignment: .trailing)
                TextField("0", text: $newX).frame(width: 60)
                Text("Y:").frame(width: 20, alignment: .trailing)
                TextField("0", text: $newY).frame(width: 60)
                Text("W:").frame(width: 20, alignment: .trailing)
                TextField("800", text: $newW).frame(width: 60)
                Text("H:").frame(width: 20, alignment: .trailing)
                TextField("600", text: $newH).frame(width: 60)
            }
            HStack {
                Spacer()
                Button("Cancel") { showAddForm = false; resetForm() }
                Button("Save") { saveRegion() }
                    .buttonStyle(.borderedProminent)
                    .disabled(newName.isEmpty)
            }
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private func saveRegion() {
        let rect = CGRect(
            x: Double(newX) ?? 0, y: Double(newY) ?? 0,
            width: Double(newW) ?? 800, height: Double(newH) ?? 600
        )
        savedRegions.append(SavedRegion(name: newName, rect: rect))
        showAddForm = false
        resetForm()
    }

    private func delete(_ region: SavedRegion) {
        savedRegions.removeAll { $0.id == region.id }
    }

    private func resetForm() {
        newName = ""; newX = "0"; newY = "0"; newW = "800"; newH = "600"
    }
}

// MARK: - HotkeyRow

private struct HotkeyRow: View {
    let label: String
    @Binding var keyCode: UInt32
    @Binding var modifiers: UInt32
    @State private var isRecording = false

    private var displayString: String {
        guard HotkeyRules.isAssigned(keyCode: keyCode, modifiers: modifiers),
              let key = Key(carbonKeyCode: keyCode) else { return "–" }
        return CarbonModifiers.symbol(modifiers) + key.displayName.uppercased()
    }

    var body: some View {
        HStack {
            Text(label)
            Spacer()
            HotkeyRecorderView(
                keyCode: $keyCode, modifiers: $modifiers,
                isRecording: $isRecording, displayString: displayString
            )
            .frame(width: 130, height: 24)
        }
    }
}

// MARK: - HotkeyRecorderView

private struct HotkeyRecorderView: NSViewRepresentable {
    @Binding var keyCode: UInt32
    @Binding var modifiers: UInt32
    @Binding var isRecording: Bool
    let displayString: String

    func makeNSView(context: Context) -> RecorderButton {
        let btn = RecorderButton(); btn.coordinator = context.coordinator; return btn
    }
    func updateNSView(_ btn: RecorderButton, context: Context) {
        btn.title = isRecording ? "Press keys…" : displayString
        btn.isRecording = isRecording
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject {
        var parent: HotkeyRecorderView
        init(_ parent: HotkeyRecorderView) { self.parent = parent }
        func didRecord(keyCode: UInt32, modifiers: UInt32) {
            parent.keyCode = keyCode; parent.modifiers = modifiers; parent.isRecording = false
        }
        func startRecording()  { parent.isRecording = true  }
        func cancelRecording() { parent.isRecording = false }
    }

    final class RecorderButton: NSButton {
        weak var coordinator: Coordinator?
        var isRecording: Bool = false
        private var monitor: Any?

        override init(frame: NSRect) {
            super.init(frame: frame); bezelStyle = .rounded; target = self; action = #selector(toggle)
        }
        required init?(coder: NSCoder) { fatalError() }

        @objc private func toggle() { isRecording ? stopMonitor() : startMonitor() }

        private func startMonitor() {
            // A hotkey that is already taken would run instead of being recorded.
            NotificationCenter.default.post(name: .hotkeyRecordingChanged, object: true)
            coordinator?.startRecording()
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.isRecording else { return event }
                let carbon = CarbonModifiers.fromNSFlags(event.modifierFlags)
                let code = UInt32(event.keyCode)
                switch HotkeyRules.interpret(keyCode: code, modifiers: carbon) {
                case .assign: self.coordinator?.didRecord(keyCode: code, modifiers: carbon)
                case .clear:  self.coordinator?.didRecord(keyCode: 0, modifiers: 0)
                case .cancel: break
                case .reject: NSSound.beep(); return nil
                }
                self.stopMonitor()
                return nil
            }
        }
        private func stopMonitor() {
            if let m = monitor {
                NSEvent.removeMonitor(m); monitor = nil
                NotificationCenter.default.post(name: .hotkeyRecordingChanged, object: false)
            }
            coordinator?.cancelRecording()
        }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { stopMonitor() }
        }
    }
}

// MARK: - Static Mask Tab

private struct StaticMaskTab: View {
    @Default(.staticMasks) var masks
    @State private var showAddSheet = false
    @State private var editingMask: MaskRegion? = nil

    var body: some View {
        VStack(spacing: 0) {
            // Toolbar
            HStack {
                Text("Applied automatically to every capture.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("+ Add Rule") { showAddSheet = true }
            }
            .padding(10)

            Divider()

            if masks.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "eye.slash").font(.largeTitle).foregroundStyle(.secondary)
                    Text("No mask rules").foregroundStyle(.secondary)
                    Text("Add a rule to automatically blur or hide areas in every screenshot.")
                        .font(.caption).foregroundStyle(.tertiary).multilineTextAlignment(.center)
                }
                .padding()
                Spacer()
            } else {
                List {
                    ForEach($masks) { $mask in
                        MaskRuleRow(mask: $mask) { editingMask = mask }
                    }
                    .onDelete { masks.remove(atOffsets: $0) }
                }
                .listStyle(.plain)
            }
        }
        .sheet(isPresented: $showAddSheet) {
            MaskRuleEditor(mask: nil) { newMask in
                masks.append(newMask)
                showAddSheet = false
            }
        }
        .sheet(item: $editingMask) { mask in
            MaskRuleEditor(mask: mask) { updated in
                if let idx = masks.firstIndex(where: { $0.id == updated.id }) {
                    masks[idx] = updated
                }
                editingMask = nil
            }
        }
    }
}

private struct MaskRuleRow: View {
    @Binding var mask: MaskRegion
    let onEdit: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Toggle("", isOn: $mask.enabled).labelsHidden()
            VStack(alignment: .leading, spacing: 2) {
                Text(mask.name.isEmpty ? ruleDescription : mask.name)
                    .font(.callout)
                    .foregroundStyle(mask.enabled ? .primary : .secondary)
                Text(ruleDescription)
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Text(styleLabel).font(.caption2)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Color.secondary.opacity(0.12), in: Capsule())
                .foregroundStyle(.secondary)
            Button("Edit") { onEdit() }.font(.caption)
        }
        .padding(.vertical, 2)
    }

    private var ruleDescription: String {
        switch mask.rule {
        case .rect(let r):
            return "Region \(Int(r.origin.x)),\(Int(r.origin.y))  \(Int(r.width))×\(Int(r.height))"
        case .appBundle(let id):
            return "App: \(id)"
        case .windowTitle(let s):
            return "Window contains \"\(s)\""
        }
    }

    private var styleLabel: String {
        switch mask.style {
        case .blur:       return "Blur"
        case .pixelate:   return "Pixelate"
        case .solidFill:  return "Fill"
        }
    }
}

private struct MaskRuleEditor: View {
    let mask: MaskRegion?
    let onSave: (MaskRegion) -> Void

    @Environment(\.dismiss) private var dismiss

    private enum RuleType: String, CaseIterable {
        case rect       = "Fixed Region"
        case appBundle  = "App (bundle ID)"
        case windowTitle = "Window Title"
    }
    private enum StyleType: String, CaseIterable {
        case blur = "Blur"
        case pixelate = "Pixelate"
        case blackout = "Black Fill"
    }

    @State private var name: String
    @State private var ruleType: RuleType
    @State private var styleType: StyleType

    @State private var rectX: String
    @State private var rectY: String
    @State private var rectW: String
    @State private var rectH: String
    @State private var bundleID: String
    @State private var windowTitleContains: String
    @State private var blurRadius: Double
    @State private var pixelateSize: Double

    init(mask: MaskRegion?, onSave: @escaping (MaskRegion) -> Void) {
        self.mask = mask
        self.onSave = onSave

        let m = mask
        _name = State(initialValue: m?.name ?? "")
        switch m?.rule {
        case .rect(let r):
            _ruleType = State(initialValue: .rect)
            _rectX = State(initialValue: String(Int(r.minX)))
            _rectY = State(initialValue: String(Int(r.minY)))
            _rectW = State(initialValue: String(Int(r.width)))
            _rectH = State(initialValue: String(Int(r.height)))
            _bundleID = State(initialValue: "")
            _windowTitleContains = State(initialValue: "")
        case .appBundle(let id):
            _ruleType = State(initialValue: .appBundle)
            _rectX = State(initialValue: "0"); _rectY = State(initialValue: "0")
            _rectW = State(initialValue: "400"); _rectH = State(initialValue: "300")
            _bundleID = State(initialValue: id)
            _windowTitleContains = State(initialValue: "")
        case .windowTitle(let s):
            _ruleType = State(initialValue: .windowTitle)
            _rectX = State(initialValue: "0"); _rectY = State(initialValue: "0")
            _rectW = State(initialValue: "400"); _rectH = State(initialValue: "300")
            _bundleID = State(initialValue: "")
            _windowTitleContains = State(initialValue: s)
        case nil:
            _ruleType = State(initialValue: .rect)
            _rectX = State(initialValue: "0"); _rectY = State(initialValue: "0")
            _rectW = State(initialValue: "400"); _rectH = State(initialValue: "300")
            _bundleID = State(initialValue: ""); _windowTitleContains = State(initialValue: "")
        }
        switch m?.style {
        case .blur(let r):    _styleType = State(initialValue: .blur);     _blurRadius = State(initialValue: r); _pixelateSize = State(initialValue: 12)
        case .pixelate(let s): _styleType = State(initialValue: .pixelate); _blurRadius = State(initialValue: 20); _pixelateSize = State(initialValue: s)
        case .solidFill:      _styleType = State(initialValue: .blackout); _blurRadius = State(initialValue: 20); _pixelateSize = State(initialValue: 12)
        case nil:             _styleType = State(initialValue: .blur);     _blurRadius = State(initialValue: 20); _pixelateSize = State(initialValue: 12)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(mask == nil ? "Add Mask Rule" : "Edit Mask Rule")
                .font(.title3).bold().padding()

            Divider()

            Form {
                Section("Name") {
                    TextField("Optional label", text: $name)
                }

                Section("Match") {
                    Picker("Type", selection: $ruleType) {
                        ForEach(RuleType.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    switch ruleType {
                    case .rect:
                        HStack(spacing: 8) {
                            Group {
                                LabeledContent("X") { TextField("0", text: $rectX).frame(width: 60) }
                                LabeledContent("Y") { TextField("0", text: $rectY).frame(width: 60) }
                                LabeledContent("W") { TextField("400", text: $rectW).frame(width: 60) }
                                LabeledContent("H") { TextField("300", text: $rectH).frame(width: 60) }
                            }
                        }
                        Text("Screen coordinates (points, top-left origin). You can capture a region first to see its coordinates.")
                            .font(.caption).foregroundStyle(.secondary)
                    case .appBundle:
                        TextField("com.apple.Terminal", text: $bundleID)
                        Text("Masks every window of this app. Find the bundle ID with: osascript -e 'id of app \"AppName\"'")
                            .font(.caption).foregroundStyle(.secondary)
                    case .windowTitle:
                        TextField("Substring to match (case-insensitive)", text: $windowTitleContains)
                        Text("Masks any on-screen window whose title contains this text.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                Section("Effect") {
                    Picker("Style", selection: $styleType) {
                        ForEach(StyleType.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    if styleType == .blur {
                        LabeledContent("Radius") {
                            HStack {
                                Slider(value: $blurRadius, in: 5...80, step: 5).frame(width: 120)
                                Text("\(Int(blurRadius)) px").frame(width: 44).foregroundStyle(.secondary)
                            }
                        }
                    }
                    if styleType == .pixelate {
                        LabeledContent("Block size") {
                            HStack {
                                Slider(value: $pixelateSize, in: 4...40, step: 2).frame(width: 120)
                                Text("\(Int(pixelateSize)) px").frame(width: 44).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") { save() }.buttonStyle(.borderedProminent)
                    .disabled(!canSave)
            }
            .padding()
        }
        .frame(width: 480, height: 460)
    }

    private var canSave: Bool {
        switch ruleType {
        case .rect:        return (Double(rectW) ?? 0) > 0 && (Double(rectH) ?? 0) > 0
        case .appBundle:   return !bundleID.trimmingCharacters(in: .whitespaces).isEmpty
        case .windowTitle: return !windowTitleContains.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    private func save() {
        let rule: MaskRule
        switch ruleType {
        case .rect:
            let r = CGRect(x: Double(rectX) ?? 0, y: Double(rectY) ?? 0,
                           width: Double(rectW) ?? 400, height: Double(rectH) ?? 300)
            rule = .rect(r)
        case .appBundle:
            rule = .appBundle(bundleID: bundleID.trimmingCharacters(in: .whitespaces))
        case .windowTitle:
            rule = .windowTitle(contains: windowTitleContains.trimmingCharacters(in: .whitespaces))
        }

        let style: MaskStyle
        switch styleType {
        case .blur:     style = .blur(radius: blurRadius)
        case .pixelate: style = .pixelate(blockSize: pixelateSize)
        case .blackout: style = .solidFill(red: 0, green: 0, blue: 0)
        }

        let result = MaskRegion(id: mask?.id ?? UUID(), name: name, rule: rule, style: style)
        onSave(result)
    }
}

// MARK: - Workflows Tab

private struct WorkflowsTab: View {
    @Default(.workflowProfiles) var profiles

    @State private var showAdd = false
    @State private var newName = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Workflow profiles bind a hotkey to a complete capture + output sequence.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("+ Add") { showAdd = true }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)

            if showAdd {
                HStack {
                    TextField("Profile name", text: $newName)
                        .textFieldStyle(.roundedBorder).frame(width: 200)
                    Button("Create") {
                        guard !newName.isEmpty else { return }
                        profiles.append(StoredWorkflowProfile(name: newName))
                        newName = ""; showAdd = false
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(newName.isEmpty)
                    Button("Cancel") { showAdd = false; newName = "" }
                }
                .padding(.horizontal, 14).padding(.bottom, 6)
                Divider()
            }

            if profiles.isEmpty {
                Spacer()
                VStack(spacing: 6) {
                    Image(systemName: "flowchart").font(.system(size: 36, weight: .ultraLight)).foregroundStyle(.tertiary)
                    Text("No workflow profiles").foregroundStyle(.secondary)
                }
                Spacer()
            } else {
                List {
                    ForEach(profiles) { profile in
                        WorkflowRow(profile: profile, profiles: $profiles)
                    }
                    .onDelete { idx in profiles.remove(atOffsets: idx) }
                }
                .listStyle(.plain)
            }
        }
        .padding()
    }
}

private struct WorkflowRow: View {
    let profile: StoredWorkflowProfile
    @Binding var profiles: [StoredWorkflowProfile]

    @State private var isRecording = false

    /// The stored profile, or nil once it has been deleted.
    private var current: StoredWorkflowProfile? { profiles.first { $0.id == profile.id } }

    /// Looked up by id on every access.  Bindings that captured an index crashed
    /// when a row above, or this one, was deleted while a field was being edited.
    private func field<Value>(_ path: WritableKeyPath<StoredWorkflowProfile, Value>) -> Binding<Value> {
        Binding(
            get: { (current ?? profile)[keyPath: path] },
            set: { value in
                guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
                profiles[index][keyPath: path] = value
            })
    }

    private func toggle(_ destination: String) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        if profiles[index].outputDestinations.contains(destination) {
            profiles[index].outputDestinations.removeAll { $0 == destination }
        } else {
            profiles[index].outputDestinations.append(destination)
        }
    }

    private var hotkeyLabel: String {
        guard HotkeyRules.isAssigned(keyCode: profile.keyCode, modifiers: profile.modifiers),
              let key = Key(carbonKeyCode: profile.keyCode) else { return "–" }
        return CarbonModifiers.symbol(profile.modifiers) + key.displayName.uppercased()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {

            // ── Row 1: name  ·  enable  ·  delete ──
            HStack(spacing: 8) {
                if current != nil {
                    TextField("Profile name", text: field(\.name))
                    .textFieldStyle(.roundedBorder)
                }
                Spacer()
                if current != nil {
                    Toggle("", isOn: field(\.enabled))
                    .labelsHidden()
                }
                Button(role: .destructive) {
                    profiles.removeAll { $0.id == profile.id }
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.red)
            }

            // ── Row 2: capture mode  ·  hotkey recorder ──
            HStack(spacing: 10) {
                Text("Mode:")
                    .foregroundStyle(.secondary)
                    .frame(width: 42, alignment: .trailing)

                if current != nil {
                    Picker("", selection: field(\.captureMode)) {
                        Text("Region").tag("region")
                        Text("Window").tag("window")
                        Text("Active Window").tag("activeWindow")
                        Text("Current Screen").tag("fullScreen")
                        Text("All Screens").tag("allScreens")
                        Text("Last Region").tag("lastRegion")
                        Text("Scroll Capture").tag("scroll")
                    }
                    .fixedSize()
                }

                Text("Hotkey:")
                    .foregroundStyle(.secondary)

                if current != nil {
                    HotkeyRecorderView(
                        keyCode: field(\.keyCode),
                        modifiers: field(\.modifiers),
                        isRecording: $isRecording,
                        displayString: hotkeyLabel
                    )
                    .frame(width: 120, height: 24)
                }

                Spacer()
            }

            // ── Row 3: output destinations ──
            if let current {
                HStack(spacing: 10) {
                    Text("Output:")
                        .foregroundStyle(.secondary)
                        .frame(width: 42, alignment: .trailing)

                    ForEach(WorkflowOutputDestination.allCases, id: \.rawValue) { dest in
                        let selected = current.outputDestinations.contains(dest.rawValue)
                        Button {
                            toggle(dest.rawValue)
                        } label: {
                            Label(dest.label, systemImage: dest.icon)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(selected ? Color.accentColor : Color.secondary.opacity(0.15),
                                            in: RoundedRectangle(cornerRadius: 5))
                                .foregroundStyle(selected ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer()
                }
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - WorkflowOutputDestination

/// Available per-workflow output destinations.
/// The raw values match StoredWorkflowProfile.outputDestinations strings.
private enum WorkflowOutputDestination: String, CaseIterable {
    case clipboard  = "clipboard"
    case localFile  = "localFile"
    case imgur      = "imgur"
    case s3         = "s3"
    case sftp       = "sftp"
    case customHTTP = "customHTTP"

    var label: String {
        switch self {
        case .clipboard:  return "Clipboard"
        case .localFile:  return "File"
        case .imgur:      return "Imgur"
        case .s3:         return "S3"
        case .sftp:       return "SFTP"
        case .customHTTP: return "HTTP"
        }
    }

    var icon: String {
        switch self {
        case .clipboard:  return "doc.on.clipboard"
        case .localFile:  return "folder"
        case .imgur:      return "photo.on.rectangle"
        case .s3:         return "externaldrive.connected.to.line.below"
        case .sftp:       return "terminal"
        case .customHTTP: return "network"
        }
    }
}

// MARK: - Key description

// MARK: - SwiftUI Color hex helper

private extension Color {
    init?(hex: String) {
        let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard h.count == 6, let rgb = UInt64(h, radix: 16) else { return nil }
        self.init(
            red:   Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >>  8) & 0xFF) / 255,
            blue:  Double( rgb        & 0xFF) / 255
        )
    }
}

// MARK: - ConnectionTestState

private enum ConnectionTestState: Equatable {
    case idle
    case testing
    case success(String)
    case failure(String)
}

private struct ConnectionTestBadge: View {
    let state: ConnectionTestState

    var body: some View {
        switch state {
        case .idle:
            EmptyView()
        case .testing:
            ProgressView().controlSize(.small)
        case .success(let msg):
            Label(msg, systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green).font(.caption)
        case .failure(let msg):
            Label(msg, systemImage: "xmark.circle.fill")
                .foregroundStyle(.red).font(.caption).lineLimit(2)
        }
    }
}

// MARK: - PII Settings Section

private struct PIISettingsSection: View {
    @Default(.piiEnabledPatterns) var enabledPatterns
    @Default(.piiRedactionStyle)  var redactionStyle
    @Default(.piiBlurRadius)      var blurRadius
    @Default(.piiPixelateSize)    var pixelateSize

    private let allPatterns: [(id: String, label: String)] = [
        ("email",       "Email addresses"),
        ("phone_intl",  "Phone numbers"),
        ("credit_card", "Credit card numbers"),
        ("iban",        "IBAN bank account numbers"),
        ("jwt",         "JWT tokens"),
        ("aws_key",     "AWS access keys"),
        ("github_pat",  "GitHub personal access tokens"),
        ("hex_secret",  "Hex secrets (32–64 chars)"),
    ]

    var body: some View {
        Section {
            Picker("Redaction style", selection: $redactionStyle) {
                Text("Blur").tag("blur")
                Text("Pixelate").tag("pixelate")
                Text("Black box").tag("solidFill")
            }
            if redactionStyle == "blur" {
                LabeledContent("Blur radius") {
                    HStack {
                        Slider(value: $blurRadius, in: 5...40, step: 1)
                        Text("\(Int(blurRadius)) px").monospacedDigit().frame(width: 44, alignment: .trailing)
                    }
                }
            }
            if redactionStyle == "pixelate" {
                LabeledContent("Block size") {
                    HStack {
                        Slider(value: $pixelateSize, in: 4...24, step: 1)
                        Text("\(Int(pixelateSize)) px").monospacedDigit().frame(width: 44, alignment: .trailing)
                    }
                }
            }
        } header: { Text("PII Redaction Style") }

        Section {
            ForEach(allPatterns, id: \.id) { pattern in
                Toggle(pattern.label, isOn: Binding(
                    get: { enabledPatterns.contains(pattern.id) },
                    set: { on in
                        if on { if !enabledPatterns.contains(pattern.id) { enabledPatterns.append(pattern.id) } }
                        else  { enabledPatterns.removeAll { $0 == pattern.id } }
                    }
                ))
            }
        } header: { Text("Detected Pattern Types") }
          footer: { Text("Disable pattern types that cause false positives on your screenshots.").font(.caption).foregroundStyle(.secondary) }
    }
}

// MARK: - Key display label

extension Key {
    /// Human-readable label for display in the hotkey UI.
    /// Uses a dedicated property to avoid conflicting with HotKey's own
    /// `CustomStringConvertible` conformance.
    var displayName: String {
        switch self {
        case .a: return "A"; case .b: return "B"; case .c: return "C"
        case .d: return "D"; case .e: return "E"; case .f: return "F"
        case .g: return "G"; case .h: return "H"; case .i: return "I"
        case .j: return "J"; case .k: return "K"; case .l: return "L"
        case .m: return "M"; case .n: return "N"; case .o: return "O"
        case .p: return "P"; case .q: return "Q"; case .r: return "R"
        case .s: return "S"; case .t: return "T"; case .u: return "U"
        case .v: return "V"; case .w: return "W"; case .x: return "X"
        case .y: return "Y"; case .z: return "Z"
        case .zero: return "0"; case .one: return "1"; case .two: return "2"
        case .three: return "3"; case .four: return "4"; case .five: return "5"
        case .six: return "6"; case .seven: return "7"; case .eight: return "8"
        case .nine: return "9"
        case .space: return "Space"; case .return: return "↩"; case .tab: return "⇥"
        case .delete: return "⌫"; case .escape: return "⎋"
        case .leftArrow: return "←"; case .rightArrow: return "→"
        case .upArrow: return "↑"; case .downArrow: return "↓"
        case .f1: return "F1"; case .f2: return "F2"; case .f3: return "F3"
        case .f4: return "F4"; case .f5: return "F5"; case .f6: return "F6"
        case .f7: return "F7"; case .f8: return "F8"; case .f9: return "F9"
        case .f10: return "F10"; case .f11: return "F11"; case .f12: return "F12"
        default: return "?"
        }
    }
}

// MARK: - Custom Uploader Section

/// ShareX `.sxcu` destinations: import, pick the active one, remove.
private struct CustomUploaderSection: View {
    @Default(.customUploaders)          var uploaders
    @Default(.activeCustomUploaderID)   var activeID
    @State private var importError: String?

    var body: some View {
        Section {
            if uploaders.isEmpty {
                Text("No custom destinations imported yet.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Picker("Destination", selection: $activeID) {
                    Text("Manual settings below").tag("")
                    ForEach(uploaders) { uploader in
                        Text(uploader.name).tag(uploader.id.uuidString)
                    }
                }
                ForEach(uploaders) { uploader in
                    HStack {
                        Image(systemName: uploader.id.uuidString == activeID
                              ? "largecircle.fill.circle" : "circle")
                            .foregroundStyle(uploader.id.uuidString == activeID
                                             ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        Text(uploader.name)
                        Spacer()
                        Button("Remove", role: .destructive) { remove(uploader.id) }
                            .controlSize(.small)
                    }
                }
            }

            HStack {
                Button("Import .sxcu…") { importConfig() }
                Button("Import from Clipboard") { importFromClipboard() }
                    .disabled(NSPasteboard.general.string(forType: .string)?.isEmpty ?? true)
                Spacer()
            }

            if let importError {
                Text(importError)
                    .font(.caption).foregroundStyle(.red)
            }

            Text("ShareX custom uploader files work unchanged — the URL, thumbnail and deletion "
                 + "templates ({json:…}, {header:…}, {response}) are all supported.")
                .font(.caption).foregroundStyle(.secondary)
        } header: { Text("Custom Destinations (.sxcu)") }
    }

    // MARK: Actions

    private func importConfig() {
        let panel = NSOpenPanel()
        panel.title = "Import ShareX Custom Uploader"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [UTType(filenameExtension: "sxcu"), .json, .plainText].compactMap { $0 }
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else {
                importError = "Could not read \(url.lastPathComponent)."
                continue
            }
            store(json: text, fallbackName: url.deletingPathExtension().lastPathComponent)
        }
    }

    private func importFromClipboard() {
        guard let text = NSPasteboard.general.string(forType: .string) else { return }
        store(json: text, fallbackName: "Clipboard")
    }

    /// Parses before storing, so a bad file is rejected at import time rather
    /// than on the next capture.
    private func store(json: String, fallbackName: String) {
        do {
            let config = try ShareXUploaderConfig.parse(json: json)
            let name = config.name.isEmpty ? fallbackName : config.name
            // The JSON carries the destination's API keys, so it goes to the keychain.
            let stored = try Secrets.storeUploader(name: name, json: json)
            let replaced = uploaders.filter { $0.name == name }
            replaced.forEach { Secrets.removeUploader(id: $0.id) }
            var updated = uploaders.filter { $0.name != name }
            updated.append(stored)
            uploaders = updated
            activeID = stored.id.uuidString
            importError = nil
        } catch {
            importError = error.localizedDescription
        }
    }

    private func remove(_ id: UUID) {
        uploaders.removeAll { $0.id == id }
        Secrets.removeUploader(id: id)
        if activeID == id.uuidString { activeID = "" }
    }
}

// MARK: - URL Shortener Section

private struct URLShortenerSection: View {
    @Default(.urlShortenerService)             var service
    @Default(.customShortenerURLTemplate)      var template
    @Default(.customShortenerResponseTemplate) var responseTemplate

    var body: some View {
        Section {
            Picker("Service", selection: $service) {
                ForEach(ShortenerService.allCases, id: \.rawValue) { candidate in
                    Text(candidate.title).tag(candidate.rawValue)
                }
            }
            if service == ShortenerService.custom.rawValue {
                LabeledContent("Request URL") {
                    TextField("https://short.example/api?url={url}", text: $template)
                        .textFieldStyle(.roundedBorder)
                }
                LabeledContent("Response") {
                    TextField("{json:shorturl}  (empty = whole response)", text: $responseTemplate)
                        .textFieldStyle(.roundedBorder)
                }
            }
            Text("The shortened link is what lands on the clipboard. If the shortener fails, "
                 + "the original link is kept.")
                .font(.caption).foregroundStyle(.secondary)
        } header: { Text("URL Shortener") }
    }
}
