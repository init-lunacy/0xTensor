import Foundation
import Observation

/// A local policy for the single paired device. Persist preferences only.
@MainActor @Observable final class PhonePermissions {
    enum Scope: String, Codable, CaseIterable {
        case current = "Active model only"
        case selected = "Selected models"
        case installed = "All installed models"
    }

    struct Access: Codable, Equatable {
        var send = true
        var effort = true
        var cards = true
        var dictation = true
        // Missing on earlier pairings. The master mic and send switches still win.
        private var remoteSpeech: Bool?
        var macSpeech: Bool {
            get { remoteSpeech ?? true }
            set { remoteSpeech = newValue }
        }
        var permitsSpeech: Bool { send && dictation && macSpeech }
        var handoff = true
        private var allowCamera, allowDocuments, allowAssistance: Bool?
        var camera: Bool {
            get { allowCamera ?? false }
            set { allowCamera = newValue }
        }
        var documents: Bool {
            get { allowDocuments ?? false }
            set { allowDocuments = newValue }
        }
        var assistance: Bool {
            get { allowAssistance ?? true }
            set { allowAssistance = newValue }
        }
        var scope = Scope.selected
        var selected: Set<String> = [Weights.focus.rawValue]

        func permits(_ id: String, active: String) -> Bool {
            switch scope {
            case .current: id == active
            case .selected: selected.contains(id)
            case .installed: true
            }
        }

        static var restricted: Self {
            var value = Self()
            value.send = false
            value.effort = false
            value.cards = false
            value.dictation = false
            value.macSpeech = false
            value.handoff = false
            value.assistance = false
            value.selected = []
            return value
        }
    }

    private let defaults: UserDefaults
    private static let key = "phone.permissions.v1"
    @ObservationIgnored var speechRevoked: (() -> Void)?
    private(set) var accessRevision = 0
    var access: Access {
        didSet {
            accessRevision += 1
            defaults.set(try? JSONEncoder().encode(access), forKey: Self.key)
            if !access.permitsSpeech { speechRevoked?() }
        }
    }
    var automatic: Bool {
        didSet { defaults.set(automatic, forKey: "phone.automatic") }
    }
    var paused: Bool {
        didSet { defaults.set(paused, forKey: "phone.paused") }
    }
    private(set) var inventory: [StudioSource] = []

    init(defaults: UserDefaults) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key) {
            access = (try? JSONDecoder().decode(Access.self, from: data)) ?? .restricted
        } else { access = Access() }
        automatic = defaults.object(forKey: "phone.automatic") as? Bool ?? true
        paused = defaults.bool(forKey: "phone.paused")
    }

    /// Recheck the captured authority immediately before a phone model switch takes effect.
    func authorizeModelSwitch(to model: String, active: String, revision: Int,
                              peer: PhoneLink, authorizedPeer: PhoneLink?) throws {
        guard authorizedPeer === peer, revision == accessRevision, access.send,
              access.scope != .current, access.permits(model, active: active) else {
            throw AppFailure("The phone session or model permission changed.")
        }
    }

    func resetAccess() { access = Access() }
    var shouldResume: Bool { automatic && !paused }

    func refresh(_ store: Workspace) {
        let builtins = [Weights.focus, .imprint].filter { $0.available(store.engine.root) }
        inventory = builtins.map(StudioSource.installed) + store.catalog.imports.compactMap { asset in
            let source = StudioSource.imported(asset)
            return source.valid && !StudioHardware.availability(source).isEmpty ? source : nil
        }
    }

    func descriptor(_ source: StudioSource, in store: Workspace) -> PhoneModel {
        let name = source.asset == nil ? source.weights.displayName :
            store.catalog.receipts.first(where: { $0.id == source.id })?.package.model.id ?? source.title
        return PhoneModel(id: source.id, name: String(name.prefix(140)))
    }
}

extension Workspace {
    var phoneModelID: String {
        let profile = catalog.previousProfile ?? engine.profile
        if profile.discovery != nil { return StudioFiles.digest(Data(profile.key.utf8)) }
        return profile.deployment?.source.id ?? profile.weights.rawValue
    }

    var phoneSpeech: PhoneSpeechRoute? {
        let plan = voice.transcription.plan
        guard ready, !locked, phone.settings.access.permitsSpeech, plan.backend != nil,
              plan.kind != .nano || NanoProvider.installed else { return nil }
        return PhoneSpeechRoute(id: plan.identifier, name: plan.kind.rawValue, localAPI: plan.kind == .local)
    }

    var phoneControls: PhoneControls {
        let settings = phone.settings
        let access = settings.access
        let id = phoneModelID
        let allowed = access.permits(id, active: id)
        let current = allowed ? PhoneModel(id: id, name: String(engineStatus.model.prefix(140))) : nil
        let choices = settings.inventory.filter { access.permits($0.id, active: id) }
            .map { settings.descriptor($0, in: self) }
        return PhoneControls(
            current: current, models: choices,
            canSend: access.send && allowed && readyForModel,
            canSwitch: access.send && access.scope != .current && readyForModel && !busy &&
                engine.owns && canChangeEngine && engine.stats?.active_requests?.isEmpty == true,
            effort: access.effort, cards: access.cards, dictation: access.send && access.dictation,
            handoff: access.handoff, switching: catalog.switching,
            problem: phone.modelProblem, speech: phoneSpeech,
            liveVoice: readyForModel && allowed && phoneSpeech != nil &&
                voice.transcription.kind == .nano && CPUVoice.available, receipts: true,
            draftHandoff: access.handoff, microphone: access.handoff && access.dictation && access.send ? microphoneTicket : nil,
            camera: access.handoff && access.camera && engine.profile.allowsMedia,
            documents: access.handoff && access.documents, assistance: access.assistance,
            nanoPlacement: voice.transcription.kind == .nano && phoneSpeech != nil ? VoicePlacement.Goal.selected.rawValue : nil,
            macWarning: engine.stats?.memory_pressure == "warning")
    }

    func requestPhoneModel(_ id: String) -> PhoneResponse {
        let state = phoneControls
        guard id != phoneModelID, state.canSwitch, state.models.contains(where: { $0.id == id }),
              let source = phone.settings.inventory.first(where: { $0.id == id }) else {
            return .issue("This model is restricted or the Mac is busy.")
        }
        phone.modelProblem = nil
        guard let peer = phone.authorizedLink, catalog.testAndUse(source, in: self, peer: peer) else {
            return .issue("The Mac is busy or the phone session changed. Try again.")
        }
        return .controls(phoneControls)
    }
}
