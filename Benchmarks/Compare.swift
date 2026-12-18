import AppKit
import CryptoKit
import WebKit

/// Exercise the shipping web app in an isolated WebKit session and the native production transport.
/// No UI automation, profiles, saved memories, user files or browser installation required.
@main @MainActor struct Comparison {
    struct Question: Decodable {
        let id: String
        let q: String
        let pattern: String
    }
    struct Observation: Codable {
        let index: Int
        let id, client, answer: String
        let correct: Bool
        let seconds: Double
        let rate: Double?
    }
    static func main() async {
        do { try await run() } catch {
            print("Failure", error)
            exit(1)
        }
    }
    static func run() async throws {
        _ = NSApplication.shared
        let root = URL(filePath: "../Heretic Max Plus").standardizedFileURL
        try Listener.verify(at: root)
        try await Listener.confirm()
        let data = try Data(contentsOf: URL(filePath: "Resources/Lab/regression.json"))
        let sustained = CommandLine.arguments.contains("--sustained")
        let questions =
            sustained
            ? [1, 101, 201, 301].map { start in
                let sequence = (start..<(start + 64)).map { String($0) }.joined(separator: ",")
                return Question(
                    id: "stream-\(start)",
                    q:
                        "List every integer from \(start) through \(start+63) in ascending order separated by commas. No spaces, code fences, or commentary.",
                    pattern: "^" + sequence + "$")
            } : try JSONDecoder().decode([Question].self, from: data)
        let vault = Vault(folder: .temporaryDirectory, key: SymmetricKey(size: .bits256))
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let page = WKWebView(frame: NSRect(x: 0, y: 0, width: 1100, height: 740), configuration: config)
        page.load(URLRequest(url: Loopback.web))
        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(100))
            if !page.isLoading && page.url != nil { break }
        }
        _ = try await page.evaluateJavaScript("writeMemory({enabled:true,recall:false,notes:[]});true")
        let repeats = Int(CommandLine.arguments.dropFirst().first ?? "2") ?? 2
        let clock = { ProcessInfo.processInfo.systemUptime }
        for pass in 0..<repeats {
            for (i, item) in questions.enumerated() {
                for client in (pass + i) % 2 == 0 ? ["Mac", "Web"] : ["Web", "Mac"] {
                    let start = clock()
                    let answer: String
                    let speed: Double?
                    if client == "Mac" {
                        let turn = Turn(
                            question: item.q, mode: .local, effort: sustained ? .none : .auto)
                        let result = try await ChatClient.generate(
                            RequestPlan(turns: [], current: turn), vault: vault, root: root
                        ) { _ in }
                        answer = result.answer
                        speed = result.speed
                    } else {
                        let result = try await page.callAsyncJavaScript(
                            """
                            newChat();setMode('local');effort.value=level;input.value=promptText;
                            await complete();
                            if(messages.length!==2)throw Error(document.querySelector('.assistant.error')?.textContent||'No reply');
                            return {answer:messages[1].content,rate:messages[1].tps||null}
                            """, arguments: ["promptText": item.q, "level": sustained ? "none" : ""],
                            in: nil, contentWorld: .page)
                        guard let row = result as? [String: Any], let reply = row["answer"] as? String
                        else { throw AppFailure("Empty web response") }
                        answer = reply
                        speed = row["rate"] as? Double
                    }
                    let seconds = clock() - start
                    let clean = answer.trimmingCharacters(in: .whitespacesAndNewlines)
                        .trimmingCharacters(in: CharacterSet(charactersIn: "*"))
                    let ok =
                        clean.range(of: item.pattern, options: [.regularExpression, .caseInsensitive])
                        != nil
                    let observation = Observation(
                        index: pass, id: item.id, client: client, answer: answer, correct: ok,
                        seconds: seconds, rate: speed)
                    FileHandle.standardOutput.write(try JSONEncoder().encode(observation) + Data([10]))
                }
            }
        }
    }
}
