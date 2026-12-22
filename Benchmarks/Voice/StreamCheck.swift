import Foundation

/// Exercise the real iterator without opening an audio device.
@main struct StreamCheck {
    private actor Counter {
        private(set) var frames = 0
        func add() { frames += 1 }
    }

    static func main() async throws {
        let voice = try NativePhonon(folder: URL(filePath: CommandLine.arguments[1]))
        for invalid in ["", "a\0b", String(repeating: "a", count: 2049)] {
            do {
                try await voice.render(invalid) { _ in fatalError("Invalid text produced audio") }
                fatalError("Invalid text accepted")
            } catch NativePhonon.Failure.invalid {}
        }

        let interrupted = Counter()
        let task = Task {
            try await voice.render("A single interruption should stop this entire sentence.") { _ in
                await interrupted.add()
                try await Task.sleep(for: .seconds(10))
            }
        }
        while await interrupted.frames == 0 { try await Task.sleep(for: .milliseconds(5)) }
        let start = ContinuousClock.now
        task.cancel()
        do {
            try await task.value
            fatalError("Cancellation lost")
        } catch is CancellationError {}
        let elapsed = start.duration(to: .now)
        let count = await interrupted.frames
        precondition(count == 1)
        let resumed = Counter()
        try await voice.render("The next sentence must play from the beginning.") { data in
            precondition(!data.isEmpty && data.count.isMultiple(of: 2))
            await resumed.add()
        }
        let packets = await resumed.frames
        precondition(packets > 1)
        print("Interrupted after one packet. Iterator cleanup took \(elapsed). Next sentence produced \(packets) packets.")
    }
}
