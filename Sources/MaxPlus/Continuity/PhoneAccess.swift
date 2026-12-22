import Foundation

/// Deliberately narrow projection. Never serialize Library, Turn or RequestPlan onto the wire.
extension Workspace {
    func respond(to request: PhoneRequest) -> PhoneResponse {
        guard ready, !locked else { return .issue("Unlock 0xTensor on your Mac.") }
        if catalog.switching {
            switch request {
            case .controls, .list, .listWithPreviews, .read, .follow: return .controls(phoneControls)
            default: return .issue("Wait for the Mac to finish switching models.")
            }
        }
        guard acceptsCommands else { return .issue("The Mac is busy. Try again shortly.") }
        switch request {
        case .controls: return .controls(phoneControls)
        case .selectModel(let id): return requestPhoneModel(id)
        case .pair: return .issue("Already paired.")
        case .live, .transcribe: return .issue("Transcription requires an authenticated transfer.")
        case .list, .listWithPreviews:
            let previews: Bool
            if case .listWithPreviews = request { previews = true } else { previews = false }
            let chats = saved.sorted {
                if $0.pinned != $1.pinned { return $0.pinned }
                return $0.updated > $1.updated
            }
            return .index(chats.prefix(500).map {
                PhoneIndex(id: $0.id, title: String($0.title.prefix(120)), updated: $0.updated,
                           pinned: $0.pinned, preview: previews ? $0.turns.last.map {
                               String(decoding: $0.question.utf8.prefix(480), as: UTF8.self)
                                   .prefix(120).split(whereSeparator: \.isWhitespace).joined(separator: " ")
                           } : nil)
            }, active: selection == temporaryID ? nil : selection, revision: 5, controls: phoneControls)
        case .transfer(let item): return receiveDraft(item)
        case .receipt(let id):
            let chat = saved.first { chat in chat.turns.contains { $0.id == id } }
            return .receipt(id, thread: chat?.id)
        case .offer(let id):
            guard phone.settings.access.handoff else { return .issue("Handoff is disabled on the Mac.") }
            guard id != temporaryID, saved.contains(where: { $0.id == id }) else {
                return .issue("This chat is no longer available.")
            }
            phoneOffer = id
            return .offered
        case let .follow(thread, last, bytes, state):
            guard thread != temporaryID, let chat = library.chats.first(where: { $0.id == thread }),
                  let turn = chat.turns.last, turn.id == last, bytes >= 0,
                  turn.answer.utf8.count >= bytes, turn.answer.utf8.count < 512 << 10,
                  state == Turn.State.sending.rawValue || turn.state.rawValue == state,
                  let delta = String(bytes: turn.answer.utf8.dropFirst(bytes), encoding: .utf8)
            else { return phoneSnapshot(thread) }
            return .suffix(delta, state: turn.state.rawValue, busy: busy,
                           work: turn.work?.rawValue, speed: turn.speed, controls: phoneControls)
        case .read(let id):
            return phoneSnapshot(id)
        case let .stop(thread, id):
            guard running == thread, phoneTurn == id else { return .issue("Response no longer active.") }
            stop()
            return phoneSnapshot(thread)
        case let .send(thread, after, id, text, options):
            guard !busy, engine.online, !setup.running, !catalog.switching else {
                return .issue("The Mac is busy or offline. Try again shortly.")
            }
            let allowed = phoneControls
            guard allowed.canSend else { return .issue("The Mac hasn’t authorized this model or message.") }
            if let model = options?.model, model != allowed.current?.id {
                return .issue("The Mac changed models. Check the active model and send again.")
            }
            guard allowed.effort || (options?.effort ?? "auto") == "auto",
                  allowed.cards || options?.cards != true,
                  allowed.dictation || options?.dictated != true else {
                return .issue("The Mac has restricted this setting. Review the phone permissions.")
            }
            let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, text.utf8.count <= 8000 else { return .issue("Check the message length.") }
            guard !library.chats.contains(where: { $0.turns.contains(where: { $0.id == id }) }) else {
                return .issue("Already sent. Refresh the conversation.")
            }
            if let thread {
                guard let chat = saved.first(where: { $0.id == thread }),
                      chat.turns.last?.id == after else { return .issue("This chat changed. Reopen it.") }
                guard !chat.turns.contains(where: { !$0.attachments.isEmpty }) else {
                    return .issue("Continue chats with files on your Mac.")
                }
            } else if after != nil { return .issue("Reopen this conversation.") }
            guard let effort = Effort(rawValue: options?.effort ?? "auto") else {
                return .issue("Choose a supported thinking level.")
            }
            let turn = Turn(id: id, question: clean, mode: .local, effort: effort)
            return phoneSnapshot(beginPhoneTurn(thread: thread, turn: turn, cards: options?.cards == true))
        }
    }

    private func phoneSnapshot(_ id: UUID) -> PhoneResponse {
        guard id != temporaryID, let chat = library.chats.first(where: { $0.id == id }) else {
            return .issue("This chat is no longer available.")
        }
        var remaining = 512 << 10
        var turns: [PhoneTurn] = []
        for turn in chat.turns.reversed().prefix(100) {
            remaining -= turn.question.utf8.count + turn.answer.utf8.count
            guard remaining >= 0 else { break }
            turns.append(.init(id: turn.id, question: turn.question, answer: turn.answer,
                               state: turn.state.rawValue, work: turn.work?.rawValue,
                               speed: turn.speed, hasFiles: !turn.attachments.isEmpty))
        }
        if turns.isEmpty && !chat.turns.isEmpty { return .issue("Open this large reply on your Mac.") }
        return .thread(id, turns.reversed(), busy: busy, controls: phoneControls)
    }
}
