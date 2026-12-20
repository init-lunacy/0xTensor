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
    case memory, status, studio, models, tune
    var id: Self { self }
}

@MainActor @Observable final class Workspace {
    let engine = Engine()
    let setup = LocalSetup()
    let presence = PresenceCenter()
    let updates = Updates()
    let catalog = ModelCatalog()
    var expandedActivity: Set<UUID> = []
    @ObservationIgnored private var lastCheckpoint = ContinuousClock.now
    let voice = VoiceCenter()
    let lab = OptimizationLab()
    let vault: Vault
    var library = Library()
    /// The sidebar only needs a snapshot at a library change, not each stream fragment.
    private(set) var historyRevision = 0
    var selection: UUID?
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
    private var drafts: [UUID: Draft] = [:]
    private var unassigned = Draft()
    @ObservationIgnored var transient: [UUID: Data] = [:]
    @ObservationIgnored private var stream: Task<Void, Never>?
    @ObservationIgnored private var write: Task<Void, Never>?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored let pendingSaves = DispatchGroup()
    init(vault: Vault = Vault()) { self.vault = vault }
    var draft: Draft {
        get {
            if let id = selection { return drafts[id] ?? Draft() }
            return unassigned
        }
        set { if let id = selection { drafts[id] = newValue } else { unassigned = newValue } }
    }
    private var defaultEffort: Effort {
        Effort(rawValue: UserDefaults.standard.string(forKey: "defaultEffort") ?? "") ?? .auto
    }
    var current: ThreadRecord? { library.chats.first { $0.id == selection } }
    var temporary: Bool { temporaryID != nil && selection == temporaryID }
    var busy: Bool { running != nil }
    var saved: [ThreadRecord] { library.chats.filter { $0.id != temporaryID } }
    var canSend: Bool {
        ready && !locked && !busy && !lab.running && !importing && !setup.running && draft.ready && engine.online
    }
    func loadHistory(_ snapshot: Library) {
        library = snapshot
        historyRevision += 1
    }

    // MARK: - Session

    func start() async {
        guard !locked, !ready, !starting else { return }
        starting = true
        defer { starting = false }
        loadIssue = nil
        do {
            loadHistory(try await vault.load())
            ready = true
            effort = defaultEffort
            if !catalog.switching { engine.start() }
        } catch {
            Logger(subsystem: "local.heretic.MaxPlus", category: "Library").error(
                "Could not open native library")
            loadIssue = error.localizedDescription
        }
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
        library.chats[i].pinned.toggle()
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
            await previous?.value
            do { try await vault.save(snapshot, adding: adding) } catch {
                let message = error.localizedDescription
                Task { @MainActor [weak self] in self?.banner = "Could not save this change. " + message
                }
            }
        }
    }
    func flush() async { await write?.value }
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
        guard !locked, !lab.running, !importing, let id = selection, let i = index(id), !busy,
            engine.online,
            library.chats[i].turns.last?.id == turn.id
        else { return }
        // Preserve an accepted reply and its sources when retrying a completed chat.
        var destination = id
        if turn.state == .complete && !temporary {
            let branch = ThreadRecord(
                title: "Retry · " + library.chats[i].title,
                turns: Array(library.chats[i].turns.dropLast()))
            library.chats.insert(branch, at: 0)
            destination = branch.id
            selection = destination
        } else {
            library.chats[i].turns.removeLast()
        }
        begin(
            destination,
            turn: Turn(
                question: turn.question, attachments: turn.attachments, mode: mode, effort: effort),
            uploads: [])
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
    private func begin(_ id: UUID, turn: Turn, uploads: [Upload]) {
        guard let i = index(id) else { return }
        banner = nil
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
        if context.memory {
            plan.notes = library.notes
            if context.recall {
                plan.recall = MemoryPolicy.snippets(in: Library(chats: saved), omitting: id)
            }
        }
        running = id
        lastCheckpoint = .now
        let owner = turn.id
        presence.begin(id: owner, category: .chat)
        stream = Task {
            do {
                if context.widgets {
                    plan.suppliedText = turn.question + "\n\n" + WidgetGuide.hint
                }
                if let provider = context.search {
                    var waiting = turn
                    waiting.actions = ["Searching " + provider.label]
                    replace(id, owner, waiting)
                    let sources = try await SearchBridge.evidence(
                        provider: provider, question: turn.question)
                    try Task.checkCancellation()
                    plan = plan.withEvidence(provider, sources)
                }
                let done = try await ChatClient.generate(plan, vault: vault, root: engine.root) {
                    [weak self] partial in
                    self?.replace(id, owner, partial)
                }
                try Task.checkCancellation()
                replace(id, owner, done)
                if context.memory, defaults.bool(forKey: "memory"),
                    let note = MemoryPolicy.explicitNote(turn.question), library.notes.count < 32,
                    !library.notes.contains(note)
                {
                    library.notes.append(note)
                    toast("Saved to memory")
                }
                finish(id, owner, nil)
            } catch { finish(id, owner, Task.isCancelled ? CancellationError() : error) }
        }
    }
    private func replace(_ id: UUID, _ owner: UUID, _ turn: Turn) {
        guard running == id, let i = index(id), let j = library.chats[i].turns.indices.last,
            library.chats[i].turns[j].id == owner
        else { return }
        library.chats[i].turns[j] = turn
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
            let stopped = error is CancellationError
            library.chats[i].turns[j].state = stopped ? .stopped : .failed
            library.chats[i].turns[j].issue = stopped ? "Stopped" : error.localizedDescription
        }
        let state = library.chats[i].turns[j].state
        presence.finish(id: owner, outcome: state == .stopped ? .cancelled : state == .complete ? .succeeded : .failed)
        stream = nil
        running = nil
        if id != temporaryID { persist() }
    }
    func stop() {
        stream?.cancel()
        if let id = running, let i = index(id), let tid = library.chats[i].turns.last?.id {
            finish(id, tid, CancellationError())
        }
    }

    // MARK: - Device authentication

    func lock() {
        voice.stop()
        lab.cancel()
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
            }
        } catch { toast("Authentication required") }
    }
}
