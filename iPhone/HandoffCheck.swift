#if canImport(TensorPhonon)
import AVFoundation
import SwiftUI

/// A silent consumer on the paired connection. Never opens an audio session.
/// Only the decision to relinquish synthesis is injected.
@MainActor private final class HandoffCheck: VoiceOutput {
    private let phone = HandsetSpeech()
    private let session = UUID()
    private let notice = VoiceNotice()
    private var samples = Data()
    private var first: Double?
    private var gap = 0.0
    private var handoffGap: Double?
    private var resumeSent: Double?
    private var resumeLatency: Double?
    private var transcribedAt: Double?
    private var macMode: MacSpeechMode?
    private var frames = 0
    private var position = 0
    private var line = ""
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private var ends: [Double] = []
    var queued: Int { ends.filter { $0 > now }.count }

    func play(_ data: Data) throws {
        let t = now
        if first == nil { first = t }
        let deficit = max(0, t - (ends.last ?? t))
        gap = max(gap, deficit)
        if let resumeSent, handoffGap == nil {
            handoffGap = deficit
            resumeLatency = t - resumeSent
        }
        ends.append(max(t, ends.last ?? t) + Double(data.count) / 48000)
        samples.append(data)
        frames += 1
    }

    private func prompt(_ voice: NativePhonon) async throws -> Data {
        let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 24000,
                                   channels: 1, interleaved: false)!
        let converter = try SpeechPCM(format)
        try await voice.render("In a single sentence, tell me why the sky looks blue on a clear day.") { data in
            let count = AVAudioFrameCount(data.count / 2)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count),
                  let samples = buffer.int16ChannelData?[0] else { throw SpeechPCM.Failure.format }
            buffer.frameLength = count
            _ = data.copyBytes(to: UnsafeMutableBufferPointer(start: samples, count: Int(count)))
            converter.append(buffer)
        }
        return try converter.finish()
    }

    func run(_ link: any LiveTransport, model: String, route: String,
             update: (VoicePresence) -> Void) async throws -> String {
        let open = LiveRequest.Action.open(thread: nil, last: nil, model: model, route: route, voice: .phonon)
        func phase(_ value: VoicePresence.Phase) {
            let state = VoicePresence(phase: value, muted: true)
            update(state)
            notice.publish(state)
        }
        defer { phone.close(); notice.end() }
        notice.begin(.init(phase: .preparing, muted: true))
        phase(.preparing)
        phone.prepare(open, allowed: true)
        while phone.preparing { try await Task.sleep(for: .milliseconds(40)) }
        guard let voice = phone.voice else { throw LiveFailure("Check Low Power Mode, temperature and available memory.") }
        let pcm = try await prompt(voice)
        guard let offer = phone.offer() else { throw LiveFailure("iPhone voice unavailable.") }
        try Task.checkCancellation()
        _ = try await link.exchange(.init(session: session, action: open), pcm: nil)
        let started = now
        let end = LiveRequest(session: session, action: .end)
        do {
            try Task.checkCancellation()
            phase(.transcribing)
            let input = LiveRequest(session: session, action: .audio(pcm.count), localSpeech: offer)
            var packet = try await link.exchange(input, pcm: pcm)
            while true {
                try Task.checkCancellation()
                guard packet.session == session, now - started < 60 else { throw LiveFailure("Test timed out or the call changed.") }
                if !packet.heard.isEmpty, transcribedAt == nil { transcribedAt = now }
                if let issue = packet.notice { throw LiveFailure(issue) }
                if let text = packet.clause {
                    guard line.isEmpty, let id = packet.clauseID, packet.pcm == nil else { throw LiveFailure("Unexpected voice route.") }
                    line = text
                    phase(.phoneRendering)
                    try phone.play(text, id: id, on: self, canContinue: { [weak self] in
                        (self?.frames ?? 3) < 3
                    }) { _ in }
                } else if let data = packet.pcm {
                    guard position > 0 else { throw LiveFailure("The Mac handled the whole turn. No switch measured.") }
                    if macMode == nil { macMode = packet.macVoice }
                    phase(.macPlayback)
                    phone.receivedMacAudio()
                    try play(data)
                } else if packet.stage == .thinking && line.isEmpty { phase(.thinking) }
                if packet.stage == .listening { break }
                let deadline = now + Double(SpeechFlow(rendering: phone.busy, returning: phone.handingBack,
                                                       queued: queued).intervalMS) / 1000
                while !phone.hasReceipt && now < deadline {
                    try await Task.sleep(for: .seconds(min(0.012, max(0, deadline - now))))
                }
                try Task.checkCancellation()
                let receipt = phone.takeReceipt()
                if let receipt {
                    guard case .resume(let n) = receipt.outcome, n == samples.count / 2, n > 0 else {
                        throw LiveFailure("No partial sentence to resume.")
                    }
                    position = n
                    resumeSent = now
                    phase(.handingBack)
                }
                let flow = SpeechFlow(rendering: phone.busy, returning: phone.handingBack, queued: queued)
                let poll = LiveRequest(session: session, action: .poll(receive: flow.receive), receipt: receipt)
                packet = try await link.exchange(poll, pcm: nil)
            }
        } catch {
            link.discardUnsentAudio(session: session)
            _ = try? await link.exchange(end, pcm: nil)
            throw error
        }
        _ = try await link.exchange(end, pcm: nil)
        notice.end()
        guard let first, position > 0, samples.count > position * 2 else { throw LiveFailure("Missing resumed audio.") }
        // Compare with the full uninterrupted first clause on the same phone.
        let reference = Reference()
        try await voice.render(line) { data in await reference.append(data) }
        let expected = await reference.bytes
        guard expected.count > position * 2, samples.count >= expected.count else { throw LiveFailure("Incomplete sentence after handoff.") }
        let peak = expected.withUnsafeBytes { a in samples.withUnsafeBytes { b in
            zip(a.bindMemory(to: Int16.self), b.bindMemory(to: Int16.self))
                .reduce(0) { max($0, abs(Int($1.0) - Int($1.1))) }
        } }
        guard let handoffGap, let resumeLatency else { throw LiveFailure("No Mac continuation measured.") }
        let resumeMS = Int((resumeLatency * 1000).rounded(.up))
        let gapMS = Int((gap * 1000).rounded(.up))
        var report: [String: Int] = [
            "phoneSamples": position, "firstClauseSamples": expected.count / 2,
            "receivedSamples": samples.count / 2, "peakDelta": peak,
            "gapMs": gapMS, "firstMs": Int((first - started) * 1000),
            "resumeMs": resumeMS, "handoffGapMs": Int((handoffGap * 1000).rounded(.up))
        ]
        report["transcriptMs"] = transcribedAt.map { Int(($0 - started) * 1000) }
        report["compact"] = macMode == .compact ? 1 : 0
        report["streaming"] = (macMode == .compact || macMode == .streamed) ? 1 : 0
        let output = URL.documentsDirectory.appending(path: "Handoff.json")
        try JSONEncoder().encode(report).write(to: output, options: [.atomic, .completeFileProtection])
        let quality = peak <= 1 && gap == 0 ? "Handoff passed" : "Handoff needs review"
        let route = macMode == .compact ? "Compact streaming" : macMode == .streamed ? "Streaming" : "Mac audio"
        return "\(quality) · \(route)\n\(resumeMS) ms to resume · \(gapMS) ms gap · peak difference \(peak)"
    }

    private actor Reference {
        private(set) var bytes = Data()
        func append(_ data: Data) { bytes.append(data) }
    }
}

struct HandoffTestView: View {
    let link: any LiveTransport
    let model: String
    let route: String
    @State private var state = VoicePresence(phase: .preparing, muted: true)
    @State private var result: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene

    var body: some View {
        VStack(spacing: 20) {
            Bloom(size: 48)
            Text("Voice handoff").font(.title2.weight(.medium))
            Text(result ?? state.label).multilineTextAlignment(.center)
            if result == nil { ProgressView() }
            Text("Silent check · No microphone or speaker").font(.caption).foregroundStyle(.secondary)
            Button(result == nil ? "Cancel" : "Done") { dismiss() }.buttonStyle(.bordered)
        }
        .padding()
        .presentationDetents([.medium])
        .onChange(of: scene) { _, phase in if phase != .active { dismiss() } }
        .task {
            do { result = try await HandoffCheck().run(link, model: model, route: route) { state = $0 } }
            catch { result = (error as? LiveFailure)?.errorDescription ?? "Check interrupted. Try again in a new chat." }
        }
    }
}
#endif
