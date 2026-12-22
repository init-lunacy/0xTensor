import AppIntents
import Observation

/// A foreground navigation request only. The app still owns unlock, pairing and editor access.
@MainActor @Observable final class PhoneEntry {
    enum Destination { case draft, resume }
    static let shared = PhoneEntry()
    var pending: Destination?
}

struct OpenDraft: AppIntent {
    static let title: LocalizedStringResource = "Open dictation draft"
    static let description = IntentDescription("Open an editable draft. Tap the microphone to dictate. Nothing is sent automatically.")
    static let openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        PhoneEntry.shared.pending = .draft
        return .result()
    }
}

struct ContinueChat: AppIntent {
    static let title: LocalizedStringResource = "Continue chat"
    static let openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        PhoneEntry.shared.pending = .resume
        return .result()
    }
}
