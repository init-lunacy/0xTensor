import CryptoKit
import Foundation
import Testing

@testable import MaxPlus

@Test func portOwnershipPreservesRolesAndRejectsAmbiguity() throws {
    let engine = ["p5", "u501", "f3", "n127.0.0.1:8864"]
    let router = ["p6", "u501", "f6", "n127.0.0.1:8863"]
    let owners = try Listener.listenerOwners(engine + router, uid: 501)
    #expect(owners.engine == 5 && owners.router == 6)
    for invalid in [
        router, engine + engine, engine + router + ["n*:8864"],
        engine + ["p5", "u501", "n127.0.0.1:8863"],
        engine + ["p6", "u502", "n127.0.0.1:8863"],
        engine + ["p6", "n127.0.0.1:8863"],
    ] {
        #expect(throws: AppFailure.self) { try Listener.listenerOwners(invalid, uid: 501) }
    }
}

@Test func installationManifestMatchesTheSelectedService() throws {
    for path in [LocalInstallation.core, LocalInstallation.full] {
        #expect(RuntimeIntegrity.backend(at: path) == "ManagedBackend")
    }
    #expect(RuntimeIntegrity.backend(at: .temporaryDirectory) == "Backend")
    #expect(
        try Profile().guardianArguments(at: .temporaryDirectory) == ["Start Heretic Max Plus.command"])
    var turn = Turn(question: "test", mode: .local, effort: .none)
    turn.answer = " \n "
    #expect(throws: AppFailure.self) { try ChatClient.finish(turn, elapsed: 1, purpose: .chat) }
    #expect(try ChatClient.finish(turn, elapsed: 1, purpose: .benchmark).state == .failed)
}

private func fixtureProfile(_ backend: StudioBackend) -> Profile {
    if backend == .stock || backend == .tuned {
        let weights: Weights = backend == .stock ? .imprint : .focus
        var profile = Profile(
            weights: weights, runtime: backend == .stock ? .stock : .tuned, routing: .apex)
        profile.deployment = Deployment(source: .installed(weights), backend: backend)
        return profile
    }
    let gguf = backend == .llama
    let asset = ModelAsset(
        id: String(repeating: "a", count: 64), family: gguf ? "GGUF" : "MLX-LM",
        gguf: gguf, splash: false, nvfp4: false, recurrent: false)
    var profile = Profile(routing: .apex)
    profile.deployment = Deployment(source: .imported(asset), backend: backend)
    return profile
}

/// Run only with both app ports free. The fixture home supplies a verified pack and two small models.
/// Only the checkpoint path is substituted. Swift, both zsh scripts, the provider, router, status
/// decoder, ChatClient and the policy evidence verifier are the same ones used during tuning.
@Test(.enabled(if: ProcessInfo.processInfo.environment["TENSOR_LAUNCH_FIXTURES"] != nil))
func packagedProviderLaunch() async throws {
    let env = ProcessInfo.processInfo.environment
    let home = URL(filePath: try #require(env["TENSOR_LAUNCH_FIXTURES"])).resolvingSymlinksInPath()
    let fixtureRoot = home.appending(path: "Service").resolvingSymlinksInPath()
    let guardian = URL(filePath: try #require(env["TENSOR_RESOURCES"])).appending(path: "Guardian.zsh")
    let vault = Vault(folder: home, key: SymmetricKey(size: .bits256))
    var backends = [StudioBackend.mlxLM, .llama]
    if env["TENSOR_TEST_STARTERS"] == "1" { backends += [.stock, .tuned] }
    for backend in backends {
        try #require(try Listener.hasListener() == false)
        let profile = fixtureProfile(backend)
        let imported = profile.deployment?.source.asset != nil
        let root = imported ? fixtureRoot : LocalInstallation.full
        if !imported { try profile.verifyModel(at: root) }
        var args = try profile.guardianArguments(at: root)
        try #require(args.first == "--profile")
        if imported {
            args[1] = home.appending(path: backend == .llama ? "model.gguf" : "model").path
        }
        let process = Process()
        process.currentDirectoryURL = root
        process.executableURL = URL(filePath: "/bin/zsh")
        process.arguments = ["-f", guardian.path] + args
        process.environment = profile.launchEnvironment(home: home.path)
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        defer {
            if process.isRunning { process.terminate() }
            process.waitUntilExit()
        }
        for _ in 0..<340 {
            if !process.isRunning { break }
            if (try? Listener.verify(at: root, runtime: profile.runtime)) != nil { break }
            try await Task.sleep(for: .milliseconds(500))
        }
        try #require(process.isRunning, "Guardian exited for \(backend.label)")
        try Listener.verify(at: root, runtime: profile.runtime)
        try await Listener.confirm()
        let stats = try await EngineStats.read()
        #expect(stats.maximum_context_tokens == (imported ? 8192 : 65536))
        #expect(stats.active_requests?.isEmpty == true)
        var plan = RequestPlan(
            turns: [],
            current: Turn(question: "What is the capital of France?", mode: .local, effort: .none))
        plan.runtime = profile.runtime
        plan.studioSeed = 271828
        var trial = profile
        trial.routing = .greedy
        plan.studioProfile = trial
        let reply = try await ChatClient.generate(plan, vault: vault, root: root)
        let trace = try #require(reply.studioTrace)
        #expect(trace.valid && trace.policy == trial.routing.rawValue)
        #expect((trace.allowance ?? 100) == (trial.deployment?.allowance ?? 100))
        #expect(trace.concise == (trial.deployment?.concise == true))
        #expect(trace.effort == Effort.none.rawValue)
        #expect(reply.state == .complete)
        if !imported { #expect(reply.answer.lowercased().contains("paris")) }
        process.terminate()
        try await Listener.waitForShutdown(of: process)
        print("\(backend.label) · verified policy and \(reply.answer.count) characters")
    }
    try #require(try Listener.hasListener() == false)
}

@Test func legacyProfileAndCalibratedKeysAreDistinct() throws {
    let old = try JSONDecoder().decode(
        Profile.self, from: Data(#"{"weights":"focus","runtime":"tuned","compactKV":false}"#.utf8))
    #expect(old == Profile())
    #expect(old.key == "focus-tuned-int8")
    #expect(Profile(routing: .apex).key != old.key)
    #expect(Profile(routing: .apex).key != Profile(routing: .greedy).key)
    #expect(Profile(weights: .apex32, routing: .apex).key != Profile(routing: .apex).key)
}
