#if DEBUG
    import SwiftUI

    /// Live specimens use production views and synthetic engine states.
    struct GalleryBloom: View {
        @State private var phase = EngineStatus.State.ready
        @State private var draft = false
        @Environment(\.tensorTheme) private var ui

        private var state: EngineBloomState {
            EngineBloomState(
                EngineStatus(
                    profile: Profile(), phase: phase == .loading ? .loading : .online,
                    stats: .preview(phase), owns: true))
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 28) {
                    WelcomeBloom(size: 196, state: state, textured: !draft)
                        .frame(width: 226, height: 232)
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Ten petals · 36°").font(.title2.weight(.medium))
                        Text("One clockwise curve and an open center. The fold comes into focus on a fresh canvas and fades as you type.")
                            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Picker("Engine", selection: $phase) {
                            Text("Idle").tag(EngineStatus.State.idle)
                            Text("Loading").tag(EngineStatus.State.loading)
                            Text("Ready").tag(EngineStatus.State.ready)
                        }.pickerStyle(.segmented).labelsHidden()
                        Toggle("Draft in progress", isOn: $draft).toggleStyle(.checkbox)
                    }.frame(maxWidth: 316, alignment: .leading)
                }.padding(.horizontal, 22).frame(maxWidth: .infinity, alignment: .leading)
                    .background(InterfaceTheme.canvas, in: .rect(cornerRadius: ui.corner(.card)))
                SettingsGroup("At actual size") {
                    HStack(spacing: 16) {
                        specimen("Chat", "14 pt") { PrecisionMark(size: 14) }
                        specimen("Sidebar", "16 pt") { EngineBloom(state: state, size: 16) }
                        specimen("Menu bar", "18 pt") {
                            StatusBloom(signal: PresenceSignal(
                                state: .idle, activity: nil, engine: phase, locked: false))
                        }
                        specimen("Engine", "42 pt") { EngineBloom(state: state, size: 42) }
                        specimen("About", "104 pt") { PrecisionBloom(size: 104, textured: true) }
                        if let icon = Bundle.main.image(forResource: "Max") {
                            specimen("Dock", "96 pt") {
                                Image(nsImage: icon).resizable().frame(width: 96, height: 96)
                            }
                        }
                    }.padding(.vertical, 10)
                }
                Text("Small marks use wider gaps and solid ink. The menu bar shows measured progress one petal at a time.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }

        private func specimen(_ name: String, _ dimension: String, @ViewBuilder mark: () -> some View)
            -> some View
        {
            VStack(spacing: 4) {
                mark().frame(height: 112)
                Text(name).font(.callout.weight(.medium))
                Text(dimension).font(ui.type.metricLabel).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity)
        }
    }
#endif
