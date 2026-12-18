import Foundation
import Testing

@testable import MaxPlus

@Test func widgetSchemaRendersNativeValues() throws {
    let doc = try WidgetParser.parse(
        #"{"version":1,"title":"Weekly plan","items":[{"id":"trend","type":"chart","points":[{"label":"Mon","value":3},{"label":"Tue","value":5}],"style":"line"},{"id":"tasks","type":"checklist","options":[{"id":"first","label":"Read the brief","detail":"Take five minutes."}]},{"id":"budget","type":"slider","min":0,"max":100,"step":5,"value":25,"unit":"minutes"}]}"#
    )
    #expect(doc.title == "Weekly plan")
    #expect(doc.items.count == 3)
    guard case .chart(let points, let style, _) = doc.items[0].content else {
        Issue.record("Expected a chart")
        return
    }
    #expect(points.map(\.value) == [3, 5])
    #expect(style == "line")
}

@Test func widgetSchemaRejectsUnsupportedEffectsAndMalformedValues() {
    let invalid = [
        #"{"version":2,"items":[{"id":"x","type":"text","text":"Hello"}]}"#,
        #"{"version":true,"items":[{"id":"x","type":"text","text":"Hello"}]}"#,
        #"{"version":1,"items":[{"id":"x","type":"text","text":"Hello","action":"openURL"}]}"#,
        #"{"version":1,"items":[{"id":"x","type":"script","text":"alert(1)"}]}"#,
        #"{"version":1,"items":[{"id":"x","type":"slider","min":0,"max":10,"step":0,"value":5}]}"#,
        #"{"version":1,"items":[{"id":"x","type":"slider","min":0,"max":10,"step":1,"value":11}]}"#,
        #"{"version":1,"items":[{"id":"x","type":"metric","value":20}]}"#,
        #"{"version":1,"items":[{"id":"x","type":"text","text":"a"},{"id":"x","type":"text","text":"b"}]}"#,
        #"{"version":1,"items":[{"id":"x","type":"chart","points":[{"label":"A","value":true}]}]}"#,
        #"{"version":1,"items":[{"id":"x","type":"chart","points":[{"label":"A","value":1e13}]}]}"#,
        #"{"version":1,"items":[{"id":"x","type":"choice","options":[{"id":"a","label":"A"},{"id":"a","label":"B"}]}]}"#,
        #"{"version":1,"items":[]}"#,
        #"{"version":1,"items":["#,
    ]
    for source in invalid {
        #expect(throws: (any Error).self) { try WidgetParser.parse(source) }
    }
}

@Test func widgetSchemaBoundsPayloadAndCollections() {
    let oversized = String(repeating: " ", count: WidgetParser.maximumBytes + 1)
    #expect(throws: (any Error).self) { try WidgetParser.parse(oversized) }
    let item = #"{"id":"x","type":"text","text":"ok"}"#
    let tooMany =
        "{\"version\":1,\"items\":[" + Array(repeating: item, count: 17).joined(separator: ",") + "]}"
    #expect(throws: (any Error).self) { try WidgetParser.parse(tooMany) }
    let deep = String(repeating: "[", count: 1000) + "0" + String(repeating: "]", count: 1000)
    #expect(throws: (any Error).self) { try WidgetParser.parse(deep) }
}
