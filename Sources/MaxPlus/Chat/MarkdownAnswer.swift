import JavaScriptCore
import MarkdownUI
import SwiftUI

/// Use the web app's bundled Highlight.js locally. Never evaluate model text as script.
actor Syntax {
    static let shared = Syntax()
    struct Token: Sendable {
        var text: String
        var scope: String
    }
    private var js: JSContext?
    func highlight(_ code: String, language: String) -> [Token] {
        guard !language.isEmpty, code.utf8.count < 50000, !Task.isCancelled else { return [] }
        if js == nil, let url = Bundle.main.url(forResource: "highlight", withExtension: "js"),
            let source = try? String(contentsOf: url, encoding: .utf8), let context = JSContext()
        {
            context.evaluateScript(source)
            context.evaluateScript(
                """
                function segments(code, lang) {
                  if(!hljs.getLanguage(lang))return [];
                  const out = [];
                  function visit(node, scope) {
                    if(typeof node === 'string'){out.push([node,scope]);return}
                    for(const child of node.children) visit(child,node.scope || scope);
                  }
                  visit(hljs.highlight(code,{language:lang,ignoreIllegals:true})._emitter.rootNode,'');
                  return out;
                }
                """)
            js = context
        }
        guard
            let rows = js?.objectForKeyedSubscript("segments")?.call(withArguments: [code, language])?
                .toArray() as? [[String]], rows.count < 10000, rows.allSatisfy({ $0.count == 2 }),
            rows.map({ $0[0] }).joined() == code
        else { return [] }
        return rows.map { Token(text: $0[0], scope: $0[1]) }
    }
}

private struct HighlightRequest: Equatable {
    let language: String
    let code: String
    let accent: InterfaceChoices.Accent
}

struct CodePanel: View {
    @Environment(\.tensorTheme) private var ui
    #if DEBUG
    @Environment(\.traceOwner) private var traceOwner
    #endif
    var code: String
    var language: String
    var streaming: Bool
    @State private var copied = 0
    @State private var styled: AttributedString?
    @AppStorage("wrapCode") private var wrap = false
    @AppStorage("fontSize") private var fontSize = 15.0
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(language.isEmpty ? "Code" : language).font(.callout.monospaced()).foregroundStyle(
                    .secondary)
                Spacer()
                Button { wrap.toggle() } label: {
                    Image(systemName: wrap ? "text.alignleft" : "arrow.turn.down.left")
                }.buttonStyle(SoftButton()).help(wrap ? "Disable wrapping" : "Wrap long lines")
                    .accessibilityLabel(wrap ? "Disable wrapping" : "Wrap long lines")
                CopyButton(text: code, title: "Copy code", labeled: true) { copied &+= 1 }.foregroundStyle(.secondary)
            }.padding(.horizontal, ui.layout.padding).padding(.vertical, 9)
            Divider()
            let listing = (styled.map { Text($0) } ?? Text(verbatim: code))
                .font(.system(size: max(11, fontSize - 1.5), design: .monospaced))
                .lineSpacing(4).textSelection(.enabled).padding(ui.layout.padding)
            if wrap {
                listing.fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollView(.horizontal) { listing.fixedSize() }.scrollBounceBehavior(.basedOnSize)
            }
        }.copyPulse(copied).tensorSurface(.inset, fill: ui.mist).overlay {
            RoundedRectangle(cornerRadius: ui.corner(.inset)).stroke(.primary.opacity(0.08))
        }
        .task(id: streaming ? nil : HighlightRequest(language: language, code: code, accent: ui.choices.accent)) {
            styled = nil
            guard !streaming else { return }
            #if DEBUG
            let start = CACurrentMediaTime()
            #endif
            let tokens = await Syntax.shared.highlight(code, language: language)
            guard !Task.isCancelled, !tokens.isEmpty else { return }
            var result = AttributedString()
            for t in tokens {
                var fragment = AttributedString(t.text)
                switch t.scope.split(separator: ".").first {
                case "keyword", "built_in", "literal": fragment.foregroundColor = ui.accent
                case "string", "regexp", "attr": fragment.foregroundColor = .pink
                case "number", "type", "title": fragment.foregroundColor = .blue
                case "comment": fragment.foregroundColor = .secondary
                default: break
                }
                result.append(fragment)
            }
            styled = result
            #if DEBUG
            TraceSession.shared.highlighted(traceOwner, since: start)
            #endif
        }
    }
}

struct InertImage: ImageProvider {
    func makeImage(url: URL?) -> some View {
        Label("Remote image blocked", systemImage: "photo.badge.exclamationmark").foregroundStyle(
            .secondary)
    }
}
struct MarkdownAnswer: View, Equatable {
    @Environment(\.tensorTheme) private var ui
    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.streaming == rhs.streaming && lhs.text == rhs.text
    }

    let text: String
    let streaming: Bool
    @AppStorage("fontSize") private var fontSize = 15.0
    @Environment(Workspace.self) private var store
    #if DEBUG
    @Environment(\.traceOwner) private var traceOwner
    #endif
    var body: some View {
        if streaming, let listing = WidgetStream.openListing(text) {
            CodePanel(code: listing.code, language: listing.language, streaming: true)
                .padding(.vertical, ui.layout.tight)
            writing
        } else {
            document
        }
    }
    private func prepare() -> (WidgetStream, Markdown) {
        let content = WidgetStream(text, streaming: streaming)
        return (content, Markdown(streaming ? content.markdown : DisplayMath.markdown(content.markdown)))
    }
    @ViewBuilder private var document: some View {
        #if DEBUG
        let (content, markdown) = TraceSession.shared.measured(traceOwner, operation: prepare)
        #else
        let (content, markdown) = prepare()
        #endif
        markdown
            .markdownTextStyle(\.text) { FontSize(CGFloat(fontSize)) }
            .markdownBlockStyle(\.codeBlock) { block in
                if !streaming, ["math", "latex"].contains(block.language ?? "") {
                    Equation(source: block.content)
                } else if block.language == "max-ui",
                    let widget = content.blocks.first(where: {
                        $0.token == block.content.trimmingCharacters(in: .whitespacesAndNewlines)
                    })
                {
                    WidgetFence(
                        code: widget.source, language: "max-ui",
                        streaming: streaming && !widget.interrupted,
                        complete: widget.complete, pendingOpening: widget.pendingOpening
                    )
                    .id(widget.id).padding(.vertical, ui.layout.tight)
                } else {
                    WidgetFence(
                        code: block.content, language: block.language ?? "", streaming: streaming,
                        complete: !streaming
                    )
                    .padding(.vertical, ui.layout.tight)
                }
            }
            .markdownTheme(.precisionReading)
            .markdownImageProvider(InertImage())
            .markdownInlineImageProvider(.asset)
            .environment(
                \.openURL,
                OpenURLAction { url in
                    guard Source(url: url.absoluteString).link != nil else { return .discarded }
                    store.link = url
                    return .handled
                }
            )
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        if content.writingCode { writing }
    }
    private var writing: some View {
        HStack {
            MatrixMark(.code, scale: .compact)
            Text("Writing code").font(.caption)
        }.foregroundStyle(.secondary)
    }
}
