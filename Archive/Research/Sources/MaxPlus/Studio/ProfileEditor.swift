import SwiftUI

struct ProfileEditor: View {
    let engine: Engine
    @Binding var profile: Profile
    @Binding var effort: Effort

    var body: some View {
        SettingsList {
            ModelIdentityView(placement: .header)
            InspectorSection(profile.deployment?.source.asset?.family ?? "Swift Qwen4 · 35B-A3B") {
                if profile.discovery != nil || profile.deployment != nil {
                    Text(profile.label)
                    Text(profile.engineLabel).foregroundStyle(.secondary)
                    Button("Return to standard profiles") { profile = Profile() }
                } else {
                    InspectorPicker("Weights", selection: $profile.weights) {
                        ForEach(Weights.allCases.filter { !$0.custom || $0.available(engine.root) }) {
                            item in
                            Text(item.displayName).tag(item).disabled(!item.available(engine.root))
                        }
                    }
                    Text(profile.weights.detail).foregroundStyle(.secondary)
                }
            }
            if profile.deployment == nil {
                InspectorSection("Splash 1.8.2 · Apple silicon") {
                    InspectorPicker("Engine", selection: $profile.runtime) {
                        ForEach(RuntimeChoice.allCases) { Text($0.label).tag($0) }
                    }.pickerStyle(.segmented)
                    InspectorPicker("KV cache", selection: $profile.compactKV) {
                        Text("INT8").tag(false)
                        Text("NVFP4").tag(true)
                    }.pickerStyle(.segmented)
                    InspectorPicker("Routing", selection: $profile.routing) {
                        ForEach(Routing.allCases) { Text($0.label).tag($0) }
                    }
                    if profile.routing != .standard {
                        Text(
                            profile.routing == .repair
                                ? "Tool repair adapts generated dictionary loops to restricted Python and gives more specific retry guidance."
                                : profile.routing == .finite
                                    ? "Computation uses restricted Python for short, standalone counting and simulation questions in Auto."
                                    : "Apex answers eligible literal calculations and traces with the restricted local tools. Greedy also uses temperature zero."
                        ).font(.caption).foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("Thinking")
                        Spacer()
                        EffortControl(selection: $effort, staged: true)
                    }
                    Text(
                        profile.compactKV
                            ? "NVFP4 compresses the attention cache. Check quality on your workload."
                            : "INT8 is the tested Max Plus default. Both engines use DFlash2 and the Max Plus tools."
                    )
                    .font(.callout).foregroundStyle(.secondary)
                }
            }
            InspectorSection("Runtime") {
                let active = engine.profile == profile ? engine.status : nil
                if let context = active?.context {
                    LabeledContent("Context", value: context)
                } else {
                    LabeledContent("Context limit", value: profile.contextLimit)
                }
                if let budget = active?.budget { LabeledContent("Engine budget", value: budget) }
                Button("Choose Max Plus defaults") {
                    profile = Profile()
                    effort = .auto
                }
                if engine.online && !engine.owns {
                    Text("A separate launcher owns the service. Stop it before changing models.")
                        .foregroundStyle(.orange)
                }
            }
        }
    }
}

struct WeightEditor: View {
    let engine: Engine
    let lab: OptimizationLab
    @Binding var weight: Weights
    let compare: () -> Void

    var body: some View {
        SettingsList {
            ModelIdentityView(placement: .header)
            InspectorSection("Fused Heretic projections") {
                Label("Swift Imprint + Heretic", systemImage: "square.stack.3d.up").font(.headline)
                Text(
                    "Fit 44 attention and shared-expert projections from the saved BF16 tensors and their importance weights. Other layers stay frozen."
                ).foregroundStyle(.secondary)
            }
            InspectorSection("Quantization") {
                InspectorPicker(
                    "Precision",
                    selection: Binding(get: { weight.bits }, set: { setWeight($0, weight.group) })
                ) {
                    Text("4-bit").tag(4)
                    Text("8-bit").tag(8)
                }.pickerStyle(.segmented)
                InspectorPicker(
                    "Group size",
                    selection: Binding(get: { weight.group }, set: { setWeight(weight.bits, $0) })
                ) {
                    Text("32").tag(32)
                    Text("64").tag(64)
                }.pickerStyle(.segmented)
                Text(
                    "Smaller groups use more scale values. A better tensor fit does not guarantee a better answer."
                ).font(.callout).foregroundStyle(.secondary)
            }
            InspectorSection("Separate checkpoint") {
                LabeledContent(weight.label, value: weight.available(engine.root) ? "Built" : "New")
                if let summary = lab.buildSummary { Text(summary).foregroundStyle(.secondary) }
                Button("Add to comparison") {
                    if !lab.plan.weights.contains(weight) { lab.plan.weights.append(weight) }
                    compare()
                }
            }
        }
    }
    private func setWeight(_ bits: Int, _ group: Int) {
        weight = Weights(rawValue: "q\(bits)g\(group)") ?? .q4g32
    }
}
