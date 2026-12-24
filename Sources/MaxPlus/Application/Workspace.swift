import CryptoKit
import LocalAuthentication
import OSLog
import SwiftUI
import UniformTypeIdentifiers

struct Draft {
    var text = ""
    var uploads: [Upload] = []
    var ready: Bool { !uploads.isEmpty || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

enum Panel: Identifiable {
    case memory, status, models
    var id: Self { self }
}

@MainActor @Observable final class Workspace {
    let engine = Engine()
    let live = LiveHost()
    var settingsPage = SettingsPage.general
    let phone: PhoneHost
    private(set) var phoneTurn: UUID?
    var phoneOffer: UUID?
    var incomingDraft: PhoneTransfer?
    var microphoneTicket: UUID?
    var microphoneDestination: UUID?
    var acceptsCommands: Bool { ready && !locked && !closing && !importing && !changingEngine && recoveryIssue == nil }
    private(set) var recoveryIssue: String?
    func selectionRecovered() {
        if banner == recoveryIssue { banner = nil }
        recoveryIssue = nil
    }
    func requireRecovery(_ error: Error) {
        recoveryIssue = "Could not restore the selected model. " + error.localizedDescription
        banner = recoveryIssue
    }
    func noteInterruptedSwitch() {
        if (try? selections.load().pending == nil) != true {
            recoveryIssue = "Restore the interrupted selection or choose another installed model."
        }
    }
    var changingEngine: Bool { starting || stopping }
    private var stopping = false
    let setup = LocalSetup()
    let presence = PresenceCenter()
    let updates = Updates()
    let catalog: ModelCatalog
    var expandedActivity: Set<UUID> = []
    @ObservationIgnored private var lastCheckpoint = ContinuousClock.now
    let voice: VoiceCenter
    let selections: SelectionStore
    private(set) var closing = false
    let vault: Vault
    var library = Library()
    /// The sidebar only needs a snapshot at a library change, not each stream fragment.
    private(set) var historyRevision = 0
    var selection: UUID? {
        didSet { if oldValue != selection { engine.clearPrefix() } }
    }
    var panel: Panel?
    var search = ""
    var focusSearch = false
    var banner: String?
    var loadIssue: String?
    var notice: String?
    var ready = false
    var discardTemporary = false
    private var starting = false
    var locked = UserDefaults.standard.bool(forKey: "autoLock")
    var importing = false
    var mode = ChatMode.local
    var effort = Effort.auto
    var temporaryID: UUID?
    var focusTicket = 0
    var renaming: UUID?
    var pendingDelete: UUID?
    var link: URL?
    var preview: Upload?
    private(set) var running: UUID?
    private(set) var retrying: UUID?
    private var drafts: [UUID: Draft] = [:]
    private var unassigned = Draft()
    @ObservationIgnored var transient: [UUID: Data] = [:]
    @ObservationIgnored private var stream: Task<Void, Never>?
    @ObservationIgnored private(set) var write: Task<Bool, Never>?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored let pendingSaves = DispatchGroup()
    init(vault: Vault = Vault(), selections: SelectionStore = SelectionStore(), phone: PhoneHost = PhoneHost(),
         voice: VoiceCenter = VoiceCenter(), catalog: ModelCatalog = ModelCatalog()) {
        self.catalog = catalog
        self.voice = voice
        self.phone = phone
        self.vault = vault
        self.selections = selections
    }
    var draft: Draft {
        get {
            if let id = selection { return drafts[id] ?? Draft() }
            return unassigned
        }
        set { if let id = selection { drafts[id] = newValue } else { unassigned = newValue } }
    }
    var defaultEffort: Effort {
        get { selections.selection.effort }
        set {
            guard !closing, !catalog.switching, !changingEngine, recoveryIssue == nil else { return }
            do {
                try selections.saveEffort(newValue)
            } catch { banner = error.localizedDescription }
        }
    }
    var current: ThreadRecord? { library.chats.first { $0.id == selection } }
    var temporary: Bool { temporaryID != nil && selection == temporaryID }
    var busy: Bool { running != nil }
    var saved: [ThreadRecord] { library.chats.filter { $0.id != temporaryID } }
    var readyForModel: Bool {
        acceptsCommands && engine.online && !catalog.switching && !setup.running
    }
    var canSend: Bool { readyForModel && !busy && draft.ready }
    func loadHistory(_ snapshot: Library) {
        library = snapshot
        historyRevision += 1
    }

    // MARK: - Session

    func beginClosing() { closing = true }

    func start() async {
        guard !engine.standalone, !locked, !closing, !starting, !stopping, !catalog.switching, !ready else { return }
        starting = true
        defer { starting = false }
        loadIssue = nil
        do {
            let snapshot = try await vault.load()
            guard !locked else { return }
            loadHistory(snapshot)
            ready = true
        } catch {
            Logger(subsystem: "local.heretic.MaxPlus", category: "Library").error("Could not open native library")
            loadIssue = error.localizedDescription
            return
        }
        guard !locked, !catalog.switching else { return }
        await startSelectedEngine()
    }

    var verifiedSwitch: VerifiedSelectionSwitch {
        VerifiedSelectionSwitch(selections: selections) { [engine] selection in
            if engine.verifying { try engine.publishCandidate(selection.profile) }
        }
    }

    private func startSelectedEngine() async {
        do {
            let record = try selections.load()
            if let pending = record.pending {
                try await verifiedSwitch.recover { selection, online in
                    try await self.restoreEngine(selection, online: online, privately: true)
                }
                guard try selections.load().current == pending.previous else {
                    throw AppFailure("Model selection changed during recovery.")
                }
                // Restoration already honored the saved online/offline state.
            } else {
                guard !locked, !Task.isCancelled, !closing else { return }
                effort = record.current.effort
                guard !engine.online || engine.profile == record.current.profile else {
                    throw AppFailure("The running model differs from the saved selection. Disconnect before retrying.")
                }
                if !engine.online {
                    let path = engine.root
                    try await Task.detached { try record.current.profile.verifyModel(at: path, thorough: true) }.value
                    guard try selections.load() == record else { throw AppFailure("The saved selection changed. Retry startup.") }
                    guard !locked, !Task.isCancelled, !closing else { return }
                    engine.start(record.current.profile)
                }
            }
            selectionRecovered()
        } catch {
            requireRecovery(error)
        }
    }

    var canChangeEngine: Bool {
        !locked && !closing && !changingEngine && !busy && !importing
            && !catalog.busy && !setup.running && !engine.loading && !live.active
            && !voice.active && !voice.transcription.running
    }

    var hasPendingSave: Bool {
        pendingSaves.wait(timeout: .now()) != .success
    }

    func connectEngine() async {
        guard ready, canChangeEngine, !engine.online, !engine.standalone else { return }
        starting = true
        await startSelectedEngine()
        starting = false
        phone.resume(self)
    }

    func disconnectEngine(started: Date) async throws {
        guard ready, canChangeEngine, !hasPendingSave, engine.online, started == engine.started else {
            throw AppFailure("Finish the active work before disconnecting.")
        }
        stopping = true
        defer { stopping = false }
        if engine.owns { try await engine.drain() }
        else { engine.stop() } // Only detach from a foreign launcher.
    }

    func restoreEngine(_ selection: ModelSelection, online: Bool, privately: Bool = false) async throws {
        try await engine.rejectCandidate()
        // A busy router can refuse to drain. Never restart that unchanged service.
        if online, engine.online, engine.owns, engine.profile == selection.profile {
            effort = selection.effort
            return
        }
        let root = engine.root
        try await Task.detached { try selection.profile.verifyModel(at: root, thorough: true) }.value
        if engine.loading {
            engine.stop()
            try await engine.drain()
        }
        guard !locked, !closing else {
            if engine.owns { try await engine.drain() }
            throw AppFailure("Unlock 0xTensor and retry restoring the previous selection.")
        }
        if online {
            try await engine.activate(selection.profile, candidate: privately)
            guard engine.online, engine.profile == selection.profile, engine.owns else {
                throw AppFailure("Could not confirm ownership of the restored engine.")
            }
        } else if engine.owns {
            try await engine.drain()
        } else if engine.online {
            throw AppFailure("Another launcher owns the engine. Stop it before restoring the offline selection.")
        }
        effort = selection.effort
    }

    func toast(_ text: String) {
        toastTask?.cancel()
        notice = text
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { notice = nil }
        }
    }
    // MARK: - Conversations

    func select(_ id: UUID?) {
        guard !importing else { return }
        if phoneOffer == id { phoneOffer = nil }
        selection = id
        banner = nil
        mode = .local
        effort = defaultEffort
        focusTicket += 1
    }
    func newChat() {
        select(nil)
        search = ""
    }
    func requestTemporary() {
        guard acceptsCommands, !busy else { return }
        if temporary { discardTemporary = true } else { toggleTemporary() }
    }
    func toggleTemporary() {
        guard !locked, !busy, !importing else { return }
        if let tmp = temporaryID {
            if !temporary {
                select(tmp)
                return
            }
            library.chats.removeAll { $0.id == tmp }
            drafts[tmp] = nil
            temporaryID = nil
            transient.removeAll()
            select(nil)
        } else {
            let tmp = ThreadRecord(title: "Temporary chat")
            temporaryID = tmp.id
            library.chats.insert(tmp, at: 0)
            select(tmp.id)
        }
    }
    func rename(_ id: UUID, title: String) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let i = index(id) else { return }
        library.chats[i].title = String(clean.prefix(120))
        persist()
    }
    func pin(_ id: UUID) {
        guard let i = index(id) else { return }
        if !library.chats[i].pinned {
            movePin(id)
            return
        }
        library.chats[i].pinned = false
        library.chats[i].pinOrder = nil
        persist()
    }
    func remove(_ id: UUID) {
        guard running != id, !importing else { return }
        library.chats.removeAll { $0.id == id }
        drafts[id] = nil
        if id == selection { select(nil) }
        persist()
    }
    func clearChats() {
        guard !locked, !busy, !importing else { return }
        library.chats.removeAll()
        expandedActivity.removeAll()
        drafts.removeAll()
        unassigned = Draft()
        temporaryID = nil
        transient.removeAll()
        select(nil)
        persist()
    }
    func updateNotes(_ notes: [String]) {
        guard notes.count <= 32, notes.allSatisfy({ !$0.isEmpty && $0.count <= 400 }) else { return }
        engine.clearPrefix()
        library.notes = notes
        persist()
    }
    // MARK: - Ordered vault writes

    func persist(adding: [Upload] = []) {
        guard ready else { return }
        historyRevision += 1
        var snapshot = library
        snapshot.chats = saved
        let previous = write
        pendingSaves.enter()
        write = Task.detached(priority: .userInitiated) { [weak self, vault, pendingSaves, snapshot] in
            defer { pendingSaves.leave() }
            _ = await previous?.value
            do { try await vault.save(snapshot, adding: adding); return true } catch {
                let message = error.localizedDescription
                Task { @MainActor [weak self] in self?.banner = "Could not save this change. " + message
                }
                return false
            }
        }
    }
    func flush() async { _ = await write?.value }
    private func index(_ id: UUID) -> Int? { library.chats.firstIndex { $0.id == id } }

    // MARK: - Turn lifecycle

    func send() {
        guard canSend else { return }
        if !engine.profile.allowsMedia && (!draft.uploads.isEmpty || current?.turns.contains(where: { !$0.attachments.isEmpty }) == true) {
            banner = "This model supports text. Start a text chat or switch to a vision model."
            return
        }
        if engine.profile.nativeTextOnly && mode != .local {
            banner = "This model supports local text only."
            return
        }
        voice.stop()
        let input = draft
        let q = input.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let id: UUID
        if let selection {
            id = selection
        } else {
            var thread = ThreadRecord()
            thread.title = String(q.replacingOccurrences(of: "\n", with: " ").prefix(58))
            if thread.title.isEmpty { thread.title = input.uploads.first?.file.name ?? "Attachment" }
            library.chats.insert(thread, at: 0)
            id = thread.id
        }
        draft = Draft()
        selection = id
        let turn = Turn(question: q, attachments: input.uploads.map(\.file), mode: mode, effort: effort)
        begin(id, turn: turn, uploads: input.uploads)
    }
    func retry(_ turn: Turn) {
        guard acceptsCommands, !setup.running, !catalog.switching, let id = selection, let i = index(id), !busy,
            engine.online,
            library.chats[i].turns.last?.id == turn.id
        else { return }
        engine.clearPrefix()
        // Preserve an accepted reply and its sources when retrying a completed chat.
        var destination = id
        if (turn.state == .complete || !turn.answer.isEmpty) && !temporary {
            let branch = ThreadRecord(
                title: "Retry · " + library.chats[i].title,
                turns: Array(library.chats[i].turns.dropLast()))
            library.chats.insert(branch, at: 0)
            destination = branch.id
            selection = destination
        } else {
            library.chats[i].turns.removeLast()
        }
        let next = Turn(question: turn.question, attachments: turn.attachments, mode: mode, effort: effort)
        retrying = next.id
        expandedActivity.remove(turn.id)
        begin(destination, turn: next, uploads: [])
    }
    func fork(_ turn: Turn, edit: Bool) {
        guard let current, !busy, !temporary, !importing,
            let position = current.turns.firstIndex(where: { $0.id == turn.id })
        else { return }
        Task {
            do {
                var next = Draft()
                if edit {
                    next.text = turn.question
                    for file in turn.attachments {
                        next.uploads.append(Upload(file: file, data: try await vault.data(for: file.id)))
                    }
                }
                guard selection == current.id, !busy, !locked else { return }
                let prefix = Array(current.turns.prefix(position + (edit ? 0 : 1)))
                if prefix.isEmpty {
                    select(nil)
                } else {
                    let branch = ThreadRecord(title: "Branch · " + current.title, turns: prefix)
                    library.chats.insert(branch, at: 0)
                    select(branch.id)
                    persist()
                }
                draft = next
                focusTicket += 1
            } catch { banner = error.localizedDescription }
        }
    }
    private func begin(
        _ id: UUID, turn: Turn, uploads: [Upload], remote: Bool = false, cards: Bool = false,
        spoken: Bool = false, earlySpeech: Bool = false
    ) {
        guard let i = index(id) else { return }
        #if DEBUG
        TraceSession.shared.begin(turn.id)
        #endif
        phoneTurn = remote ? turn.id : nil
        if !remote { banner = nil }
        let ephemeral = id == temporaryID
        let defaults = UserDefaults.standard
        let history = library.chats[i].turns
        library.chats[i].turns.append(turn)
        library.chats[i].updated = Date()
        if ephemeral { for u in uploads { transient[u.id] = u.data } } else { persist(adding: uploads) }
        let context = ChatContext(turn: turn, temporary: ephemeral, defaults: defaults)
        var plan = RequestPlan(turns: history, current: turn)
        plan.runtime = engine.profile.runtime
        plan.temporary =
            ephemeral ? transient : Dictionary(uniqueKeysWithValues: uploads.map { ($0.id, $0.data) })
        if !remote, context.memory {
            plan.notes = library.notes
            if context.recall {
                plan.recall = MemoryPolicy.snippets(in: Library(chats: saved), omitting: id)
            }
        }
        running = id
        lastCheckpoint = .now
        let owner = turn.id
        presence.begin(id: owner, category: .chat)
        if spoken {
            plan.publishOpening = earlySpeech
            plan.guide = SpokenStyle.guide
            plan.guided = live.firstTurn
            plan.suppliedText = SpokenLedger.note(after: history.last) + turn.question
        } else if remote ? cards : context.widgets {
            plan.suppliedText = turn.question + "\n\n" + WidgetGuide.hint
        }
        plan.prefixTicket = engine.prefixTicket(for: id, plan: plan, temporary: ephemeral, remote: remote, spoken: spoken)
        // Dispatch before SwiftUI lays out the new conversation. Only publish and
        // commit on the main actor. Store the worker itself so Stop cancels I/O.
        stream = Task.detached(priority: .userInitiated) { [plan, vault, root = engine.root, weak self] in
            do {
                let done = try await ChatClient.run(plan, search: context.search, vault: vault, root: root) {
                    [weak self] partial in
                    self?.replace(id, owner, partial)
                }
                try Task.checkCancellation()
                await self?.commit(done, to: id, saveNote: !remote && context.memory)
            } catch {
                await self?.finish(id, owner, Task.isCancelled ? CancellationError() : error)
            }
        }
    }

    private func commit(_ turn: Turn, to id: UUID, saveNote: Bool) {
        guard !Task.isCancelled, running == id, let i = index(id),
              library.chats[i].turns.last?.id == turn.id else { return }
        replace(id, turn.id, turn)
        if saveNote, UserDefaults.standard.bool(forKey: "memory"),
           let note = MemoryPolicy.explicitNote(turn.question), library.notes.count < 32,
           !library.notes.contains(note) {
            library.notes.append(note)
            toast("Saved to memory")
        }
        finish(id, turn.id, nil)
    }

    private func replace(_ id: UUID, _ owner: UUID, _ turn: Turn) {
        guard running == id, let i = index(id), let j = library.chats[i].turns.indices.last,
            library.chats[i].turns[j].id == owner
        else { return }
        if library.chats[i].turns[j].answer.isEmpty && !turn.answer.isEmpty {
            presence.answerStarted(id:owner)
        }
        #if DEBUG
        TraceSession.shared.update(turn)
        #endif
        library.chats[i].turns[j] = turn
        live.replyChanged(owner)
        if turn.state == .sending && lastCheckpoint.duration(to: .now) >= .seconds(8) {
            checkpointResponse()
        }
    }

    /// Bound disk writes during streaming. Temporary turns never enter the encrypted library.
    func checkpointResponse() {
        guard let running, running != temporaryID else { return }
        lastCheckpoint = .now
        persist()
    }
    private func finish(_ id: UUID, _ owner: UUID, _ error: Error?) {
        guard running == id, let i = index(id), let j = library.chats[i].turns.indices.last,
            library.chats[i].turns[j].id == owner
        else { return }
        if let error {
            engine.clearPrefix()
            let stopped = error is CancellationError
            library.chats[i].turns[j].state = stopped ? .stopped : .failed
            library.chats[i].turns[j].issue = stopped ? "Stopped" : error.localizedDescription
            live.replyChanged(owner)
        }
        library.chats[i].turns[j].work = nil
        let state = library.chats[i].turns[j].state
        presence.finish(id: owner, outcome: state == .stopped ? .cancelled : state == .complete ? .succeeded : .failed)
        #if DEBUG
        TraceSession.shared.mark(.finish, owner)
        #endif
        stream = nil
        retrying = nil
        phoneTurn = nil
        running = nil
        if id != temporaryID { persist() }
    }
    func stop() {
        engine.clearPrefix()
        stream?.cancel()
        if let id = running, let i = index(id), let tid = library.chats[i].turns.last?.id {
            finish(id, tid, CancellationError())
        }
    }

    /// Have speech recognition compiled before anyone needs it.
    func prepareRecognizer() {
        guard !voice.active, !live.active,
              voice.dictationLimit(pressure: engine.stats?.memory_pressure,
                                   thermal: engine.stats?.thermal_state) == nil else { return }
        voice.transcription.prepareNano()
    }

    func beginVoiceTurn(thread: UUID?, turn: Turn, remote: Bool, earlySpeech: Bool = false) -> UUID {
        let id = thread ?? UUID()
        if thread == nil {
            library.chats.insert(ThreadRecord(id: id, title: String(turn.question.prefix(60))), at: 0)
        }
        begin(id, turn: turn, uploads: [], remote: remote, spoken: true, earlySpeech: earlySpeech)
        return id
    }

    func noteHeard(_ text: String, turn: UUID, in thread: UUID) {
        guard let i = index(thread), let j = library.chats[i].turns.lastIndex(where: { $0.id == turn }) else { return }
        library.chats[i].turns[j].heard = text
        if thread != temporaryID { persist() }
    }

    func beginPhoneTurn(thread: UUID?, turn: Turn, cards: Bool = false) -> UUID {
        let destination = thread ?? UUID()
        if thread == nil {
            library.chats.insert(ThreadRecord(id: destination, title: String(turn.question.prefix(60))), at: 0)
        }
        begin(destination, turn: turn, uploads: [], remote: true, cards: cards)
        return destination
    }

    // MARK: - Device authentication

    func lock() {
        #if DEBUG
        TraceSession.shared.detach()
        #endif
        phoneOffer = nil
        live.close()
        if catalog.importing || catalog.downloading || catalog.removing { catalog.pause() }
        catalog.cancelSwitch()
        phone.pause()
        voice.transcription.cancel()
        voice.stop()
        stop()
        toastTask?.cancel()
        notice = nil
        expandedActivity.removeAll()
        panel = nil
        preview = nil
        link = nil
        renaming = nil
        pendingDelete = nil
        discardTemporary = false
        locked = true
    }
    func unlock() async {
        do {
            if try await LAContext().evaluatePolicy(
                .deviceOwnerAuthentication, localizedReason: "Unlock your 0xTensor conversations")
            {
                locked = false
                await start()
                phone.resume(self)
            }
        } catch { toast("Authentication required") }
    }
}
