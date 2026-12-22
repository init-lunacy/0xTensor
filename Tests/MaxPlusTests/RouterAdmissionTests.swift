import Darwin
import Foundation
import Testing
@testable import MaxPlus

@Test func routerAdmissionStartsClosedPrivateAndCleansItsLaunch() throws {
    var admission: RouterAdmission? = try RouterAdmission()
    let path = try #require(admission?.path)
    let folder = URL(filePath: path).deletingLastPathComponent().path
    var fileInfo = stat()
    var folderInfo = stat()
    #expect(lstat(path, &fileInfo) == 0)
    #expect(lstat(folder, &folderInfo) == 0)
    #expect(fileInfo.st_mode & 0o777 == 0o600)
    #expect(folderInfo.st_mode & 0o777 == 0o700)
    #expect(fileInfo.st_uid == getuid())
    #expect(try String(contentsOfFile: path, encoding: .utf8) == "closed\n")
    let other = try RouterAdmission()
    #expect(other.path != path)
    admission = nil
    #expect(!FileManager.default.fileExists(atPath: path))
    #expect(!FileManager.default.fileExists(atPath: folder))
}

@Test func routerAdmissionBusyCloseLeavesOpenAndDoesNotCancelTheReader() throws {
    let admission = try RouterAdmission()
    try admission.open()
    let reader = Darwin.open(admission.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
    defer { if reader >= 0 { Darwin.close(reader) } }
    try #require(reader >= 0)
    try #require(flock(reader, LOCK_SH | LOCK_NB) == 0)
    #expect(throws: AppFailure.self) { try admission.close() }
    #expect(try String(contentsOfFile: admission.path, encoding: .utf8) == "open\n")
    // A failed close neither releases another reader nor changes its file.
    var info = stat()
    #expect(fstat(reader, &info) == 0 && info.st_size == 5)
    #expect(flock(reader, LOCK_UN) == 0)
    try admission.close()
    #expect(try String(contentsOfFile: admission.path, encoding: .utf8) == "closed\n")
    try admission.open()
    #expect(try String(contentsOfFile: admission.path, encoding: .utf8) == "open\n")
}

@Test func routerAdmissionRejectsAReplacedLaunchFile() throws {
    let admission = try RouterAdmission()
    try FileManager.default.removeItem(atPath: admission.path)
    try Data("closed\n".utf8).write(to: URL(filePath: admission.path))
    #expect(throws: AppFailure.self) { try admission.open() }
    #expect(try String(contentsOfFile: admission.path, encoding: .utf8) == "closed\n")
}

/// This uses the actual Python admission helper, without listeners or models.
private func pythonAdmission(_ admission: RouterAdmission) throws -> (Process, Pipe, Pipe) {
    let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let process = Process()
    let input = Pipe()
    let output = Pipe()
    process.executableURL = URL(filePath: "/usr/bin/python3")
    process.arguments = ["-B", "-c", """
        import os, sys
        sys.path.insert(0, sys.argv[1])
        os.environ['TENSOR_ADMISSION'] = sys.argv[2]
        from lifecycle import Admission
        gate = Admission()
        with gate.enter() as admitted:
            print('held' if admitted else 'shut', flush=True)
            sys.stdin.read(1)
        """, root.appending(path: "Service/app").path, admission.path]
    process.standardInput = input
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    try process.run()
    return (process, input, output)
}

@Test func routerAdmissionInteroperatesWithActualPythonReader() throws {
    let admission = try RouterAdmission()
    let (closed, closedInput, closedOutput) = try pythonAdmission(admission)
    defer { if closed.isRunning { closed.terminate(); closed.waitUntilExit() } }
    #expect(String(decoding: closedOutput.fileHandleForReading.readData(ofLength: 5), as: UTF8.self) == "shut\n")
    try closedInput.fileHandleForWriting.write(contentsOf: Data([10]))
    closed.waitUntilExit()
    #expect(closed.terminationStatus == 0)

    try admission.open()
    let (reader, input, output) = try pythonAdmission(admission)
    defer { if reader.isRunning { reader.terminate(); reader.waitUntilExit() } }
    #expect(String(decoding: output.fileHandleForReading.readData(ofLength: 5), as: UTF8.self) == "held\n")
    #expect(throws: AppFailure.self) { try admission.close() }
    #expect(try String(contentsOfFile: admission.path, encoding: .utf8) == "open\n")
    // A crashed reader releases its lock; no successful completion is required.
    reader.terminate()
    reader.waitUntilExit()
    try input.fileHandleForWriting.close()
    try admission.close()
    #expect(try String(contentsOfFile: admission.path, encoding: .utf8) == "closed\n")
}
