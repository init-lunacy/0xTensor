import MarkdownUI
import SwiftUI

/// MarkdownUI handles CommonMark and tables. All model-generated external
/// resources stay inert. Links require approval, and only web URLs qualify.
struct AnswerReader: View, Equatable {
    @Environment(\.phoneUI) private var ui
    let text: String
    let streaming: Bool
    @State private var link: URL?
    @ScaledMetric(relativeTo: .body) private var textSize: CGFloat = 17

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.streaming == b.streaming && a.text == b.text
    }

    var body: some View {
        Group {
            if !ui.choices.markdown {
                Text(verbatim: text).font(ui.type)
            } else if streaming, let listing = WidgetStream.openListing(text) {
                Listing(code: listing.code, language: listing.language)
            } else {
                document
            }
        }
        .font(ui.type).lineSpacing(3).textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.openURL, OpenURLAction { url in
            guard ["https","http"].contains(url.scheme?.lowercased() ?? ""),
                  url.host != nil, url.user == nil, url.password == nil else { return .discarded }
            link = url
            return .handled
        })
        .confirmationDialog("Open in browser?", isPresented: Binding(
            get: { link != nil }, set: { if !$0 { link = nil } }
        ), presenting: link) { target in
            Button("Open in browser") { UIApplication.shared.open(target) }
            Button("Cancel", role: .cancel) {}
        } message: { Text(verbatim: $0.absoluteString) }
    }

    private var document: some View {
        let stream = WidgetStream(text, streaming: streaming)
        return Markdown(stream.markdown)
            .markdownTextStyle(\.text) {
                FontSize(textSize * (ui.choices.size == .small ? 0.88 : ui.choices.size == .large ? 1.18 : 1))
                FontFamily(.system(ui.choices.face == .serif ? .serif : ui.choices.face == .rounded ? .rounded : .default))
                ForegroundColor(ui.ink)
            }
            .markdownTextStyle(\.link) { ForegroundColor(ui.accent); UnderlineStyle(Text.LineStyle(pattern: .solid)) }
            .markdownBlockStyle(\.codeBlock) { block in
                if block.language == "max-ui", let item = stream.blocks.first(where: {
                    $0.token == block.content.trimmingCharacters(in: .whitespacesAndNewlines)
                }) {
                    InteractiveCard(block: item, streaming: streaming).id(item.id)
                } else {
                    Listing(code: block.content, language: block.language ?? "")
                }
            }
            // Environment modifiers apply from the outside in. Apply the base
            // theme first so it cannot replace our native card and code styles.
            .markdownTheme(.basic)
            .markdownImageProvider(BlockedImage())
            .markdownInlineImageProvider(.asset)
    }
}

private struct BlockedImage: ImageProvider {
    func makeImage(url: URL?) -> some View {
        Label("Remote image blocked", systemImage: "photo.badge.exclamationmark")
            .font(.footnote).foregroundStyle(.secondary)
    }
}

struct Listing: View {
    @Environment(\.phoneUI) private var ui
    let code: String
    let language: String
    @State private var wrap: Bool?
    var body: some View {
        let wrapped = wrap ?? ui.choices.wrapCode
        VStack(spacing: 0) {
            HStack {
                Text(verbatim: language.isEmpty ? "Code" : language).font(.caption.monospaced()).lineLimit(1)
                Spacer()
                Button(wrapped ? "Scroll code" : "Wrap code", systemImage: wrapped ? "text.alignleft" : "arrow.turn.down.left") {
                    wrap = !wrapped
                }.frame(width: 40, height: 44)
                LocalCopy(text: code, title: "Copy code")
            }.labelStyle(.iconOnly).padding(.horizontal, 12).foregroundStyle(.secondary)
            Divider()
            let snippet = Text(verbatim: code).font(.footnote.monospaced()).padding(12)
            if wrapped { snippet.frame(maxWidth: .infinity, alignment: .leading) }
            else { ScrollView(.horizontal) { snippet.fixedSize() }.scrollBounceBehavior(.basedOnSize) }
        }.background(ui.rail, in: .rect(cornerRadius: ui.radius)).padding(.vertical, 5)
    }
}

struct LocalCopy: View {
    @Environment(\.phoneUI) private var ui
    let text: String
    let title: String
    @State private var copied = false

    var body: some View {
        Button(copied ? "Copied" : title, systemImage: copied ? "checkmark" : "doc.on.doc") {
            UIPasteboard.general.setItems([["public.utf8-plain-text": text]],
                                          options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
            copied = true
        }.labelStyle(.iconOnly).frame(minWidth: 40, minHeight: 42)
            .sensoryFeedback(.success, trigger: copied) { _, value in value && ui.choices.haptics }
            .task(id: copied) {
                guard copied else { return }
                do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
                copied = false
            }
    }
}

/// Reveal only newly laid-out lines. A growing reply never crossfades earlier text.
/// No animation loop runs when the answer stands still.
private struct RevealedLines: Shape {
    let active: Bool
    var height: CGFloat
    var animatableData: CGFloat {
        get { height }
        set { height = newValue }
    }
    func path(in rect: CGRect) -> Path {
        guard active, height > 0 else { return Path(rect) }
        return Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: min(rect.height, height)))
    }
}

struct StreamReveal: ViewModifier {
    let active: Bool
    @State private var height: CGFloat = 0
    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { next in
                if active && height > 0 && next > height {
                    withAnimation(.easeOut(duration: 0.135)) { height = next }
                } else { height = next }
            }
            .clipShape(RevealedLines(active: active, height: height))
    }
}
