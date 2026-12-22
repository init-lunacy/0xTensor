import SwiftUI

/// Offer a destination, leaving the Mac's draft, focus and current selection alone.
struct PhoneHandoffBar: View {
    @Environment(Workspace.self) private var store
    @Environment(\.tensorTheme) private var ui
    private var arrival: AnyTransition {
        ui.motion.reduced ? .identity : .asymmetric(
            insertion: .opacity.combined(with: .offset(y: -5)), removal: .opacity)
    }

    var body: some View {
        content
            .animation(ui.motion.travel, value: store.incomingDraft?.id)
            .animation(ui.motion.travel, value: store.microphoneTicket)
            .animation(ui.motion.travel, value: store.phoneOffer)
    }

    @ViewBuilder private var content: some View {
        if let item = store.incomingDraft {
            HStack(spacing: 10) {
                Label(item.jpeg == nil ? "Draft from iPhone" : "Image from iPhone", systemImage: "iphone")
                Text(verbatim: item.text).foregroundStyle(.secondary).lineLimit(1).privacySensitive()
                Spacer()
                Button("Append to draft") { store.acceptDraft() }
                Glyph("xmark", "Dismiss draft", size: 11) { store.incomingDraft = nil }
            }.font(.callout).padding(.horizontal, 16).padding(.vertical, 8).background(ui.mist)
                .transition(arrival)
        } else if store.microphoneTicket != nil {
            HStack {
                Label("Tap Dictate on your iPhone", systemImage: "iphone")
                Spacer()
                Button("Cancel") { store.microphoneTicket = nil }
            }.font(.callout).padding(.horizontal, 16).padding(.vertical, 8).background(ui.mist)
                .transition(arrival)
        } else if let id = store.phoneOffer, id != store.temporaryID,
           let chat = store.library.chats.first(where: { $0.id == id }) {
            HStack(spacing: 10) {
                Image(systemName: "iphone.gen3").foregroundStyle(ui.accent)
                Text("From iPhone").foregroundStyle(.secondary)
                Text(verbatim: chat.title).fontWeight(.medium).lineLimit(1)
                Spacer()
                Button(store.selection == id ? "Already open" : "Continue") {
                    store.select(id)
                }.disabled(!store.acceptsCommands || store.selection == id)
                Glyph("xmark", "Dismiss handoff", size: 11) { store.phoneOffer = nil }
            }.font(.callout).padding(.horizontal, 16).padding(.vertical, 8)
                .background(ui.mist)
                .transition(arrival)
        }
    }
}
