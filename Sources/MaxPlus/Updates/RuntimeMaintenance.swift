import SwiftUI

struct RuntimeMaintenance: View {
    @Environment(\.tensorTheme) private var ui
    @Environment(Workspace.self) private var store
    @State private var confirm = false
    @State private var rollback = false
    private var root: URL { store.engine.standalone ? LocalInstallation.root : store.engine.root }
    var body: some View {
        if LocalInstallation.managed(root) && FileManager.default.fileExists(atPath: root.path) {
            let core = root.standardizedFileURL.path == LocalInstallation.core.path
            let backup = LocalInstallation.home.appending(
                path: core ? "Core-v1.rollback" : "Local-v1.rollback")
            VStack(alignment: .leading, spacing: ui.layout.small) {
                Label("Runtime & tools", systemImage: "shippingbox").font(.headline)
                Text(
                    "Restore the engines and browser from this app’s verified release. Models, edits and chats stay in place."
                ).font(.callout).foregroundStyle(.secondary)
                if store.setup.running {
                    ProgressView(store.setup.event?.message ?? "Preparing…")
                } else {
                    HStack {
                        Button("Update or repair…") {
                            rollback = false
                            confirm = true
                        }
                        if FileManager.default.fileExists(atPath: backup.path) {
                            Button("Roll back…") {
                                rollback = true
                                confirm = true
                            }
                        }
                    }.disabled(store.updates.busy || store.locked)
                }
                if let error = store.setup.error { Text(error).foregroundStyle(.orange) }
            }.padding(ui.layout.padding).tensorSurface(.card, fill: ui.mist)
                .alert(
                    rollback ? "Restore previous components?" : "Reinstall runtime and tools?",
                    isPresented: $confirm
                ) {
                    Button("Cancel", role: .cancel) {}
                    Button(rollback ? "Restore" : "Repair") {
                        store.setup.maintain(store, rollback: rollback)
                    }
                } message: {
                    Text(
                        "The engine will stop while files are replaced. Repair may download 156 MB of browser tools. Older components may require the corresponding version of 0xTensor."
                    )
                }
        }
    }
}
