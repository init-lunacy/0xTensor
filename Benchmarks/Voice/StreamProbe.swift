import Foundation
#if os(iOS)
import UIKit
#if canImport(TensorNano)
import TensorNano

private actor SyntheticClip {
    var audio = Data()
    func append(_ bytes: Data) { audio.append(bytes) }
    func pcm16() -> Data {
        let x = audio.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        var result: [Int16] = []
        for i in stride(from: 0, to: x.count - 2, by: 3) {
            result.append(x[i])
            result.append(Int16((Int(x[i+1]) + Int(x[i+2])) / 2))
        }
        return result.withUnsafeBytes { Data($0) }
    }
}
#endif

private func memory() -> Int {
    var info = task_vm_info_data_t()
    var size = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / 4)
    let status = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &size)
        }
    }
    return status == KERN_SUCCESS ? Int(info.phys_footprint) : -1
}

private actor Measurement {
    let start = ProcessInfo.processInfo.systemUptime
    var first = 0.0, bytes = 0, packets = 0, peak = 0, underrun = 0.0
    func consume(_ data: Data) {
        let t = ProcessInfo.processInfo.systemUptime - start
        if packets == 0 { first = t }
        underrun = max(underrun, t - first - Double(bytes)/48000)
        bytes += data.count
        packets += 1
        peak = max(peak, memory())
    }
    func result() -> [String:Double] {
        ["first":first*1000, "total":(ProcessInfo.processInfo.systemUptime-start)*1000,
         "bytes":Double(bytes), "packets":Double(packets), "gap":underrun*1000, "peak":Double(peak)]
    }
}

@main final class Probe: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey:Any]? = nil) -> Bool {
        let token = application.beginBackgroundTask(withName: "Silent timing")
        Task {
            defer { application.endBackgroundTask(token) }
            let output = URL.documentsDirectory.appending(path: "timing.json")
            do {
                let values = try await Task.detached(priority: .userInitiated) {
                    let folder = Bundle.main.resourceURL!
                    let phrases = try JSONDecoder().decode([String].self, from: Data(contentsOf: folder.appending(path: "phrases.json")))
                    let before = memory()
                    let start = ProcessInfo.processInfo.systemUptime
                    let voice = try NativePhonon(folder: folder.appending(path: "phonon-31m-en"))
                    let load = ProcessInfo.processInfo.systemUptime - start
                    var results = [[String:Double]]()
                    #if canImport(TensorNano)
                    let startNano = ProcessInfo.processInfo.systemUptime
                    let nano = try NanoDecoder(directory: folder.appending(path: "TranscribeNano"))
                    let nanoMS = (ProcessInfo.processInfo.systemUptime - startNano)*1000
                    for phrase in phrases.prefix(4) {
                        let clip = SyntheticClip()
                        let measurement = Measurement()
                        try await voice.render(phrase) { await clip.append($0); await measurement.consume($0) }
                        let bytes = await clip.pcm16()
                        let t = ProcessInfo.processInfo.systemUptime
                        let transcript = try nano.transcribe(bytes)
                        let delay = ProcessInfo.processInfo.systemUptime - t
                        var row = await measurement.result()
                        row["asr_ms"] = delay*1000
                        row["afterASR"] = Double(memory())
                        row["nano_load_ms"] = nanoMS
                        row["exactWords"] = phrase.lowercased().split(whereSeparator: { !$0.isLetter }) ==
                            transcript.lowercased().split(whereSeparator: { !$0.isLetter }) ? 1 : 0
                        results.append(row)
                        try JSONSerialization.data(withJSONObject: results).write(to: output, options: .atomic)
                    }
                    #else
                    for phrase in phrases + phrases.reversed() {
                        let measurement = Measurement()
                        try await voice.render(phrase) { await measurement.consume($0) }
                        results.append(await measurement.result())
                        try await Task.sleep(for: .milliseconds(100))
                    }
                    #endif
                    return try JSONSerialization.data(withJSONObject: ["load_ms":load*1000, "initial":before, "trials":results, "thermal":ProcessInfo.processInfo.thermalState.rawValue])
                }.value
                try values.write(to: output, options: .atomic)
            } catch { try? Data("failed".utf8).write(to: output) }
        }
        return true
    }
}
#endif
