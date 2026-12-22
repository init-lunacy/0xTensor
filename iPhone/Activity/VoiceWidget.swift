import ActivityKit
import SwiftUI
import WidgetKit

private extension ActivityViewContext where Attributes == VoiceAttributes {
    var title: String { isStale ? "Status unavailable" : state.label }
    var detail: String {
        if isStale { return "Open 0xTensor to check" }
        if state.phase == .ended { return "Session closed" }
        return state.muted ? "Mic muted" : "Mic on"
    }
    var ink: Color { isStale ? .secondary : state.ink }
    var glyph: some View {
        Image(systemName: isStale ? "clock" : state.symbol)
            .font(.system(size: 15, weight: .semibold)).foregroundStyle(ink)
            .contentTransition(.symbolEffect(.replace))
            .accessibilityLabel(title + ", " + detail)
    }
}

@main struct TensorWidgets: WidgetBundle {
    var body: some Widget {
        VoiceWidget()
        QuickActions()
    }
}

struct VoiceWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: VoiceAttributes.self) { context in
            HStack(spacing: 14) {
                Bloom(size: 34).foregroundStyle(context.ink)
                VStack(alignment: .leading, spacing: 4) {
                    Text("0xTensor  ·  \(context.detail)").font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(context.title).font(.headline).contentTransition(.opacity)
                        .lineLimit(2).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
                context.glyph.frame(width: 34, height: 34)
                    .background(context.ink.opacity(0.12), in: Circle())
            }
            .padding(16)
            .accessibilityElement(children: .combine)
            .activityBackgroundTint(Color(white: 0.09))
            .activitySystemActionForegroundColor(.white)
            .environment(\.colorScheme, .dark)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 7) {
                        Bloom(size: 20).foregroundStyle(context.ink)
                        Text("0xTensor").font(.subheadline.weight(.semibold))
                    }.padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.detail).font(.caption.weight(.medium))
                        .foregroundStyle(.secondary).padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 10) {
                        context.glyph.accessibilityHidden(true)
                        Text(context.title).font(.headline).contentTransition(.opacity)
                            .lineLimit(2).minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                    }.padding(.horizontal, 6).padding(.vertical, 5)
                }
            } compactLeading: {
                Bloom(size: 18).foregroundStyle(context.ink)
            } compactTrailing: {
                context.glyph
            } minimal: {
                context.glyph
            }
            .keylineTint(context.ink)
        }
    }
}

/// Static shortcuts. Never reads the pairing key, history or connection state.
private struct QuickActions: Widget {
    struct Provider: TimelineProvider {
        struct Entry: TimelineEntry { let date = Date() }
        func placeholder(in context: Context) -> Entry { Entry() }
        func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry()) }
        func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
            completion(Timeline(entries: [Entry()], policy: .never))
        }
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TensorQuickActions", provider: Provider()) { _ in
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Bloom(size: 21).widgetAccentable()
                    Text("0xTensor").font(.subheadline.weight(.semibold))
                }
                Spacer(minLength: 0)
                Button(intent: OpenDraft()) { action("Draft", icon: "mic.fill") }
                Button(intent: ContinueChat()) { action("Continue", icon: "bubble.left.fill") }
            }
            .buttonStyle(.plain)
            .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Quick actions")
        .description("Open a draft or return to a chat after unlocking.")
        .supportedFamilies([.systemSmall])
    }

    private func action(_ title: String, icon: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon).frame(width: 16).widgetAccentable()
            Text(title).lineLimit(1).minimumScaleFactor(0.8)
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
        .background(.primary.opacity(0.08), in: Capsule())
    }
}
