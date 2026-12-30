import AppKit
import ReticleTools
import SwiftUI

/// ShareX's "cut out": drag over rows or columns to take them out of an image.
struct CutToolView: View {
    @State private var image: CGImage?
    @State private var history: [CGImage] = []
    @State private var axis = ImageCombiner.Axis.vertical
    /// The chosen strip, as a fraction of the image.
    @State private var strip: ClosedRange<CGFloat>?
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 12) {
            if let image {
                GeometryReader { space in
                    picture(image, in: space.size)
                }
            } else {
                ToolPlaceholder(text: "Drop an image here", symbol: "scissors")
            }
            HStack {
                Button("Choose…") { ToolFiles.choose([.image]).first.map(open) }
                Button("Paste") {
                    if let pasted = ToolFiles.imageOnClipboard() { use(pasted) } else {
                        problem = "There is no image on the clipboard."
                    }
                }
                Picker("Remove", selection: $axis) {
                    Text("Rows").tag(ImageCombiner.Axis.vertical)
                    Text("Columns").tag(ImageCombiner.Axis.horizontal)
                }
                .pickerStyle(.segmented)
                .fixedSize()
                .onChange(of: axis) { _ in strip = nil }
                Spacer()
                Button("Undo") { undo() }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(history.isEmpty)
                Button("Cut Out") { cut() }
                    .keyboardShortcut(.return, modifiers: [])
                    .disabled(strip == nil)
            }
            ImageActions(image: image, name: "cut", problem: $problem)
        }
        .padding(16)
        .frame(minWidth: 580, minHeight: 420)
        .acceptsFiles { $0.first.map(open) }
    }

    private func picture(_ image: CGImage, in space: CGSize) -> some View {
        let scale = min(space.width / CGFloat(image.width), space.height / CGFloat(image.height))
        let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        let isVertical = axis == .vertical
        let length = isVertical ? size.height : size.width
        return ZStack(alignment: .topLeading) {
            Image(decorative: image, scale: 1).resizable()
            if let strip {
                Rectangle()
                    .fill(Color.red.opacity(0.35))
                    .frame(
                        width: isVertical ? size.width : (strip.upperBound - strip.lowerBound) * length,
                        height: isVertical ? (strip.upperBound - strip.lowerBound) * length : size.height)
                    .offset(
                        x: isVertical ? 0 : strip.lowerBound * length,
                        y: isVertical ? strip.lowerBound * length : 0)
            }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 2).onChanged { drag in
            let from = (isVertical ? drag.startLocation.y : drag.startLocation.x) / length
            let to = (isVertical ? drag.location.y : drag.location.x) / length
            strip = max(0, min(1, min(from, to)))...max(0, min(1, max(from, to)))
        })
        .position(x: space.width / 2, y: space.height / 2)
    }

    private func open(_ url: URL) {
        do {
            use(try ImageFile.load(url))
        } catch {
            problem = error.localizedDescription
        }
    }

    private func use(_ new: CGImage) {
        image = new
        history = []
        strip = nil
        problem = nil
    }

    private func undo() {
        guard let last = history.popLast() else { return }
        image = last
        strip = nil
    }

    private func cut() {
        guard let image, let strip else { return }
        let length = CGFloat(axis == .vertical ? image.height : image.width)
        let range = Int((strip.lowerBound * length).rounded())..<Int((strip.upperBound * length).rounded())
        do {
            let result = try ImageCutter.cut(image, axis: axis, range: range)
            history.append(image)
            self.image = result
            self.strip = nil
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }
}
