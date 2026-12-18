import SwiftUI

/// The public app opens offline. A trusted installation enables chat for this session.
struct RuntimeConnection: View {
    let engine: Engine
    @State private var checking = false
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Offline Studio", systemImage: "desktopcomputer").font(.headline)
            Text("Chat and live tuning need a separate Max Plus installation.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Link("Setup guide ↗", destination: URL(
                string: "https://github.com/init-lunacy/0xTensor/blob/main/Docs/GettingStarted.md"
            )!)
            Button(checking ? "Checking…" : "Connect runtime…") { choose() }
                .disabled(checking)
        }.padding(9)
            .alert("Couldn’t connect", isPresented: Binding(
                get: { failure != nil }, set: { if !$0 { failure = nil } })
            ) { Button("OK") {} } message: { Text(failure ?? "") }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Verify and start"
        panel.message = "Choose your trusted Heretic Max Plus folder. Studio will check the runtime, open the local chat library and start the engine for this session."
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        checking = true
        Task {
            defer { checking = false }
            do { try await engine.connectInstallation(folder) }
            catch { failure = error.localizedDescription }
        }
    }
}
