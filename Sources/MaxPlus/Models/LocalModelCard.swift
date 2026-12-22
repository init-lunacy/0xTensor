import SwiftUI

struct BudgetGauge: View {
    @Environment(\.tensorTheme) private var ui
    let bytes: Int64
    let budget: Int64
    var scale: Int64 = 0

    var body: some View {
        if budget > 0 {
            let fits = bytes <= budget
            let gap = fits ? budget - bytes : bytes - budget
            let label = gap.diskLabel + (fits ? " headroom" : " over budget")
            HStack(spacing: 10) {
                let ceiling = CGFloat(max(budget, bytes, scale))
                GeometryReader { geometry in
                    let width = geometry.size.width
                    ZStack(alignment: .leading) {
                        Capsule().fill(.quaternary).frame(height: 5)
                        Capsule().fill(fits ? ui.accent : .orange)
                            .frame(width: width * CGFloat(bytes) / ceiling, height: 5)
                        if budget < max(bytes, scale) {
                            Capsule().fill(.primary).frame(width: 2, height: 11)
                                .padding(.leading, max(0, width * CGFloat(budget) / ceiling - 1))
                        }
                    }.frame(maxHeight: .infinity)
                }.frame(minWidth: 48).frame(height: 12)
                Text(label).font(.caption.monospacedDigit()).foregroundStyle(.secondary).fixedSize()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Estimated memory \(bytes.diskLabel) of \(budget.diskLabel), \(label)")
            .help("Estimate only. Context length and other workloads affect actual use.")
        }
    }
}

/// Inventory is read once per visible import. Only a local check or a current
/// engine snapshot can supply measured numbers.
struct LocalModelCard<Actions: View>: View {
    @Environment(\.tensorTheme) private var ui
    @State private var verifiedEngine: StudioBackend?
    let source: StudioSource
    let name: String
    let receipt: ModelReceipt?
    let mac: MacCapacity
    let root: URL
    let status: EngineStatus?
    @ViewBuilder let actions: (EngineChoice?) -> Actions
    @State private var requested: StudioBackend?
    @State private var inventory: ModelInventory?
    @State private var checked = false
    @State private var expanded = false

    var body: some View {
        let available = StudioHardware.availability(source)
        let verified = verifiedEngine.flatMap { available.contains($0) ? $0 : nil }
        let current = status.map { $0.profile.deployment?.backend ?? ($0.profile.runtime == .stock ? .stock : .tuned) }
        let choice = try? EngineChoice.resolve(source, available: available, requested: requested ?? current, verified: verified)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                if let status {
                    EngineBloom(state: EngineBloomState(status), size: 26)
                } else {
                    Image(systemName: "shippingbox").font(.title2).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(name).font(ui.type.controlTitle).lineLimit(2).truncationMode(.middle)
                        .textSelection(.enabled).help(name)
                    Text(receipt?.package.name ?? source.asset?.family ?? source.weights.detail)
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                actions(receipt != nil && !checked ? nil : choice)
            }
            enginePicker(available, choice: choice, current: current)
            if let inventory {
                LazyVGrid(columns: [.init(.adaptive(minimum: 128), spacing: 16, alignment: .leading)],
                          alignment: .leading, spacing: 10) {
                    fact("Architecture", inventory.architecture)
                    fact("Precision", inventory.precision)
                    fact("Inputs", inputs(inventory))
                    fact("Weights", Int64(clamping: inventory.weightBytes).diskLabel)
                }
                let estimate = ModelFit.estimatedMemory(bytes: Int64(clamping: inventory.weightBytes),
                                                       splash: choice.map { !$0.textOnly } ?? (source.asset?.splash ?? true))
                HStack {
                    Text("~\(estimate.diskLabel) memory").font(.caption.monospacedDigit())
                    BudgetGauge(bytes: estimate, budget: mac.workingBudget)
                }
            } else if checked {
                Label("Inventory unavailable. Test the model before relying on it.", systemImage: "info.circle")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Divider()
            DisclosureGroup(isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: 6) {
                    if let inventory {
                        Text("\(inventory.shards) weight files")
                        if let layers = inventory.layers { Text("\(layers) layers") }
                        if let experts = inventory.experts { Text("\(experts) experts") }
                    }
                    if let choice {
                        Text("\(current == choice.backend ? "Running" : choice.reason) · \(choice.backend.label)")
                        Text("Switching requires a verified local reply. The current model stays selected until the test succeeds.")
                    }
                    if let date = receipt?.checked, let verified {
                        Text("Text reply · \(verified.label)")
                        Text("Reply verified \(date.formatted(date: .abbreviated, time: .shortened))")
                        if let peak = receipt?.peakBytes { Text("Test peak · " + peak.diskLabel) }
                        if let rate = receipt?.tokensPerSecond { Text(String(format: "Last test · %.1f tok/s", rate)) }
                    } else {
                        Text("No matching test for this runtime.")
                    }
                }.padding(.top, 6).foregroundStyle(.secondary)
            } label: {
                HStack {
                    Text("Configuration and checks")
                    Spacer()
                    Text(evidence(verified)).monospacedDigit().foregroundStyle(.secondary)
                }
            }.font(.callout)
        }
        .padding(ui.layout.section).tensorSurface(.library, fill: InterfaceTheme.surface,
                                    border: status == nil ? ui.border : ui.accent.opacity(0.38))
        .task(id: receipt?.checked) {
            let source = source, root = root, receipt = receipt
            checked = false
            verifiedEngine = nil
            let (details, matched) = await Task.detached(priority: .utility) {
                (try? StudioHardware.describe(source, root: root), receipt?.verifiedEngine(for: source, root: root))
            }.value
            guard !Task.isCancelled else { return }
            verifiedEngine = matched
            inventory = details
            checked = true
        }
    }

    private func enginePicker(_ available: [StudioBackend], choice: EngineChoice?, current: StudioBackend?) -> some View {
        HStack(spacing: 8) {
            Text("Engine").foregroundStyle(.secondary)
            if available.count > 1 || requested != nil {
                Picker("Engine", selection: $requested) {
                    Text("Automatic").tag(StudioBackend?.none)
                    Divider()
                    ForEach(available, id: \.self) { engine in
                        Text(engine.label).tag(Optional(engine))
                    }
                }.labelsHidden().fixedSize().controlSize(.small)
            }
            if let choice {
                if requested == nil { Text(choice.backend.label).fontWeight(.medium) }
                if let current, current != choice.backend {
                    Text("Running on " + current.label).foregroundStyle(.secondary)
                } else if current == nil && available.count > 1 && requested == nil {
                    Text(choice.reason).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Text(current == choice.backend ? status?.context ?? choice.limits : choice.limits)
                    .foregroundStyle(.secondary)
            } else {
                Text(EngineChoice.unavailable(source)).foregroundStyle(.secondary)
            }
        }.font(.callout)
            .animation(ui.motion.reveal, value: requested)
    }

    private func evidence(_ verified: StudioBackend?) -> String {
        if let decode = status?.decode { return "Last decode · " + decode }
        if let receipt, verified != nil {
            if let speed = receipt.tokensPerSecond { return String(format: "Test · %.1f tok/s", speed) }
            return "Reply verified"
        }
        return "Details"
    }

    private func inputs(_ inventory: ModelInventory) -> String {
        if let status { return status.profile.allowsMedia ? "Text + media" : "Text" }
        if let asset = source.asset, asset.gguf || asset.nativeMLX { return "Text" }
        return inventory.visionDeclared ? "Vision declared" : "Text"
    }

    private func fact(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle).help(value)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
