import SwiftUI

struct ProfileEditor: View {
    let engine: Engine
    @Binding var profile: Profile
    @Binding var effort: Effort

    var body: some View {
        Form {
            Section(profile.deployment?.source.asset?.family ?? "Swift Qwen4 · 35B-A3B") {
                if profile.discovery != nil || profile.deployment != nil {
                    Text(profile.label)
                    Text(profile.engineLabel).foregroundStyle(.secondary)
                    Button("Return to standard profiles") { profile = Profile() }
                } else {
                    Picker("Weights", selection: $profile.weights) {
                        ForEach(Weights.allCases.filter { !$0.custom || $0.available(engine.root) }) {
                            item in
                            Text(item.displayName).tag(item).disabled(!item.available(engine.root))
                        }
                    }
                    Text(profile.weights.detail).foregroundStyle(.secondary)
                }
            }
            if profile.deployment == nil {
                Section("Splash 1.8.2 · Apple silicon") {
                    Picker("Engine", selection: $profile.runtime) {
                        ForEach(RuntimeChoice.allCases) { Text($0.label).tag($0) }
                    }.pickerStyle(.segmented)
                    Picker("KV cache", selection: $profile.compactKV) {
                        Text("INT8").tag(false)
                        Text("NVFP4").tag(true)
                    }.pickerStyle(.segmented)
                    Picker("Routing", selection: $profile.routing) {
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
                    Picker("Thinking", selection: $effort) {
                        ForEach(Effort.allCases) { Text($0.label).tag($0) }
                    }
                    Text(
                        profile.compactKV
                            ? "NVFP4 compresses the attention cache. Check quality on your workload."
                            : "INT8 is the tested Max Plus default. Both engines use DFlash2 and the Max Plus tools."
                    )
                    .font(.callout).foregroundStyle(.secondary)
                }
            }
            Section {
                LabeledContent(
                    "Context", value: profile.deployment?.backend == .llama ? "8K · Text" : "64K")
                LabeledContent("Engine budget", value: "22 GiB unified memory")
                Button("Choose Max Plus defaults") {
                    profile = Profile()
                    effort = .auto
                }
                if engine.online && !engine.owns {
                    Text("A separate launcher owns the service. Stop it before changing models.")
                        .foregroundStyle(.orange)
                }
            }
        }.formStyle(.grouped)
    }
}

struct WeightEditor: View {
    let engine: Engine
    let lab: OptimizationLab
    @Binding var weight: Weights
    let compare: () -> Void

    var body: some View {
        Form {
            Section("Fused Heretic projections") {
                Label("Swift Imprint + Heretic", systemImage: "square.stack.3d.up").font(.headline)
                Text(
                    "Fit 44 attention and shared-expert projections from the saved BF16 tensors and their importance weights. Other layers stay frozen."
                ).foregroundStyle(.secondary)
            }
            Section("Quantization") {
                Picker(
                    "Precision",
                    selection: Binding(get: { weight.bits }, set: { setWeight($0, weight.group) })
                ) {
                    Text("4-bit").tag(4)
                    Text("8-bit").tag(8)
                }.pickerStyle(.segmented)
                Picker(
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
            Section("Separate checkpoint") {
                LabeledContent(weight.label, value: weight.available(engine.root) ? "Built" : "New")
                if let summary = lab.buildSummary { Text(summary).foregroundStyle(.secondary) }
                Button("Add to comparison") {
                    if !lab.plan.weights.contains(weight) { lab.plan.weights.append(weight) }
                    compare()
                }
            }
        }.formStyle(.grouped)
    }
    private func setWeight(_ bits: Int, _ group: Int) {
        weight = Weights(rawValue: "q\(bits)g\(group)") ?? .q4g32
    }
}
