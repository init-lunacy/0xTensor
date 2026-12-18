import PDFKit
import SwiftUI
import UniformTypeIdentifiers

extension Color {
    static let iris = Color(
        nsColor: NSColor(name: nil) {
            $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(srgbRed: 0.65, green: 0.62, blue: 1, alpha: 1)
                : NSColor(srgbRed: 0.34, green: 0.27, blue: 0.86, alpha: 1)
        })
    static let mist = Color.primary.opacity(0.048)
}

struct SoftButton: ButtonStyle {
    var radius: CGFloat = 9
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, radius: radius).opacity(enabled ? 1 : 0.4)
    }
    private struct Face: View {
        let configuration: ButtonStyle.Configuration
        let radius: CGFloat
        @State private var hover = false
        @Environment(\.accessibilityReduceMotion) private var reduce
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            configuration.label.contentShape(Rectangle())
                .background(
                    Color.primary.opacity(configuration.isPressed ? 0.11 : hover && enabled ? 0.065 : 0),
                    in: .rect(cornerRadius: radius)
                )
                .onHover { hover = $0 }
                .scaleEffect(reduce || !configuration.isPressed ? 1 : 0.974)
                .animation(reduce ? nil : Motion.touch, value: hover)
                .animation(reduce ? nil : Motion.touch, value: configuration.isPressed)
        }
    }
}
struct Glyph: View {
    let symbol: String
    let name: String
    var size: CGFloat = 15
    var action: () -> Void
    init(_ symbol: String, _ name: String, size: CGFloat = 15, action: @escaping () -> Void) {
        self.symbol = symbol
        self.name = name
        self.size = size
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .medium)).frame(
                width: 30, height: 30)
        }.buttonStyle(SoftButton()).help(name).accessibilityLabel(name)
    }
}
struct ModeBadge: View {
    let mode: ChatMode
    var body: some View {
        Label(mode.label, systemImage: mode.symbol).font(.system(size: 13, weight: .medium))
            .foregroundStyle(mode == .local ? Color.primary : Color.iris)
    }
}
struct EngineDot: View {
    let engine: Engine
    var body: some View {
        Circle().fill(engine.online ? .green : engine.loading ? .orange : .secondary).frame(
            width: 7, height: 7)
    }
}
struct AttachmentPreview: View {
    var upload: Upload
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(spacing: 12) {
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
    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        toast("Copied")
    }
}
