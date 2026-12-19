import SwiftUI

struct CampaignSetup: View {
    @Environment(Workspace.self) private var store
    @Binding var advanced: Bool
    private var studio: StudioController { store.lab.studio }

    var body: some View {
        @Bindable var controller = studio
        let options = studio.options
        let allowed = StudioHardware.availability(options.source)
        let domain = studio.space
        let count = domain?.count ?? 0
        let active = options.supported.filter { studio.limits.permitEdits || $0.costClass != .build }
        return Group {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(StudioHardware.chip, systemImage: "cpu").fontWeight(.medium)
                    Spacer()
                    Text("\(ProcessInfo.processInfo.physicalMemory >> 30) GiB · \(StudioHardware.power)")
                        .foregroundStyle(.secondary)
                }.font(.callout)
                Divider()
                HStack {
                    metric(count.formatted(), "Active settings")
                    metric("\(min(options.budget,count))", "Pilot budget")
                    metric(
                        options.protectedRun ? "2 × 106" : "8 + 6 + 6",
                        options.protectedRun ? "Final passes" : "Screening")
                }
            }.padding(15).background(
                LinearGradient(
                    colors: [Color.iris.opacity(0.11), .cyan.opacity(0.06)], startPoint: .topLeading,
                    endPoint: .bottomTrailing), in: .rect(cornerRadius: 16))

            SettingsGroup(
                "Starting model",
                note:
                    "Import an MLX folder with a compatible DFlash2 draft, or a single text GGUF. Local copies use additional disk space."
            ) {
                HStack {
                    Picker(
                        "Model",
                        selection: Binding(get: { studio.options.source }, set: { studio.select($0) })
                    ) {
                        ForEach(Weights.allCases.filter { $0.available(store.engine.root) }) { w in
                            Text(w.displayName).tag(StudioSource.installed(w))
                        }
                        if !studio.imports.isEmpty { Divider() }
                        ForEach(studio.imports) { model in
                            Text(StudioSource.imported(model).title).tag(StudioSource.imported(model))
                        }
                    }.labelsHidden().frame(maxWidth: .infinity)
                    Button("Import…", systemImage: "square.and.arrow.down") { studio.importModel(store) }
                }.padding(12)
                if let model = studio.inventory {
                    Text(
                        [
                            model.architecture, model.precision, "\(model.shards) shards",
                            model.visionDeclared ? "Vision declared" : "Text",
                        ].joined(separator: " · ")
                    ).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 12).padding(
                        .bottom, 8)
                }
                SettingDivider()
                HStack(spacing: 8) {
                    ForEach(allowed, id: \.self) { backend in
                        let on = options.backends.contains(backend)
                        Button {
                            var chosen = Set(options.backends)
                            if on { chosen.remove(backend) } else { chosen.insert(backend) }
                            studio.options.backends = StudioBackend.allCases.filter {
                                chosen.contains($0)
                            }
                        } label: {
                            Label(backend.label, systemImage: on ? "checkmark.circle.fill" : "circle")
                                .font(.callout).frame(maxWidth: .infinity).padding(.vertical, 8)
                                .foregroundStyle(on ? Color.iris : Color.secondary)
                                .background(
                                    on ? Color.iris.opacity(0.09) : Color.clear,
                                    in: .rect(cornerRadius: 9))
                        }.buttonStyle(.plain).disabled(on && options.backends.count == 1)
                    }
                    if allowed.isEmpty {
                        Text("No verified backend supports this checkpoint.").foregroundStyle(.orange)
                    }
                }.padding(10)
            }
            if let proposal = options.research {
                SettingsGroup(
                    "Research proposal",
                    note:
                        "The proposal is attached only to this search configuration. Switching models detaches it."
                ) {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(verbatim: proposal.title).fontWeight(.medium)
                            Text("\(proposal.kind.label) · \(proposal.id.prefix(12))").font(.caption)
                                .foregroundStyle(.secondary)
                            if let mix = proposal.recipe { Text(mix.label).font(.caption) }
                        }
                        Spacer()
                        Button("Detach") { studio.options.research = nil }
                    }.padding(12)
                }
            }
            SettingsGroup(
                "Search",
                note:
                    "Each round compares the same questions across profiles. Follow-ups adapt to disagreement, difficulty and time. Set priorities in Optimize."
            ) {
                ExplorationControls(studio: studio)
                SettingDivider()
                Picker("Strategy", selection: $controller.options.method) {
                    ForEach(StudioMethod.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.padding(12).disabled(options.research != nil)
                SettingDivider()
                DisclosureGroup(
                    "Search dimensions · \(active.filter(options.axes.contains).count)",
                    isExpanded: $advanced
                ) {
                    ForEach(active, id: \.self) { axis in
                        Toggle(
                            isOn: Binding(
                                get: { studio.options.axes.contains(axis) },
                                set: { enabled in
                                    studio.options.axes = StudioAxis.allCases.filter {
                                        $0 == axis ? enabled : studio.options.axes.contains($0)
                                    }
                                })
                        ) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(axis.rawValue)
                                Text(
                                    axis == .weights
                                        ? "Original + \(options.choices(axis).count-1) isolated mixed-precision recipes"
                                        : options.choices(axis).joined(separator: " · ")
                                )
                                .font(.caption).foregroundStyle(.secondary)
                            }
                        }.toggleStyle(.switch).controlSize(.small).padding(.vertical, 5)
                    }
                    TextField(
                        "Search seed", value: $controller.options.seed, format: .number.grouping(.never)
                    ).textFieldStyle(.roundedBorder)
                }.padding(12)
            }
            SettingsGroup(
                "Validation",
                note: options.protectedRun
                    ? "Max Plus runs before and after. The starting configuration and finalists run twice with the original 14 and tool scores protected. Applying a result requires confirmation."
                    : "Screening records pilot evidence. It cannot select a replacement."
            ) {
                SettingToggle(
                    "Use compatible experiment history", "externaldrive", $controller.options.useHistory)
                SettingDivider()
                SettingToggle("Protected benchmark", "lock.shield", $controller.options.protectedRun)
                    .disabled(options.research != nil)
                if options.protectedRun {
                    SettingDivider()
                    SettingToggle(
                        "Require \(store.lab.plan.minimumAccuracy)% accuracy", "target",
                        $controller.options.strictFloor)
                }
            }
            if count < 2 {
                Text(
                    options.research != nil && domain == nil
                        ? "Check the enabled dimensions and weight build limits, or detach the proposal."
                        : "Enable at least two compatible configurations to start."
                ).foregroundStyle(.orange)
            }
            Button("Review agent proposal…", systemImage: "doc.badge.plus") { studio.propose() }
        }
    }

    private func metric(_ n: String, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(n).font(.system(size: 19, weight: .semibold, design: .rounded)).monospacedDigit()
                .foregroundStyle(Color.iris)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }
}
