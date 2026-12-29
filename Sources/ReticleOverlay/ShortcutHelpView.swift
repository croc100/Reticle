import SwiftUI

/// The keyboard cheat sheet, toggled with `?` while the overlay is up.
///
/// Discoverability is the whole point: single-key tools are only fast once you
/// know they exist, and nobody reads a README mid-screenshot.
struct ShortcutHelpView: View {
    @ObservedObject var vm: OverlayViewModel

    private let actions: [(String, String)] = [
        ("⏎",   "Capture / Done"),
        ("⎋",   "Cancel"),
        ("⌘C",  "Copy to clipboard only"),
        ("⌘S",  "Save to file only"),
        ("⌘Z",  "Undo"),
        ("⇧⌘Z", "Redo"),
        ("⌫",   "Delete selected"),
        ("⇧drag", "Constrain square / 45°"),
        ("?",   "Toggle this sheet"),
    ]

    private var tools: [(key: Character, name: String)] { AnnotationTool.shortcutCheatSheet }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Keyboard Shortcuts")
                    .font(.headline)
                Spacer()
                Button {
                    vm.showsShortcutHelp = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.escape, modifiers: [])
            }

            HStack(alignment: .top, spacing: 28) {
                column(title: "Tools", rows: tools.map { (String($0.key).uppercased(), $0.name) })
                column(title: "Actions", rows: actions)
            }
        }
        .padding(20)
        .frame(width: 520)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.12), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.4), radius: 24, y: 10)
    }

    @ViewBuilder
    private func column(title: String, rows: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            // Two sub-columns keep the sheet from growing taller than the screen.
            let half = (rows.count + 1) / 2
            HStack(alignment: .top, spacing: 20) {
                rowStack(Array(rows.prefix(half)))
                if rows.count > half { rowStack(Array(rows.dropFirst(half))) }
            }
        }
    }

    @ViewBuilder
    private func rowStack(_ rows: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(rows, id: \.0) { key, name in
                HStack(spacing: 8) {
                    Text(key)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .frame(minWidth: 34)
                        .padding(.vertical, 2).padding(.horizontal, 5)
                        .background(Color.primary.opacity(0.1), in: RoundedRectangle(cornerRadius: 4))
                    Text(name)
                        .font(.system(size: 12))
                        .foregroundStyle(.primary)
                }
            }
        }
    }
}
