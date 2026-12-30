import AppKit
import Defaults
import ReticleTools
import SwiftUI

// MARK: - Combine

struct CombineToolView: View {

    private struct Item: Identifiable {
        let id = UUID()
        let name: String
        let image: CGImage
    }

    private struct Settings: Equatable {
        var axis = ImageCombiner.Axis.vertical
        var alignment = ImageCombiner.Alignment.start
        var spacing = 0
        var order: [UUID] = []
    }

    @State private var items: [Item] = []
    @State private var settings = Settings()
    @State private var result: CGImage?
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 12) {
            HSplitView {
                list.frame(minWidth: 180, idealWidth: 200, maxWidth: 280)
                Group {
                    if let result {
                        ToolPreview(image: result)
                    } else {
                        ToolPlaceholder(text: "Drop images here", symbol: "rectangle.split.1x2")
                    }
                }
                .padding(8)
            }
            HStack {
                Picker("Direction", selection: $settings.axis) {
                    Text("Vertical").tag(ImageCombiner.Axis.vertical)
                    Text("Horizontal").tag(ImageCombiner.Axis.horizontal)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Picker("Align", selection: $settings.alignment) {
                    Text(settings.axis == .vertical ? "Left" : "Top").tag(ImageCombiner.Alignment.start)
                    Text("Center").tag(ImageCombiner.Alignment.center)
                    Text(settings.axis == .vertical ? "Right" : "Bottom").tag(ImageCombiner.Alignment.end)
                }
                .fixedSize()
                Stepper("Gap \(settings.spacing) px", value: $settings.spacing, in: 0...200, step: 2)
                Spacer()
            }
            ImageActions(image: result, name: "combined", problem: $problem)
        }
        .padding(16)
        .frame(minWidth: 580, minHeight: 420)
        .acceptsFiles { add($0) }
        .task(id: settings) { await render() }
    }

    private var list: some View {
        VStack(spacing: 6) {
            List {
                ForEach(items) { item in
                    HStack {
                        Image(decorative: item.image, scale: 1)
                            .resizable().aspectRatio(contentMode: .fit).frame(width: 32, height: 32)
                        Text(item.name).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button { remove(item) } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.borderless)
                    }
                }
                .onMove { from, to in
                    items.move(fromOffsets: from, toOffset: to)
                    settings.order = items.map(\.id)
                }
            }
            HStack {
                Button("Add…") { add(ToolFiles.choose([.image], several: true)) }
                Button("Paste") {
                    guard let image = ToolFiles.imageOnClipboard() else {
                        problem = "There is no image on the clipboard."
                        return
                    }
                    append([Item(name: "Clipboard", image: image)])
                }
            }
        }
    }

    private func add(_ urls: [URL]) {
        problem = nil
        var added: [Item] = []
        for url in urls {
            do {
                added.append(Item(name: url.lastPathComponent, image: try ImageFile.load(url)))
            } catch {
                problem = error.localizedDescription
            }
        }
        append(added)
    }

    private func append(_ added: [Item]) {
        items += added
        settings.order = items.map(\.id)
    }

    private func remove(_ item: Item) {
        items.removeAll { $0.id == item.id }
        settings.order = items.map(\.id)
    }

    private func render() async {
        let images = items.map(\.image)
        guard !images.isEmpty else {
            result = nil
            return
        }
        let current = settings
        let outcome = await ToolWork.run {
            try ImageCombiner.combine(
                images, axis: current.axis, alignment: current.alignment, spacing: current.spacing)
        }
        guard !Task.isCancelled else { return }
        switch outcome {
        case .success(let image): result = image
        case .failure(let error):
            result = nil
            problem = error.localizedDescription
        }
    }
}

/// Runs image work off the main thread.
enum ToolWork {
    static func run<Value: Sendable>(_ work: @escaping @Sendable () throws -> Value) async -> Result<Value, Error> {
        await Task.detached(priority: .userInitiated) { Result { try work() } }.value
    }
}

// MARK: - Split

struct SplitToolView: View {
    @State private var image: CGImage?
    @State private var name = "image"
    @State private var columns = 2
    @State private var rows = 1
    @State private var message: String?
    @State private var failed = false

    var body: some View {
        VStack(spacing: 12) {
            if let image {
                ToolPreview(image: image).overlay { grid(for: image) }
            } else {
                ToolPlaceholder(text: "Drop an image here", symbol: "square.split.2x1")
            }
            HStack {
                Button("Choose…") { ToolFiles.choose([.image]).first.map(open) }
                Button("Paste") {
                    if let pasted = ToolFiles.imageOnClipboard() {
                        image = pasted
                        name = "clipboard"
                        message = nil
                    } else {
                        report("There is no image on the clipboard.")
                    }
                }
                Spacer()
                Stepper("\(columns) across", value: $columns, in: 1...20)
                Stepper("\(rows) down", value: $rows, in: 1...20)
            }
            HStack {
                if let message {
                    Text(message).font(.caption).foregroundStyle(failed ? Color.red : Color.secondary)
                }
                Spacer()
                Button("Save \(columns * rows) Pieces…") { save() }
                    .buttonStyle(.borderedProminent)
                    .disabled(image == nil || columns * rows < 2)
            }
        }
        .padding(16)
        .frame(minWidth: 480, minHeight: 380)
        .acceptsFiles { $0.first.map(open) }
    }

    /// The cut lines, drawn over the picture as it is fitted into the window.
    private func grid(for image: CGImage) -> some View {
        GeometryReader { space in
            let scale = min(space.size.width / CGFloat(image.width), space.size.height / CGFloat(image.height))
            let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
            let origin = CGPoint(x: (space.size.width - size.width) / 2, y: (space.size.height - size.height) / 2)
            Path { path in
                for column in 0..<columns where column > 0 {
                    let left = origin.x + size.width * CGFloat(column) / CGFloat(columns)
                    path.move(to: CGPoint(x: left, y: origin.y))
                    path.addLine(to: CGPoint(x: left, y: origin.y + size.height))
                }
                for row in 0..<rows where row > 0 {
                    let top = origin.y + size.height * CGFloat(row) / CGFloat(rows)
                    path.move(to: CGPoint(x: origin.x, y: top))
                    path.addLine(to: CGPoint(x: origin.x + size.width, y: top))
                }
            }
            .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
        }
    }

    private func open(_ url: URL) {
        do {
            image = try ImageFile.load(url)
            name = url.deletingPathExtension().lastPathComponent
            message = nil
        } catch {
            report(error.localizedDescription)
        }
    }

    private func report(_ text: String) {
        message = text
        failed = true
    }

    private func save() {
        guard let image else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Save Here"
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let (columns, rows, name) = (columns, rows, name)
        Task {
            let outcome = await ToolWork.run {
                let pieces = try ImageSplitter.split(image, columns: columns, rows: rows)
                var saved: [URL] = []
                for (index, piece) in pieces.enumerated() {
                    let url = Self.freeURL(in: folder, name: "\(name)-\(index + 1)")
                    try ImageFile.writePNG(piece, to: url)
                    saved.append(url)
                }
                return saved
            }
            switch outcome {
            case .success(let urls):
                message = "Saved \(urls.count) pieces."
                failed = false
                NSWorkspace.shared.activateFileViewerSelecting(urls)
            case .failure(let error):
                report(error.localizedDescription)
            }
        }
    }

    /// Never writes over a file that is already in the folder.
    nonisolated private static func freeURL(in folder: URL, name: String) -> URL {
        var url = folder.appendingPathComponent("\(name).png")
        var number = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(name) (\(number)).png")
            number += 1
        }
        return url
    }
}

// MARK: - Beautify

struct BeautifyToolView: View {

    private struct Settings: Equatable {
        var source: UUID
        var style: ImageBeautifier.Style
    }

    @Default(.beautifyPadding) private var padding
    @Default(.beautifyCorners) private var corners
    @Default(.beautifyShadow) private var shadow
    @Default(.beautifyBackdrop) private var backdrop
    @State private var source = UUID()
    @State private var image: CGImage?
    @State private var result: CGImage?
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 12) {
            if let result {
                ToolPreview(image: result)
            } else {
                ToolPlaceholder(text: "Drop an image here", symbol: "sparkles.rectangle.stack")
            }
            BeautifyControls()
            HStack {
                Button("Choose…") { ToolFiles.choose([.image]).first.map(open) }
                Button("Paste") { paste(reportMissing: true) }
                ImageActions(image: result, name: "beautified", problem: $problem)
            }
        }
        .padding(16)
        .frame(minWidth: 680, minHeight: 440)
        .acceptsFiles { $0.first.map(open) }
        .onAppear { if image == nil { paste(reportMissing: false) } }
        .task(id: settings) { await render() }
    }

    private var settings: Settings {
        Settings(source: source, style: ImageBeautifier.Style(
            padding: padding, cornerRadius: corners, shadow: shadow, background: backdrop.background))
    }

    private func open(_ url: URL) {
        do {
            use(try ImageFile.load(url))
        } catch {
            problem = error.localizedDescription
        }
    }

    private func paste(reportMissing: Bool) {
        if let pasted = ToolFiles.imageOnClipboard() {
            use(pasted)
        } else if reportMissing {
            problem = "There is no image on the clipboard."
        }
    }

    private func use(_ new: CGImage) {
        image = new
        problem = nil
        source = UUID()
    }

    private func render() async {
        guard let image else { return }
        // Dragging a slider asks for many versions; only the last one matters.
        try? await Task.sleep(nanoseconds: 30_000_000)
        guard !Task.isCancelled else { return }
        let style = settings.style
        let scale = Double(NSScreen.main?.backingScaleFactor ?? 2)
        let outcome = await ToolWork.run { try ImageBeautifier.render(image, style: style, scale: scale) }
        guard !Task.isCancelled else { return }
        switch outcome {
        case .success(let image): result = image
        case .failure(let error): problem = error.localizedDescription
        }
    }
}
