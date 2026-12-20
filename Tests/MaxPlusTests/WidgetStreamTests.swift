import Foundation
import Testing

@testable import MaxPlus

private let widgetJSON = #"{"version":1,"items":[{"id":"x","type":"text","text":"Hello"}]}"#

@Test func widgetEveryStreamingPrefixHidesSource() {
    let answer = "Intro\n\n```max-ui\n" + widgetJSON + "\n```\nAfter"
    for end in answer.indices {
        let prefix = String(answer[..<end])
        let parsed = WidgetStream(prefix, streaming: true)
        #expect(!parsed.markdown.contains("version"))
        #expect(!parsed.markdown.contains("max-\n"))
        if prefix.contains("```max-ui\n") {
            #expect(parsed.blocks.count == 1)
            #expect(parsed.blocks.first?.id == 7)
        }
    }
}

@Test func widgetCompletedBlocksAppearWhileLaterBlocksStream() throws {
    let first = "```max-ui\n" + widgetJSON + "\n```\n"
    let parsed = WidgetStream("Before\n\n" + first + "\n**Between**\n\n~~~max-ui\n{", streaming: true)
    #expect(parsed.blocks.count == 2)
    #expect(parsed.blocks[0].complete)
    #expect(!parsed.blocks[1].complete)
    #expect(parsed.markdown.contains("**Between**"))
    #expect(try WidgetParser.parse(parsed.blocks[0].source).items.count == 1)
    let final = WidgetStream("Before\n\n" + first, streaming: false)
    #expect(final.blocks[0].id == parsed.blocks[0].id)
}

@Test func widgetInterruptedAndMalformedBlocksKeepSourceForRecovery() {
    let partial = WidgetStream("```max-ui\n{bad", streaming: false)
    #expect(partial.blocks.count == 1)
    #expect(!partial.blocks[0].complete)
    #expect(partial.blocks[0].source == "{bad")
    #expect(!partial.markdown.contains("{bad"))
    let recovered = WidgetStream("```max-ui\n{bad\n```max-ui\n" + widgetJSON + "\n```", streaming: true)
    #expect(recovered.blocks.count == 2)
    #expect(!recovered.blocks[0].complete)
    #expect(recovered.blocks[0].interrupted)
    #expect(recovered.blocks[1].complete)
    #expect(throws: (any Error).self) { try WidgetParser.parse("{bad") }
}

@Test func widgetPreservesOrdinaryMarkdownAndCode() {
    let markdown =
        "# Title\n\n| A | B |\n|---|---|\n| 1 | 2 |\n\n```swift\nlet x = 1\n```\n\n> Quote\n\n- [Link](https://example.com)\n"
    #expect(WidgetStream(markdown, streaming: true).markdown == markdown)
    let literal = "````markdown\n```max-ui\n" + widgetJSON + "\n```\n````\n"
    #expect(WidgetStream(literal, streaming: false).markdown == literal)
    #expect(WidgetStream(literal, streaming: false).blocks.isEmpty)
}

@Test func widgetFenceDelimitersMatchAndExactLanguageOnly() {
    let parsed = WidgetStream("  ~~~~max-ui\n" + widgetJSON + "\n~~~\n  ~~~~\nTail", streaming: true)
    #expect(parsed.blocks.count == 1)
    #expect(parsed.blocks[0].complete)
    #expect(parsed.blocks[0].source.hasSuffix("~~~\n"))
    #expect(parsed.markdown.hasSuffix("Tail"))
    for tag in ["max-ui-extra", "MAX-UI", "json", "max-ui extra"] {
        let source = "```" + tag + "\n" + widgetJSON + "\n```"
        #expect(WidgetStream(source, streaming: false).markdown == source)
    }
}
