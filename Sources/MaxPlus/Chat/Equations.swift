import SwiftUI

/// Only convert closed display math outside Markdown code. The original reply stays
/// untouched for copying, export, history and inference.
enum DisplayMath {
    static func markdown(_ text: String) -> String {
        guard text.contains("$$") || text.contains("\\[") else { return text }
        let lines = text.components(separatedBy: "\n")
        var output = [String]()
        var fence: WidgetStream.Fence?
        var i = 0
        while i < lines.count {
            let line = lines[i]
            defer { i += 1 }
            if let current = fence {
                if current.closes(line) { fence = nil }
            } else if let start = WidgetStream.Fence(line) {
                fence = start
            } else if line.hasPrefix("$$") || line.hasPrefix("\\[") {
                let end = line.hasPrefix("$$") ? "$$" : "\\]"
                var j = i
                while j < min(lines.count - 1, i + 30),
                    !lines[j].hasSuffix(end) || (j == i && line.count == 2) {
                    if WidgetStream.Fence(lines[j + 1]) != nil { break }
                    j += 1
                }
                let raw = lines[i...j].joined(separator: "\n")
                if raw.count > 4, raw.hasSuffix(end), raw.utf8.count <= 2052 {
                    output.append("~~~math\n" + raw.dropFirst(2).dropLast(2) + "\n~~~")
                    i = j
                    continue
                }
            }
            output.append(line)
        }
        return output.joined(separator: "\n")
    }
}

private actor EquationRenderer {
    static let shared = EquationRenderer()

    func render(_ source: String) -> Data? {
        guard source.utf8.count <= 2048, !Task.isCancelled else { return nil }
        let process = Process()
        var path = Bundle.main.bundleURL.appending(path: "Contents/Helpers/FormulaRenderer")
        #if DEBUG
        if Bundle.main.bundleURL.pathExtension != "app", let url = Bundle.main.executableURL {
            path = url.deletingLastPathComponent().appending(path: "FormulaRenderer")
        }
        #endif
        process.executableURL = path
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            try input.fileHandleForWriting.write(contentsOf: Data(source.utf8))
            try input.fileHandleForWriting.close()
            let bytes = try output.fileHandleForReading.readToEnd()
            process.waitUntilExit()
            return process.terminationStatus == 0 ? bytes : nil
        } catch {
            if process.isRunning { process.terminate() }
            return nil
        }
    }
}

struct Equation: View {
    @Environment(\.tensorTheme) private var ui
    @AppStorage("fontSize") private var fontSize = 15.0
    let source: String
    @State private var image: NSImage?
    @State private var showSource = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let image, !showSource {
                ScrollView(.horizontal) {
                    Image(nsImage: image).renderingMode(.template).resizable()
                        .frame(width: image.size.width * fontSize / 30,
                               height: image.size.height * fontSize / 30)
                        .accessibilityLabel(source)
                }.scrollBounceBehavior(.basedOnSize)
            } else {
                Text(source).font(.body.monospaced()).textSelection(.enabled)
            }
            HStack {
                if image != nil {
                    Button(showSource ? "Show equation" : "Show LaTeX") { showSource.toggle() }
                }
                Spacer()
                CopyButton(text: source, title: "Copy LaTeX", labeled: true) {}
            }.buttonStyle(.plain).font(.caption).foregroundStyle(.secondary)
        }.padding(ui.layout.padding).tensorSurface(.inset, fill: ui.mist)
            .task(id: source) {
                image = nil
                if let data = await EquationRenderer.shared.render(source), !Task.isCancelled {
                    image = NSImage(data: data)
                }
            }
    }
}
