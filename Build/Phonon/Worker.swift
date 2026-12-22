import Foundation

@main struct Worker {
    static func main() async throws {
        let voice = try NativePhonon(folder: URL(filePath: CommandLine.arguments[1]))
        @Sendable func send(_ buffer: Data) throws {
            var size = UInt32(buffer.count).bigEndian
            try FileHandle.standardOutput.write(contentsOf: Data(bytes: &size, count: 4))
            try FileHandle.standardOutput.write(contentsOf: buffer)
        }
        while let line = readLine() {
            let phrase = try JSONDecoder().decode(String.self, from: Data(line.utf8))
            try await voice.render(phrase) { try send($0) }
            try send(Data())
        }
    }
}
