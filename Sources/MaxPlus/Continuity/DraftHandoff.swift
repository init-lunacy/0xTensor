import Foundation

extension Workspace {
    func requestMicrophone() {
        guard microphoneTicket == nil else { microphoneTicket = nil; return }
        guard !temporary, phone.connected, phoneControls.dictation, phoneControls.handoff else { return }
        microphoneDestination = selection
        let token = UUID()
        microphoneTicket = token
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(120))
            if self?.microphoneTicket == token { self?.microphoneTicket = nil }
        }
    }

    private func permits(_ item: PhoneTransfer) -> Bool {
        let policy = phoneControls
        guard ready, !locked, acceptsCommands, policy.handoff,
              item.text.utf8.count <= 8000, !item.text.isEmpty || item.jpeg != nil,
              !item.dictated || policy.dictation else { return false }
        if let thread = item.thread, !saved.contains(where: { $0.id == thread }) { return false }
        switch item.kind {
        case .draft: return item.jpeg == nil && item.ticket == nil
        case .microphone:
            return policy.dictation && item.jpeg == nil && item.ticket != nil &&
                item.ticket == microphoneTicket && selection == microphoneDestination && !temporary
        case .document, .camera:
            guard item.kind == .camera ? policy.camera == true : policy.documents == true else { return false }
            if let bytes = item.jpeg {
                guard engine.profile.allowsMedia, bytes.count <= 512 << 10, bytes.starts(with: [255,216,255]),
                      let upload = try? FileLoader.validate(bytes, name: "iPhone.jpg"),
                      upload.file.mime == "image/jpeg" else { return false }
            }
            return true
        }
    }

    func receiveDraft(_ item: PhoneTransfer) -> PhoneResponse {
        guard permits(item) else { return .issue("Check the Mac destination and iPhone permissions. Your draft is still here.") }
        if item.kind == .microphone {
            microphoneTicket = nil
            appendPhoneText(item.text)
        } else {
            guard incomingDraft == nil || incomingDraft?.id == item.id else {
                return .issue("Open or dismiss the previous offer on your Mac first.")
            }
            incomingDraft = item
        }
        return .offered
    }

    func acceptDraft() {
        guard let item = incomingDraft, permits(item), !importing else {
            toast("This destination is no longer available.")
            return
        }
        let upload = item.jpeg.flatMap { try? FileLoader.validate($0, name: "iPhone.jpg") }
        select(item.thread)
        appendPhoneText(item.text)
        if let upload { draft.uploads.append(upload) }
        incomingDraft = nil
    }

    private func appendPhoneText(_ words: String) {
        guard !words.isEmpty else { return }
        draft.text += (draft.text.isEmpty || draft.text.last?.isWhitespace == true ? "" : "\n") + words
        focusTicket += 1
    }
}
