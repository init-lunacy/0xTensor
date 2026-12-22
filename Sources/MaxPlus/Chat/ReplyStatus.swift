import SwiftUI

extension EnvironmentValues {
    @Entry var rebuildingReply = false
}

/// Keep the disclosure, clock and focus in place across tool calls. Only the text
/// inside the clipped slot changes identity. The outer height anchors the first line.
struct ReplyStatus<Clock: View>: View {
    @Environment(\.tensorTheme) private var ui
    let stage: ReplyStage
    @Binding var expanded: Bool
    @ViewBuilder let clock: Clock

    var body: some View {
        Button {
            withAnimation(ui.motion.travel) { expanded.toggle() }
        } label: {
            HStack(spacing: ui.layout.small) {
                ReplyMark(
                    motif: stage.motif, fold: stage.active ? 0 : 1, suspended: expanded && stage.active)
                title.geometryGroup()
                clock.font(ui.type.metricLabel).foregroundStyle(.secondary)
                    .fixedSize().geometryGroup()
                Image(systemName: "chevron.right").font(.caption2.bold())
                    .rotationEffect(.degrees(expanded ? 90 : 0))
            }
            .font(.system(size: ui.type.control, weight: .medium))
            .foregroundStyle(stage.active ? ui.accent : .secondary)
            .padding(.vertical, stage.active ? 3 : ui.layout.tight)
            .padding(.horizontal, ui.layout.gap)
            .background(
                ui.accent.opacity(stage.active ? 0.045 : 0.035),
                in: .rect(cornerRadius: ui.corner(.control))
            )
            .frame(minHeight: 40, alignment: .leading)
            .contentShape(Rectangle())
            .animation(ui.motion.replyFold, value: stage.active)
        }
        .buttonStyle(SoftButton())
        .help(expanded ? "Hide response activity" : "Show response activity")
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")
    }

    private var title: some View {
        ZStack(alignment: .leading) {
            if stage.active {
                Text("Preparing response").hidden().accessibilityHidden(true)
            }
            Text(stage.title)
                .fixedSize(horizontal: !stage.active, vertical: false)
                .id(stage.title)
                .transition(ui.motion.reduced ? .identity : .push(from: .bottom))
                .accessibilityHidden(true)
        }
        .lineLimit(1)
        .mask {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0), .init(color: .black, location: 0.11),
                    .init(color: .black, location: 0.89), .init(color: .clear, location: 1),
                ], startPoint: .top, endPoint: .bottom)
        }
        .animation(ui.motion.replyRoll, value: stage.title)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stage.title)
    }
}

/// The clip must follow the moving dot grid. Applying the final icon frame on
/// the first tick would cut the right half of the outgoing glyph off mid-fold.
private struct ReplyMark: View, Animatable {
    @Environment(\.rebuildingReply) private var retry
    let motif: MatrixMotif
    nonisolated var fold: CGFloat
    let suspended: Bool
    nonisolated var animatableData: CGFloat {
        get { fold }
        set { fold = newValue }
    }

    var body: some View {
        let size = MatrixMark.Scale.inline.bounds
        let width = size.width + (20 - size.width) * fold
        let height = size.height + (20 - size.height) * fold
        MatrixMark(motif, origin: retry ? .interrupted : nil, suspended: suspended)
            .scaleEffect(1 - 0.4 * fold)
            .frame(width: width, height: height)
            .clipped()
            .transaction { $0.animation = nil }
    }
}

/// Animate only the boundary between waiting and output. History renders in place,
/// and the Markdown view keeps its identity through all subsequent token updates.
struct ReplyBody<Details: View, Answer: View>: View {
    @Environment(\.tensorTheme) private var ui
    let activity: ResponseActivity
    @Binding var expanded: Bool
    @ViewBuilder let details: () -> Details
    @ViewBuilder let answer: () -> Answer

    // A reply with no saved activity takes the same slot. Move both surfaces
    // together so old and new text never share a baseline, even for one frame.
    private static var rowTravel: CGFloat { 44 }

    var body: some View {
        VStack(alignment: .leading, spacing: ui.layout.inset) {
            if activity.visible {
                ActivityDisclosure(activity: activity, expanded: $expanded)
                    .transition(
                        ui.motion.reduced
                            ? .identity
                            : .asymmetric(
                                insertion: .identity,
                                removal: .offset(y: -Self.rowTravel).combined(with: .opacity)))
                if expanded {
                    details().transition(ui.motion.slide(from: .top))
                }
            }
            if !activity.turn.answer.isEmpty {
                answer()
                    .transition(
                        ui.motion.reduced
                            ? .identity
                            : .opacity.combined(with: .offset(y: activity.visible ? 4 : Self.rowTravel)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
        .animation(ui.motion.reveal, value: activity.waiting)
    }
}
