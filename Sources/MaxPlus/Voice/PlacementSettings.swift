import SwiftUI

struct PlacementSettings: View {
    @AppStorage(VoicePlacement.Goal.preference) private var goal = VoicePlacement.Goal.automatic
    @Environment(Workspace.self) private var store
    var body: some View {
        SettingsGroup("Live voice on iPhone", note: "The Mac runs the conversation. Low Power Mode and high temperatures keep new work on the Mac. Enable Nano and Phonon on the paired iPhone to share speech processing.") {
            VStack(alignment: .leading, spacing: 10) {
                Picker("Work distribution", selection: $goal) {
                    ForEach(VoicePlacement.Goal.allCases, id: \.self) { item in Text(item.rawValue).tag(item) }
                }
                Label(store.phone.connected ? "iPhone connected" : "Waiting for paired iPhone", systemImage: "iphone")
                    .font(.callout).foregroundStyle(.secondary)
            }.padding(15)
        }
    }
}
