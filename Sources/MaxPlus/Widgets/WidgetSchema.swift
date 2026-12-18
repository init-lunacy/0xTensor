import CoreFoundation
import Foundation

/// A value-only format. Nothing in this module evaluates code or performs model-requested actions.
struct WidgetDocument: Sendable {
    let title: String?
    let caption: String?
    let items: [WidgetItem]
}
struct WidgetDatum: Sendable, Identifiable {
    let id: String
    let label: String
    let value: Double
}
struct WidgetOption: Sendable, Identifiable {
    let id: String
    let label: String
    let detail: String?
}
struct WidgetItem: Sendable, Identifiable {
    enum Content: Sendable {
        case text(String)
        case metric(value: String, detail: String?)
        case chart(points: [WidgetDatum], style: String, unit: String?)
        case checklist([WidgetOption])
        case choice([WidgetOption])
        case slider(min: Double, max: Double, step: Double, value: Double, unit: String?)
        case diagram([WidgetOption])
    }
    let id: String
    let title: String?
    let content: Content
}

enum WidgetParser {
    static let maximumBytes = 32_768
    enum Invalid: Error { case schema }

    static func parse(_ source: String) throws -> WidgetDocument {
        guard source.utf8.count <= maximumBytes,
            let data = source.data(using: .utf8),
            let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { throw Invalid.schema }
        try keys(root, ["version", "title", "caption", "items"])
        guard try number(root, "version") == 1,
            let raw = root["items"] as? [[String: Any]], (1...16).contains(raw.count)
        else { throw Invalid.schema }
        let items = try raw.map(item)
        guard Set(items.map(\.id)).count == items.count else { throw Invalid.schema }
        return WidgetDocument(
            title: try optional(root, "title", limit: 160),
            caption: try optional(root, "caption", limit: 500), items: items)
    }

    private static func item(_ d: [String: Any]) throws -> WidgetItem {
        let type = try string(d, "type", limit: 30)
        let id = try string(d, "id", limit: 80)
        let title = try optional(d, "title", limit: 160)
        let common: Set<String> = ["type", "id", "title"]
        let content: WidgetItem.Content
        switch type {
        case "text":
            try keys(d, common.union(["text"]))
            content = .text(try string(d, "text", limit: 2000))
        case "metric":
            try keys(d, common.union(["value", "detail"]))
            content = .metric(
                value: try string(d, "value", limit: 120), detail: try optional(d, "detail", limit: 500))
        case "chart":
            try keys(d, common.union(["points", "style", "unit"]))
            let style = try optional(d, "style", limit: 12) ?? "bar"
            guard ["bar", "line", "area"].contains(style), let rows = d["points"] as? [[String: Any]],
                (1...120).contains(rows.count)
            else { throw Invalid.schema }
            let points = try rows.enumerated().map { index, row in
                try keys(row, ["label", "value"])
                return WidgetDatum(
                    id: String(index), label: try string(row, "label", limit: 80),
                    value: try number(row, "value"))
            }
            guard Set(points.map(\.label)).count == points.count else { throw Invalid.schema }
            content = .chart(points: points, style: style, unit: try optional(d, "unit", limit: 40))
        case "checklist", "choice", "diagram":
            try keys(d, common.union(["options"]))
            guard let rows = d["options"] as? [[String: Any]], (1...20).contains(rows.count) else {
                throw Invalid.schema
            }
            let options = try rows.map { row in
                try keys(row, ["id", "label", "detail"])
                return WidgetOption(
                    id: try string(row, "id", limit: 80), label: try string(row, "label", limit: 160),
                    detail: try optional(row, "detail", limit: 800))
            }
            guard Set(options.map(\.id)).count == options.count else { throw Invalid.schema }
            if type == "checklist" {
                content = .checklist(options)
            } else if type == "choice" {
                content = .choice(options)
            } else {
                content = .diagram(options)
            }
        case "slider":
            try keys(d, common.union(["min", "max", "step", "value", "unit"]))
            let lower = try number(d, "min")
            let upper = try number(d, "max")
            let step = try number(d, "step")
            let value = try number(d, "value")
            guard lower < upper, step > 0, step <= upper - lower,
                (upper - lower) / step <= 10000, (lower...upper).contains(value)
            else { throw Invalid.schema }
            content = .slider(
                min: lower, max: upper, step: step, value: value,
                unit: try optional(d, "unit", limit: 40))
        default: throw Invalid.schema
        }
        return WidgetItem(id: id, title: title, content: content)
    }

    private static func keys(_ object: [String: Any], _ allowed: Set<String>) throws {
        guard Set(object.keys).isSubset(of: allowed) else { throw Invalid.schema }
    }
    private static func string(_ d: [String: Any], _ key: String, limit: Int) throws -> String {
        guard let value = d[key] as? String,
            !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            value.count <= limit
        else { throw Invalid.schema }
        return value
    }
    private static func optional(_ d: [String: Any], _ key: String, limit: Int) throws -> String? {
        guard d[key] != nil else { return nil }
        return try string(d, key, limit: limit)
    }
    private static func number(_ d: [String: Any], _ key: String) throws -> Double {
        guard let value = d[key] as? NSNumber,
            CFGetTypeID(value) != CFBooleanGetTypeID(), value.doubleValue.isFinite,
            abs(value.doubleValue) <= 1e12
        else { throw Invalid.schema }
        return value.doubleValue
    }
}

enum WidgetGuide {
    static let hint = """
        Interactive answers are enabled for this turn. When useful, you may add a native interactive card in a ```max-ui fenced block containing JSON. Ordinary Markdown is always welcome; choose the presentation that serves the user. No code, URLs, actions or data access execute inside cards. Format: {"version":1,"title":"optional","caption":"optional","items":[...]}. Each item needs a unique string id, type, optional title. Types: text {text}; metric {value:string,detail?:string}; chart {points:[{label:string,value:number}],style?:"bar"|"line"|"area",unit?:string}; checklist, choice or diagram {options:[{id:string,label:string,detail?:string}]}; slider {min:number,max:number,step:number,value:number,unit?:string}. Diagram options form an ordered flow; choices reveal details; sliders adjust only their displayed value, without formulas or linked effects. Controls stay local and are not sent back to you. Keep JSON below 32 KiB, 16 items, 120 chart points, 20 options, short labels, finite numbers within ±1e12. Use only the named fields and version 1. Prefer a few thoughtful controls over decoration; never invent data. Explain any assumptions in prose.
        """
}
