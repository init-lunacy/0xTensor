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

struct CodePanel: View {
    var code: String
    var language: String
    var streaming: Bool
    @Environment(Workspace.self) private var store
    @State private var styled: AttributedString?
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(language.isEmpty ? "Code" : language).font(.callout.monospaced()).foregroundStyle(
                    .secondary)
                Spacer()
                Button {
                    store.copy(code)
                } label: {
                    Label("Copy code", systemImage: "doc.on.doc")
                }.buttonStyle(.plain).foregroundStyle(.secondary)
            }.padding(.horizontal, 14).padding(.vertical, 9)
            Divider()
            ScrollView(.horizontal) {
                Text(styled ?? AttributedString(code)).font(.system(.body, design: .monospaced))
                    .fixedSize().textSelection(.enabled).padding(14)
            }
        }.background(Color.mist, in: .rect(cornerRadius: 12)).overlay {
            RoundedRectangle(cornerRadius: 12).stroke(.primary.opacity(0.08))
        }
        .task(id: streaming ? "" : language + code) {
            styled = nil
            guard !streaming else { return }
            let tokens = await Syntax.shared.highlight(code, language: language)
            guard !Task.isCancelled, !tokens.isEmpty else { return }
            var result = AttributedString()
            for t in tokens {
                var fragment = AttributedString(t.text)
                switch t.scope.split(separator: ".").first {
                case "keyword", "built_in", "literal": fragment.foregroundColor = .iris
                case "string", "regexp", "attr": fragment.foregroundColor = .pink
                case "number", "type", "title": fragment.foregroundColor = .blue
                case "comment": fragment.foregroundColor = .secondary
                default: break
                }
                result.append(fragment)
            }
            styled = result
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
    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.streaming == rhs.streaming && lhs.text == rhs.text
    }

    let text: String
    let streaming: Bool
    @AppStorage("fontSize") private var fontSize = 15.0
    @Environment(Workspace.self) private var store
    var body: some View {
        let content = WidgetStream(text, streaming: streaming)
        Markdown(content.markdown)
            .markdownTextStyle(\.text) { FontSize(CGFloat(fontSize)) }
            .markdownBlockStyle(\.codeBlock) { block in
                if block.language == "max-ui",
                    let widget = content.blocks.first(where: {
                        $0.token == block.content.trimmingCharacters(in: .whitespacesAndNewlines)
                    })
                {
                    WidgetFence(
                        code: widget.source, language: "max-ui",
                        streaming: streaming && !widget.interrupted,
                        complete: widget.complete, pendingOpening: widget.pendingOpening
                    )
                    .id(widget.id).padding(.vertical, 6)
                } else {
                    WidgetFence(
                        code: block.content, language: block.language ?? "", streaming: streaming,
                        complete: !streaming
                    )
                    .padding(.vertical, 6)
                }
            }
            .markdownTheme(.gitHub)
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
    }
}
