import MarkdownUI
import SwiftUI

struct ModelDetail: View {
    @Environment(\.tensorTheme) private var ui
    let detail: HubDetail
    let discovery: ModelDiscovery
    let canInstall: Bool
    @Binding var compare: [ModelPackage]
    @AppStorage("hub.connected") private var connected = false
    let connect: () -> Void
    let install: (ModelPackage) -> Void
    @State private var expanded = false
    @State private var showAll = false
    private var model: HubModel { detail.model }
    private var homepage: URL { URL(string: "https://huggingface.co/")!.appending(path: model.id) }

    var body: some View {
        let packages = ModelPackage.variants(detail)
        let fits = packages.filter { discovery.fit($0).level == .recommended }
        let best = fits.first { $0.name.uppercased().contains("Q4_K_M") } ?? fits.last
        VStack(alignment: .leading, spacing: ui.layout.section) {
            VStack(alignment: .leading, spacing: 7) {
                Link(
                    String(model.id.split(separator: "/").first ?? ""),
                    destination: homepage.deletingLastPathComponent())
                Text(String(model.id.split(separator: "/").last ?? "")).font(.title.bold())
                    .textSelection(.enabled)
                HStack(spacing: 13) {
                    Label(model.downloads.formatted(), systemImage: "arrow.down.to.line")
                    Label(model.likes.formatted(), systemImage: "heart")
                    if let license = model.tags.first(where: { $0.hasPrefix("license:") }) {
                        Label(String(license.dropFirst(8)), systemImage: "doc.plaintext").lineLimit(1)
                    }
                    Spacer()
                    Link("Publisher ↗", destination: homepage)
                }.font(.callout).foregroundStyle(.secondary)
                if model.gated {
                    HStack {
                        Label("Publisher access required", systemImage: "lock")
                        Spacer()
                        Button(connected ? "Manage read token" : "Connect Hugging Face", action: connect).disabled(!canInstall)
                    }.font(.callout)
                    Text("Review the publisher’s terms before downloading. A token alone may not grant access.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if !detail.card.isEmpty {
                DisclosureGroup("Model card", isExpanded: $expanded) {
                    if expanded {
                        Markdown(String(detail.card.prefix(24000)))
                            .markdownImageProvider(InertImage()).markdownInlineImageProvider(.asset)
                            .environment(
                                \.openURL,
                                OpenURLAction { url in
                                    guard url.scheme == "https", url.host == "huggingface.co",
                                        url.user == nil, url.password == nil, url.port == nil
                                    else { return .discarded }
                                    return .systemAction
                                }
                            )
                            .textSelection(.enabled).padding(.vertical, ui.layout.small)
                        Link("Full model card ↗", destination: homepage)
                    }
                }
            }
            Divider()
            if packages.isEmpty {
                Label("No supported checkpoint in this repository", systemImage: "info.circle").font(
                    .headline)
                Text(
                    "Look for a single GGUF file or a supported MLX checkpoint. Split archives and executable model code are excluded."
                )
                .foregroundStyle(.secondary)
            } else {
                HStack {
                    Text("Local variants").font(.headline)
                    Spacer()
                    Text("Revision " + String((model.revision ?? "").prefix(8))).font(
                        .caption.monospaced()
                    ).foregroundStyle(.secondary)
                }
                let ranked = [best].compactMap { $0 } + packages.filter { $0.id != best?.id }
                let visible = ranked.prefix(showAll ? ranked.count : 8)
                let scale = visible.map { discovery.fit($0).resident }.max() ?? 0
                LazyVStack(spacing: ui.layout.gap) {
                    ForEach(visible) { package in
                        variant(package, suggested: package.id == best?.id, scale: scale)
                    }
                }
                if ranked.count > 8 {
                    Button(showAll ? "Show fewer" : "Show all \(ranked.count) variants") {
                        showAll.toggle()
                    }
                }
            }
        }.animation(ui.motion.reveal, value: expanded)
    }

    private func variant(_ item: ModelPackage, suggested: Bool, scale: Int64) -> some View {
        let fit = discovery.fit(item)
        let selected = compare.contains { $0.id == item.id }
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label(
                    suggested ? "Suggested fit" : fit.level.rawValue,
                    systemImage: fit.fits ? "cpu" : "info.circle"
                )
                .font(.caption.bold()).foregroundStyle(suggested ? ui.accent : Color.secondary)
                Spacer()
                Text(
                    item.format == .gguf
                        ? "llama.cpp  ·  Text"
                        : item.format == .mlx ? "Splash  ·  DFlash2" : "MLX-LM  ·  Text"
                ).font(.caption).foregroundStyle(.secondary)
            }
            Text(item.name).font(.body.weight(.semibold)).lineLimit(2).truncationMode(.middle)
            Text("\(item.bytes.diskLabel) download   ·   ~\(fit.resident.diskLabel) memory").font(
                .callout.monospacedDigit())
            BudgetGauge(bytes: fit.resident, budget: discovery.mac.workingBudget, scale: scale)
            Text(fit.reason).font(.caption).foregroundStyle(.secondary).fixedSize(
                horizontal: false, vertical: true)
            HStack {
                Button(selected ? "Remove comparison" : "Compare") {
                    withAnimation(ui.motion.reveal) {
                        if selected {
                            compare.removeAll { $0.id == item.id }
                        } else {
                            compare.append(item)
                        }
                    }
                }.buttonStyle(.link).disabled(!selected && compare.count >= 2)
                Spacer()
                Button(item.format == .mlx ? "Select draft & install…" : "Install…") { install(item) }
                    .buttonStyle(PrimaryAction()).disabled(!canInstall || !fit.fits || (model.gated && !connected))
            }
        }.padding(15).frame(maxWidth: .infinity, alignment: .leading)
            .background(suggested ? ui.accent.opacity(0.055) : ui.mist, in: .rect(cornerRadius: ui.corner(.card)))
            .overlay(
                RoundedRectangle(cornerRadius: ui.corner(.card)).stroke(
                    suggested ? ui.accent.opacity(0.4) : Color.secondary.opacity(0.13)))
    }
}

struct HubAccount: View {
    @Environment(\.tensorTheme) private var ui
    @AppStorage("hub.connected") private var connected = false
    @Environment(\.dismiss) private var dismiss
    let changed: () -> Void
    @State private var token = ""
    @State private var problem: String?
    var body: some View {
        VStack(alignment: .leading, spacing: ui.layout.inset) {
            Label("Hugging Face", systemImage: "person.crop.circle").font(.headline)
            Text(
                "Public models work without an account. A read token for restricted models stays in macOS Keychain. Searches and requested files go to Hugging Face."
            ).font(.callout)
            SecureField(connected ? "Replacement read token" : "Read token", text: $token)
                .onChange(of: token) { problem = nil }
            HStack {
                Link("Manage tokens ↗", destination: URL(string: "https://huggingface.co/settings/tokens")!)
                Spacer()
                Button(connected ? "Replace in Keychain" : "Save in Keychain") {
                    do {
                        try HubAccess.save(token)
                        connected = true
                        changed()
                        dismiss()
                    } catch { problem = error.localizedDescription }
                }.disabled(token.isEmpty)
            }
            if connected {
                Button("Disconnect and remove token", role: .destructive) {
                    do {
                        try HubAccess.forget()
                        connected = false
                        changed()
                        dismiss()
                    } catch { problem = error.localizedDescription }
                }
            }
            if let problem { Text(problem).foregroundStyle(.orange) }
        }.frame(width: 308).padding(20).onDisappear { token = "" }
    }
}
