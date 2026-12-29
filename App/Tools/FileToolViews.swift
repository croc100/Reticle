import AppKit
import ReticleTools
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Checksum

struct ChecksumToolView: View {
    @State private var file: URL?
    @State private var hashes: FileHashes?
    @State private var progress = 0.0
    @State private var expected = ""
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text(file?.lastPathComponent ?? "Drop a file here")
                    .foregroundStyle(file == nil ? .secondary : .primary)
                    .lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("Choose…") { ToolFiles.choose([.item]).first.map(open) }
            }
            if let hashes {
                ForEach(hashes.all, id: \.name) { entry in
                    HStack {
                        Text(entry.name).frame(width: 70, alignment: .leading).foregroundStyle(.secondary)
                        Text(entry.value)
                            .font(.system(.caption, design: .monospaced))
                            .lineLimit(1).truncationMode(.middle)
                            .textSelection(.enabled)
                        Spacer()
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(entry.value, forType: .string)
                        } label: { Image(systemName: "doc.on.doc") }
                            .buttonStyle(.borderless)
                            .help("Copy \(entry.name)")
                    }
                }
            } else if let problem {
                Text(problem).foregroundStyle(.red)
            } else if file != nil {
                ProgressView(value: progress)
            }
            TextField("Paste a checksum to compare", text: $expected)
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
            if let hashes, !expected.trimmingCharacters(in: .whitespaces).isEmpty {
                if let match = hashes.match(expected) {
                    Label("Matches \(match)", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Label("Does not match", systemImage: "xmark.octagon.fill").foregroundStyle(.red)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(minWidth: 520, minHeight: 300)
        .contentShape(Rectangle())
        .acceptsFiles { $0.first.map(open) }
        .task(id: file) { await compute() }
    }

    private func open(_ url: URL) {
        hashes = nil
        problem = nil
        progress = 0
        file = url
    }

    private func compute() async {
        guard let file, hashes == nil else { return }
        let work = Task.detached(priority: .userInitiated) {
            try FileHasher.hash(file) { value in
                Task { @MainActor in progress = value }
            }
        }
        do {
            let value = try await withTaskCancellationHandler {
                try await work.value
            } onCancel: {
                work.cancel()
            }
            if !Task.isCancelled { hashes = value }
        } catch is CancellationError {
        } catch {
            problem = error.localizedDescription
        }
    }
}

// MARK: - Convert video

struct ConvertToolView: View {
    @State private var source: URL?
    @State private var format = VideoTools.Format.h264
    @State private var size = VideoTools.Size.original
    @State private var progress: Double?
    @State private var work: Task<Void, Never>?
    @State private var result: URL?
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 14) {
            if let source {
                Label(source.lastPathComponent, systemImage: "film")
                    .font(.title3).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ToolPlaceholder(text: "Drop a video here", symbol: "film")
            }
            HStack {
                Button("Choose…") { ToolFiles.choose([.movie]).first.map(open) }
                Spacer()
                Picker("Format", selection: $format) {
                    ForEach(VideoTools.Format.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .fixedSize()
                .onChange(of: format) { new in
                    if !new.sizes.contains(size) { size = new.sizes[0] }
                }
                Picker("Size", selection: $size) {
                    ForEach(format.sizes, id: \.self) { Text($0.title).tag($0) }
                }
                .fixedSize()
            }
            .disabled(progress != nil)
            HStack {
                if let progress {
                    ProgressView(value: progress)
                    Button("Cancel") { work?.cancel() }
                } else {
                    if let problem {
                        Text(problem).font(.caption).foregroundStyle(.red)
                    } else if let result {
                        Text("Saved \(result.lastPathComponent)").font(.caption).foregroundStyle(.secondary)
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([result]) }
                        Button("Upload") { UploadService.shared.uploadFile(at: result) }
                    }
                    Spacer()
                    Button("Convert…") { convert() }
                        .buttonStyle(.borderedProminent)
                        .disabled(source == nil)
                }
            }
        }
        .padding(16)
        .frame(minWidth: 520, minHeight: 280)
        .contentShape(Rectangle())
        .acceptsFiles { if progress == nil { $0.first.map(open) } }
        .onDisappear { work?.cancel() }
    }

    private func open(_ url: URL) {
        source = url
        result = nil
        problem = nil
    }

    private func convert() {
        guard let source,
              let output = ToolFiles.save(
                as: source.deletingPathExtension().lastPathComponent + "." + format.fileExtension,
                type: format == .gif ? .gif : .mpeg4Movie)
        else { return }
        let (format, size) = (format, size)
        progress = 0
        problem = nil
        result = nil
        work = Task {
            do {
                try await VideoTools.convert(source, to: output, format: format, size: size) { value in
                    Task { @MainActor in if progress != nil { progress = min(1, max(0, value)) } }
                }
                result = output
            } catch is CancellationError {
            } catch {
                problem = error.localizedDescription
            }
            progress = nil
        }
    }
}

// MARK: - Video thumbnails

struct SheetToolView: View {

    private struct Settings: Equatable {
        var source: URL?
        var columns = 4
        var rows = 3
    }

    @State private var settings = Settings()
    @State private var sheet: CGImage?
    @State private var isWorking = false
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                if let sheet {
                    ToolPreview(image: sheet).opacity(isWorking ? 0.4 : 1)
                } else if !isWorking {
                    ToolPlaceholder(text: "Drop a video here", symbol: "square.grid.3x2")
                }
                if isWorking { ProgressView() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack {
                Button("Choose…") { ToolFiles.choose([.movie]).first.map(open) }
                Spacer()
                Stepper("\(settings.columns) across", value: $settings.columns, in: 1...8)
                Stepper("\(settings.rows) down", value: $settings.rows, in: 1...8)
            }
            ImageActions(
                image: sheet,
                name: (settings.source?.deletingPathExtension().lastPathComponent ?? "video") + "-thumbnails",
                problem: $problem)
        }
        .padding(16)
        .frame(minWidth: 560, minHeight: 420)
        .contentShape(Rectangle())
        .acceptsFiles { $0.first.map(open) }
        .task(id: settings) { await render() }
    }

    private func open(_ url: URL) {
        sheet = nil
        problem = nil
        settings.source = url
    }

    private func render() async {
        guard let source = settings.source else { return }
        isWorking = true
        do {
            let made = try await VideoTools.thumbnailSheet(
                source, columns: settings.columns, rows: settings.rows)
            guard !Task.isCancelled else { return }
            sheet = made
        } catch {
            // Changing a setting cancels this run and starts the next one.
            guard !Task.isCancelled else { return }
            sheet = nil
            problem = error.localizedDescription
        }
        isWorking = false
    }
}
