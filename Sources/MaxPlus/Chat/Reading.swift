import MarkdownUI
import SwiftUI

extension Theme {
    @MainActor static let precisionReading = Theme.gitHub
        .heading1 { block in
            block.label.markdownTextStyle { FontWeight(.semibold); FontSize(.em(1.42)) }
                .markdownMargin(top: 22, bottom: 10)
        }
        .heading2 { block in
            block.label.markdownTextStyle { FontWeight(.semibold); FontSize(.em(1.24)) }
                .markdownMargin(top: 20, bottom: 8)
        }
        .heading3 { block in
            block.label.markdownTextStyle { FontWeight(.semibold); FontSize(.em(1.1)) }
                .markdownMargin(top: 16, bottom: 7)
        }
        .paragraph { block in
            block.label.fixedSize(horizontal: false, vertical: true)
                .relativeLineSpacing(.em(0.24)).markdownMargin(top: 0, bottom: 12)
        }
        .table { block in
            ScrollView(.horizontal) {
                block.label.fixedSize(horizontal: true, vertical: true)
                    .markdownTableBorderStyle(.init(color: InterfaceTheme.ink.opacity(0.12)))
                    .markdownTableBackgroundStyle(.alternatingRows(InterfaceTheme.canvas, InterfaceTheme.rail))
            }.scrollBounceBehavior(.basedOnSize).markdownMargin(top: 6, bottom: 14)
        }
        .tableCell { cell in
            cell.label.markdownTextStyle {
                if cell.row == 0 { FontWeight(.semibold) }
                FontSize(.em(0.92))
            }.monospacedDigit().padding(.vertical, 7).padding(.horizontal, 11)
        }
}

struct SourceStrip: View {
    @Environment(Workspace.self) private var store
    let sources: [Source]
    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(Array(sources.enumerated()), id: \.offset) { index, source in
                    if let link = source.link {
                        Button { store.link = link } label: {
                            HStack(spacing: 6) {
                                Text("\(index + 1)").font(.caption.monospacedDigit())
                                Text(link.host ?? "Source").lineLimit(1)
                                Image(systemName: source.opened == true ? "doc.text" : "text.quote")
                                    .foregroundStyle(.secondary)
                            }.padding(.horizontal, 8).frame(height: 25)
                                .background(InterfaceTheme.rail, in: Capsule())
                        }.buttonStyle(SoftButton.pill).font(.caption.weight(.medium))
                            .accessibilityValue(source.opened == true ? "Opened" : "Excerpt")
                            .help((source.opened == true ? "Opened · " : "Excerpt · ")
                                + (source.title ?? link.absoluteString))
                    }
                }
            }
        }.scrollBounceBehavior(.basedOnSize)
    }
}
