import Foundation

/// The bundled speech helpers talk over pipes. These rules are the same for all of them.
extension Process {
    func run(input: Pipe, output: Pipe) throws {
        // Interrupting a helper can close its read end during a write.
        guard fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else {
            throw VoiceFailure("Couldn’t prepare the voice transport.")
        }
        standardInput = input
        standardOutput = output
        standardError = FileHandle.nullDevice
        try run()
    }
}

extension FileHandle {
    /// Nil if the helper closed its end first.
    func read(exactly count: Int) throws -> Data? {
        var data = Data()
        while data.count < count {
            guard let next = try read(upToCount: count - data.count), !next.isEmpty else { return nil }
            data.append(next)
        }
        return data
    }
}
