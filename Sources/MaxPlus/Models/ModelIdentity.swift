import SwiftUI

/// One projection for the title bar and Library. Loading a candidate
/// is separate from confirming a reply or applying a profile.
struct ModelIdentity: Equatable {
    let name: String
    let detail: String
    let working: Bool
    let confirmation: Int

    @MainActor init(_ store: Workspace) {
        let status = store.engineStatus
        let catalog = store.catalog
        name = status.model
        if let target = catalog.targetName { detail = target + " · " + catalog.status }
        else { detail = status.state.label + "  ·  " + status.provider }
        working = catalog.switching || status.state.busy
        confirmation = catalog.verifiedSwitches
    }
}

struct ModelIdentityView: View {
    enum Placement { case toolbar, inspector, header }
    @Environment(\.tensorTheme) private var ui
    @Environment(Workspace.self) private var store
    let placement: Placement
    @State private var hovering = false
    private var toolbar: Bool { placement == .toolbar }
    private var diameter: CGFloat {
        placement == .header ? 64 : 45
    }

    var body: some View {
        let model = ModelIdentity(store)
        HStack(spacing: toolbar ? ui.layout.tight : ui.layout.padding) {
            if toolbar {
                PrecisionMark(size: 16, active: model.working)
                    .foregroundStyle(ui.accent)
                    .rotationEffect(.degrees(hovering && !ui.motion.reduced ? 9 : 0))
                    .rotationEffect(.degrees(ui.motion.reduced ? 0 : Double(model.confirmation) * 36))
                    .animation(ui.motion.petalTurn, value: model.confirmation)
            } else if placement == .inspector { mark(model) }
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: model.name)
                    .font(placement == .header ? ui.type.modelTitle : ui.type.controlTitle)
                    .tracking(placement == .header ? -0.45 : -0.12)
                    .lineLimit(toolbar ? 1 : 2).truncationMode(.middle)
                    .contentTransition(.opacity)
                if toolbar && model.working {
                    Text(verbatim: model.detail).font(.system(size: ui.type.shortcut)).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.tail).contentTransition(.opacity)
                } else if !toolbar {
                    HStack(spacing: ui.layout.tight) {
                        if model.working { MatrixMark(.loading, scale: .compact) }
                        else { EngineDot(state: store.engineStatus.state) }
                        Text(verbatim: model.detail).font(ui.type.annotation)
                            .foregroundStyle(.secondary).lineLimit(2).contentTransition(.opacity)
                    }
                }
            }
            if toolbar {
                ControlSymbol("chevron.down", size: ui.type.micro)
                    .foregroundStyle(.secondary)
                    .offset(y: hovering && !ui.motion.reduced ? 1 : 0)
            }
            if placement == .header {
                Spacer(minLength: 8)
                mark(model)
            }
        }
        .padding(.horizontal, toolbar ? 7 : placement == .header ? ui.layout.section : 0)
        .padding(.vertical, placement == .header ? ui.layout.tight : 0)
        .background {
            if placement == .header {
                RoundedRectangle(cornerRadius: ui.corner(.library)).fill(ui.accent.opacity(0.055))
            }
        }
        .onHover { over in withAnimation(ui.motion.petalHover) { hovering = over } }
        .animation(ui.motion.unfold, value: model)
        .accessibilityElement(children: .combine)
        .accessibilityValue(toolbar ? model.detail : "")
        .help(model.name + " · " + model.detail)
    }

    private func mark(_ model: ModelIdentity) -> some View {
        ModelBloom(switching: model.working, confirmation: model.confirmation,
                   ink: ui.accent, reduced: ui.motion.reduced, motion: ui.motion.bloom)
            .frame(width: diameter, height: diameter)
            .rotationEffect(.degrees(hovering && !model.working && !ui.motion.reduced ? 9 : 0))
            .accessibilityHidden(true)
    }
}
