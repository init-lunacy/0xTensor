import CryptoKit
import Foundation
import Network
#if os(iOS)
import UIKit
#endif

/// The Mac fixture drops the receipt after accepting one send. A separate
/// simulator process runs the real phone recovery path without opening a window.
@main @MainActor final class PhoneRecovery {
    #if os(macOS)
    let grant = PhoneGrant()
    let chat = PhoneIndex(id: UUID(), title: "Fixture", updated: Date())
    let policy = PhoneControls(current: .init(id: "focus", name: "Max Plus"), models: [],
                               canSend: true, canSwitch: false, effort: true, cards: false,
                               dictation: true, handoff: true, switching: false, problem: nil, receipts: true)
    var peer: PhoneLink?
    var delivered: [PhoneTurn] = []
    var checks = 0

    func receive(_ link: PhoneLink) {
        link.read(PhoneRequest.self, limit: 65536) { request in
            let response: PhoneResponse
            switch request {
            case .list, .listWithPreviews:
                response = .index([self.chat], active: nil, revision: 5, controls: self.policy)
            case .read:
                response = .thread(self.chat.id, self.delivered, busy: false, controls: self.policy)
            case .send(_, _, let id, let text, _):
                self.delivered.append(.init(id: id, question: text, answer: "received", state: "complete"))
                link.close()
                return
            case .receipt(let id):
                self.checks += 1
                response = .receipt(id, thread: self.delivered.first?.id == id ? self.chat.id : nil)
            default: response = .controls(self.policy)
            }
            link.send(response) { self.receive(link) }
        }
    }

    #endif

    static func wait(_ name: String, until ready: () -> Bool) async throws {
        for _ in 0..<200 {
            if ready() { print(name); return }
            try await Task.sleep(for: .milliseconds(30))
        }
        throw LiveFailure("Timed out at " + name)
    }

    static func main() async {
        do { try await run() }
        catch {
            print("FAIL ·", error)
            exit(1)
        }
    }

    static func run() async throws {
        #if os(macOS)
        let fixture = PhoneRecovery()
        let params = fixture.grant.parameters()
        params.requiredInterfaceType = .loopback
        params.acceptLocalOnly = true
        let listener = try NWListener(using: params)
        listener.newConnectionHandler = { connection in
            MainActor.assumeIsolated {
                let peer = PhoneLink(connection)
                fixture.peer = peer
                peer.closed = { print("Fixture closed", connection.state) }
                peer.start { fixture.receive(peer) }
            }
        }
        listener.start(queue: .main)
        defer { listener.cancel() }
        try await wait("listening") { listener.port != nil }
        let path = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        try Data((fixture.grant.invitation + " " + String(listener.port!.rawValue)).utf8).write(to: path)
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/xcrun")
        process.arguments = ["simctl", "spawn", CommandLine.arguments[1], CommandLine.arguments[2], path.path]
        if CommandLine.arguments.contains("--scan") { process.arguments?.append("--scan") }
        try process.run()
        while process.isRunning { try await Task.sleep(for: .milliseconds(60)) }
        guard process.terminationStatus == 0, fixture.delivered.count == 1, fixture.checks == 1
        else { throw LiveFailure("Expected one delivery and one lookup. Received \(fixture.delivered.count), \(fixture.checks)") }
        print("PASS · one submission, one receipt, no replay, edited draft recovered")
        #else
        let fields = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8).split(separator: " ")
        guard let grant = PhoneGrant(invitation: String(fields[0])), let port = NWEndpoint.Port(String(fields[1]))
        else { throw LiveFailure("Missing test connection") }
        let file = DraftFile(url: URL.temporaryDirectory.appending(path: UUID().uuidString),
                             key: SymmetricKey(size: .bits256))
        defer { try? FileManager.default.removeItem(at: file.url) }
        let phone = Companion()
        try phone.simulateRecovery(file: file, grant: grant, port: port)
        defer { print("Session", phone.phase, phone.issue ?? "", phone.testLinkState) }
        try await wait("authenticated") { phone.phase == .online && !phone.chats.isEmpty }
        let id = phone.chats[0].id
        phone.select(id)
        phone.draft = "first message 🪷"
        try await wait("editor") { phone.canSend }
        phone.send()
        try await wait("dropped after acceptance") { phone.recovering && phone.checkingDelivery }
        guard phone.phase == .connecting, phone.modelName == "Connecting", !phone.canSend else {
            throw LiveFailure("Disconnected composer still presents an active Mac")
        }
        phone.draft = "edits while disconnected"
        try await wait("reconciled") { !phone.checkingDelivery && phone.turns.last?.question == "first message 🪷" }
        guard phone.modelName == "Max Plus", phone.draft == "edits while disconnected"
        else { throw LiveFailure("Receipt overwrote edits or replayed the send") }
        phone.open(.draft)
        guard phone.thread == id, phone.draft == "edits while disconnected" else {
            throw LiveFailure("Draft shortcut replaced a live edit")
        }
        phone.back()
        phone.open(.resume)
        try await wait("shortcut resumed") { phone.thread == id && !phone.loadingHistory }
        guard phone.draft == "edits while disconnected" else { throw LiveFailure("Resume lost the draft") }
        phone.lock()
        phone.open(.draft)
        guard !phone.reading else { throw LiveFailure("Shortcut bypassed lock") }
        guard phone.draft.isEmpty, phone.turns.isEmpty, try file.load().texts[id] == "edits while disconnected"
        else { throw LiveFailure("Lock or recovery failed") }
        print("protected snapshot reopened")
        if CommandLine.arguments.contains("--scan") {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let image = UIGraphicsImageRenderer(size: CGSize(width: 1024, height: 256), format: format)
                .image { context in
                    UIColor.white.setFill()
                    context.fill(CGRect(x: 0, y: 0, width: 1024, height: 256))
                    ("Local draft 42" as NSString).draw(at: CGPoint(x: 76, y: 68),
                        withAttributes: [.font: UIFont.systemFont(ofSize: 100), .foregroundColor: UIColor.black])
                }
            guard let bytes = image.jpegData(compressionQuality: 0.9) else { throw LiveFailure("Fixture encoding") }
            for _ in 0..<3 {
                let before = ProcessInfo.processInfo.systemUptime
                let text = try await ScanText.read(bytes)
                guard text == "Local draft 42" else { throw LiveFailure("OCR mismatch") }
                print("OCR exact · ms", Int((ProcessInfo.processInfo.systemUptime - before) * 1000))
            }
        }
        #endif
    }
}
