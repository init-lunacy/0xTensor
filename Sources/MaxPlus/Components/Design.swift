import PDFKit
import SwiftUI
import UniformTypeIdentifiers

struct SoftButton: ButtonStyle {
    private let corner: InterfaceTheme.Corner?
    init(_ corner: InterfaceTheme.Corner? = .control) { self.corner = corner }
    static var pill: Self { Self(nil) }

    @Environment(\.isEnabled) private var enabled
    @Environment(\.tensorTheme) private var ui
    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, radius: corner.map(ui.corner))
            .opacity(enabled ? 1 : ui.disabledOpacity)
    }
    private struct Face: View {
        let configuration: ButtonStyle.Configuration
        let radius: CGFloat?
        @State private var hover = false
        @Environment(\.tensorTheme) private var ui
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            let fill = configuration.isPressed ? ui.pressed : hover && enabled ? ui.hover : .clear
            configuration.label.contentShape(Rectangle())
                .background {
                    if let radius {
                        RoundedRectangle(cornerRadius: radius).fill(fill)
                    } else {
                        Capsule().fill(fill)
                    }
                }
                .onHover { hover = $0 }
                .animation(ui.motion.touch, value: hover)
                .animation(ui.motion.touch, value: configuration.isPressed)
        }
    }
}

/// Fit by optical font size and reserve a square hit area without stretching a symbol.
struct ControlSymbol: View {
    @Environment(\.tensorTheme) private var ui
    let name: String
    let size: CGFloat?
    init(_ name: String, size: CGFloat? = nil) { self.name = name; self.size = size }

    var body: some View {
        Image(systemName: name).font(.system(size: size ?? ui.type.icon, weight: .medium))
            .fixedSize().frame(width: (size ?? ui.type.icon) + 4, height: (size ?? ui.type.icon) + 4)
            .contentTransition(ui.motion.reduced ? .identity : .symbolEffect(.replace))
    }
}

struct Glyph: View {
    @Environment(\.tensorTheme) private var ui
    let symbol: String
    let name: String
    let size: CGFloat?
    var action: () -> Void
    init(_ symbol: String, _ name: String, size: CGFloat? = nil, action: @escaping () -> Void) {
        self.symbol = symbol
        self.name = name
        self.size = size
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            ControlSymbol(symbol, size: size)
                .frame(width: ui.layout.icon, height: ui.layout.icon)
        }.buttonStyle(SoftButton()).help(name).accessibilityLabel(name)
    }
}
struct ModeBadge: View {
    @Environment(\.tensorTheme) private var ui
    let mode: ChatMode
    var body: some View {
        Label(mode.label, systemImage: mode.symbol).font(.system(size: ui.type.detail, weight: .medium))
            .foregroundStyle(mode == .local ? Color.primary : ui.accent)
    }
}
struct EngineDot: View {
    let state: EngineStatus.State
    private var color: Color {
        switch state {
        case .ready: .green
        case .failed: .red
        case .stopped, .idle: .secondary
        case .loading, .connecting, .restoring: .orange
        }
    }
    var body: some View {
        Circle().fill(color).frame(width: 7, height: 7).accessibilityHidden(true)
    }
}

struct AttachmentPreview: View {
    @Environment(\.tensorTheme) private var ui
    var upload: Upload
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(spacing: ui.layout.inset) {
            HStack {
                Text(upload.file.name).lineLimit(1).bold()
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            if upload.file.pdf {
                PDFReader(data: upload.data)
            } else if let image = NSImage(data: upload.data) {
                Image(nsImage: image).resizable().scaledToFit()
            }
        }.padding(20).frame(width: 620, height: 520)
    }
}
struct PDFReader: NSViewRepresentable {
    var data: Data
    func makeNSView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.document = PDFDocument(data: data)
        return v
    }
    func updateNSView(_ nsView: PDFView, context: Context) {}
}

extension Workspace {
    func pick() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .pdf]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { attach(panel.urls) }
    }
    func attach(_ urls: [URL]) {
        guard !importing, !locked else { return }
        importing = true
        Task {
            defer { importing = false }
            do {
                var total = draft.uploads.reduce(0) { $0 + $1.file.bytes }
                var files: [Upload] = []
                for url in urls {
                    let u = try await Task.detached(priority: .userInitiated) {
                        try FileLoader.load(url)
                    }.value
                    total += u.file.bytes
                    guard total < 96 << 20 else {
                        throw AppFailure("Attachments exceed 96 MB. Choose fewer files.")
                    }
                    files.append(u)
                }
                draft.uploads += files
                focusTicket += 1
            } catch { banner = error.localizedDescription }
        }
    }
    func pasteImage(_ bytes: Data) {
        do { draft.uploads.append(try FileLoader.validate(bytes, name: "Pasted image")) } catch {
            banner = error.localizedDescription
        }
    }
    func show(_ file: Attachment) {
        Task {
            do {
                let data: Data
                if let bytes = transient[file.id] {
                    data = bytes
                } else {
                    data = try await vault.data(for: file.id)
                }
                if !locked { preview = Upload(file: file, data: data) }
            } catch { banner = error.localizedDescription }
        }
    }
    func export(_ chat: ThreadRecord) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue =
            String(chat.title.prefix(70)).replacingOccurrences(of: "/", with: "-") + ".md"
        panel.message =
            "Export an unencrypted Markdown copy. Attachments and hidden thinking are excluded."
        if panel.runModal() == .OK, let url = panel.url {
            do { try chat.markdown.write(to: url, atomically: true, encoding: .utf8) } catch {
                banner = error.localizedDescription
            }
        }
    }
    @discardableResult func copy(_ text: String) -> Bool {
        NSPasteboard.general.clearContents()
        let copied = NSPasteboard.general.setString(text, forType: .string)
        toast(copied ? "Copied" : "Could not copy")
        return copied
    }
}
