# Interactive answers

[Documentation](README.md) · [Screenshot gallery](Media/README.md)

Turn on **Settings → Answers → Interactive answers**. In a local chat, try “Plot my weekly km: 12, 16, 14, 20, 22, 19, 25, 24, 32, 28, 34, 38.” The model can choose a chart or reply in ordinary Markdown. Selecting a chart point changes only the local view.

![An interactive chart rendered in a native chat](Media/studio-dark.jpg)

## Widget format

The Markdown code-block renderer recognizes the exact language `max-ui`. While streaming, disabled, invalid, oversized, or unsupported, it displays the usual copyable code panel. Only completed, enabled blocks enter the parser. Parsing runs in a utility task, capped at 32 KiB and cached for the current source. Streaming chunks do not parse widget JSON. No new dependency is required: rendering uses SwiftUI and Apple Charts.

```max-ui
{"version":1,"title":"A clearer view","caption":"Illustrative data","items":[{"id":"summary","type":"metric","title":"This week","value":"12 hours","detail":"An example, not tracked activity."},{"id":"trend","type":"chart","title":"Time by day","style":"bar","unit":"hours","points":[{"label":"Monday","value":3},{"label":"Tuesday","value":5},{"label":"Wednesday","value":4}]},{"id":"next","type":"checklist","title":"Next steps","options":[{"id":"review","label":"Review the plan","detail":"Adjust the plan to your needs."}]},{"id":"approach","type":"choice","title":"Explore an approach","options":[{"id":"small","label":"Start small","detail":"Try one focused session."},{"id":"batch","label":"Batch tasks","detail":"Group similar tasks together."}]}]}
```

The root accepts only `version` (number 1), optional `title` (160 characters), optional `caption` (500), and `items` (1–16). Each item requires a unique string `id` (80), `type`, and optional `title` (160). Additional fields depend on type:

| Type | Fields | Behavior |
| --- | --- | --- |
| `text` | `text`: string, max 2000 | Native plain text |
| `metric` | `value`: string, max 120; optional `detail`: string, max 500 | Large value and supporting context |
| `chart` | `points`: 1–120 `{label,value}`; optional `style`: `bar`, `line`, `area`; optional `unit`: string, max 40 | Native chart with selected value inspection |
| `checklist` | `options`: 1–20 `{id,label,detail?}` | Local checkboxes and progress |
| `choice` | `options`: same | Select an option to reveal its detail |
| `diagram` | `options`: same | Ordered flow with expandable node details |
| `slider` | numeric `min`, `max`, `step`, `value`; optional `unit` | Adjusts its displayed value only |

Option IDs must be unique within a block (80 characters), labels are at most 160, and detail is at most 800. Chart labels are unique, at most 80 characters. All strings must be nonblank. Numeric values must be finite, not booleans, and within ±1e12. Sliders need min < max, positive step no larger than the range, at most 10,000 steps, and an initial value inside the range. Unknown types, properties and versions reject the entire block rather than partially interpreting it.

Controls are ephemeral view state. They never modify the conversation, enter model context, persist selection state, execute scripts/formulas, fetch data, open URLs, read files, or take actions. Cards receive only their fence text, with no Workspace reference. Any future capability requiring effects must define a separate explicit user-intent boundary; it must not extend this value-only schema silently. Export and history retain original Markdown JSON. This renderer deliberately offers bounded native components rather than arbitrary Swift, HTML or JavaScript.

Add new block types by extending `WidgetItem.Content`, the strict parser, native renderer, guidance and schema tests together. Keep parser validation independent of the UI. Standard code panels are the compatibility and failure path.
