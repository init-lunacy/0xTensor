#if DEBUG
    import AppKit
    import CryptoKit

    /// Exercise both installed routes through the public router, without opening a chat library.
    @MainActor enum InstallationCheck {
        static func run(_ store: Workspace) async {
            let engine = store.engine
            let vault = Vault(folder: .temporaryDirectory, key: SymmetricKey(size: .bits256))
            do {
                guard try !Listener.hasListener() else { throw Listener.conflict }
                for profile in [Profile(), Profile(weights: .imprint, runtime: .stock)] {
                    try await engine.activate(profile)
                    guard engine.owns, engine.online else { throw Listener.conflict }
                    func ask(_ question: String) async throws -> Turn {
                        var request = RequestPlan(
                            turns: [], current: Turn(question: question, mode: .local, effort: .auto))
                        request.runtime = profile.runtime
                        return try await ChatClient.generate(request, vault: vault, root: engine.root)
                    }
                    _ = try await ask("Respond only with OK.")
                    let logic = try await ask(
                        "Rin arrived before Hal. Lou arrived after Hal. Bea arrived before Rin. Who arrived second? Reply with the name only.")
                    let python = try await ask(
                        "Trace this Python. Return only the printed value.\nnums=[5,8,12,19];print(sum(n for n in nums if n%2==0))")
                    guard engine.owns, accepts(logic, answer: "Rin"),
                          accepts(python, answer: "20"),
                          python.actions.contains(where: { $0.hasPrefix("Python · ") }) else {
                        throw AppFailure("Unexpected chat or Python tool answer for \(profile.label).")
                    }
                    print("PASS \(profile.label) · \(profile.runtime.label) · chat and Python tool")
                    try await engine.drain()
                }
            } catch {
                if engine.owns { try? await engine.drain() }
                print("FAIL \(error.localizedDescription)")
            }
            NSApp.terminate(nil)
        }

        private static func accepts(_ turn: Turn, answer: String) -> Bool {
            guard turn.state == .complete,
                  !turn.actions.contains(where: { $0.hasPrefix("Output limit") }) else { return false }
            var text = turn.answer.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.hasPrefix("```"), text.hasSuffix("```"), let line = text.firstIndex(of: "\n") {
                text = String(text[text.index(after: line)...].dropLast(3))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            for mark in ["**", "`", "$"] where text.hasPrefix(mark) && text.hasSuffix(mark) {
                text = String(text.dropFirst(mark.count).dropLast(mark.count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return text.lowercased() == answer.lowercased()
        }
    }
#endif
