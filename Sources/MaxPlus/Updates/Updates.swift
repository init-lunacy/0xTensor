import AppKit
import SwiftUI

#if canImport(Sparkle)
    import Sparkle
#endif

struct TensorRelease: Decodable, Sendable {
    struct Asset: Decodable, Sendable {
        let name: String
        let size: Int64
    }
    let tag_name: String
    let prerelease: Bool
    let draft: Bool
    let body: String?
    let assets: [Asset]

    var image: Asset? { assets.first { $0.name == "0xTensor.dmg" && $0.size > 0 } }
    var url: URL { Updates.releases.appending(path: "tag/" + tag_name) }

    static func newest(in releases: [Self], preview: Bool, installed: String) -> Self? {
        releases.filter {
            !$0.draft && (preview || !$0.prerelease) && $0.image != nil
                && $0.tag_name.wholeMatch(of: /v[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9.-]+)?/) != nil
                && String($0.tag_name.dropFirst()).compare(installed, options: .numeric)
                    == .orderedDescending
                && !$0.tag_name.hasPrefix("v" + installed + "-")
        }.max { $0.tag_name.compare($1.tag_name, options: .numeric) == .orderedAscending }
    }
}

/// Unsigned builds offer a release link only. Sparkle owns all in-place replacements.
@MainActor @Observable final class Updates: NSObject {
    nonisolated static let releases = URL(string: "https://github.com/init-lunacy/0xTensor/releases")!
    private(set) var checking = false
    private(set) var available: TensorRelease?
    private(set) var message: String?
    @ObservationIgnored weak var workspace: Workspace?
    @ObservationIgnored private var scheduled: Task<Void, Never>?
    #if canImport(Sparkle)
        @ObservationIgnored private var controller: SPUStandardUpdaterController?
    #endif
    var trusted: Bool {
        #if canImport(Sparkle)
            controller != nil
        #else
            false
        #endif
    }
    var busy: Bool {
        guard let workspace else { return true }
        return workspace.busy || workspace.voice.active || workspace.importing
            || workspace.setup.running || workspace.live.active || workspace.voice.transcription.running
            || workspace.changingEngine || workspace.recoveryIssue != nil
            || workspace.engine.loading || workspace.catalog.busy
            || workspace.hasPendingSave
    }

    func attach(to store: Workspace) {
        guard workspace == nil else { return }
        workspace = store
        #if canImport(Sparkle)
            if Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil {
                controller = SPUStandardUpdaterController(
                    startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
            }
        #endif
        scheduled = Task { [weak self] in
            while !Task.isCancelled {
                if UserDefaults.standard.bool(forKey: "tensorAutoCheck") {
                    await self?.check(interactive: false)
                }
                try? await Task.sleep(for: .seconds(86400))
            }
        }
    }

    func check(interactive: Bool = true) async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        message = nil
        available = nil
        let preview = UserDefaults.standard.bool(forKey: "tensorPreview")
        let session = PrivateHTTP.session(loopback: false, request: 20, resource: 40)
        defer { session.invalidateAndCancel() }
        do {
            let url = URL(
                string: "https://api.github.com/repos/init-lunacy/0xTensor/releases?per_page=25")!
            let (stream, response) = try await session.bytes(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw URLError(.badServerResponse)
            }
            let data = try await PrivateHTTP.read(
                stream, response: response, limit: 2 << 20, overflow: URLError(.dataLengthExceedsMaximum)
            )
            let releases = try JSONDecoder().decode([TensorRelease].self, from: data)
            guard preview == UserDefaults.standard.bool(forKey: "tensorPreview") else { return }
            let version =
                Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
                ?? "0.0.0"
            available = TensorRelease.newest(in: releases, preview: preview, installed: version)
            if available == nil {
                message = "You’re up to date."
            } else if !interactive {
                workspace?.toast("An update is available in Settings → About")
                #if canImport(Sparkle)
                    if signedFeed && !busy
                        && UserDefaults.standard.bool(forKey: "tensorBackgroundDownloads")
                    {
                        controller?.updater.automaticallyDownloadsUpdates = true
                        controller?.updater.checkForUpdatesInBackground()
                    }
                #endif
            }
        } catch {
            message = "Couldn’t check GitHub. Try again when you’re online."
        }
    }

    var signedFeed: Bool {
        trusted && available?.assets.contains(where: { $0.name == "appcast.xml" }) == true
    }
    func review() {
        #if canImport(Sparkle)
            if signedFeed, let controller {
                guard !busy else { return }
                controller.updater.automaticallyDownloadsUpdates = UserDefaults.standard.bool(
                    forKey: "tensorBackgroundDownloads")
                controller.checkForUpdates(nil)
                return
            }
        #endif
        NSWorkspace.shared.open(available?.url ?? Self.releases)
    }
}

#if canImport(Sparkle)
    extension Updates: SPUUpdaterDelegate {
        func feedURLString(for updater: SPUUpdater) -> String? {
            guard let release = available, signedFeed else { return nil }
            return Self.releases.appending(path: "download/\(release.tag_name)/appcast.xml")
                .absoluteString
        }

        func updater(
            _ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
            untilInvokingBlock installHandler: @escaping () -> Void
        ) -> Bool {
            guard busy else { return false }
            Task {
                while busy { try? await Task.sleep(for: .seconds(1)) }
                installHandler()
            }
            return true
        }
    }
#endif

struct UpdateSettings: View {
    @Environment(\.tensorTheme) private var ui
    @Environment(Workspace.self) private var store
    @AppStorage("tensorPreview") private var preview = false
    @AppStorage("tensorAutoCheck") private var automatic = false
    @AppStorage("tensorBackgroundDownloads") private var downloads = false
    private var updates: Updates { store.updates }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Label("Software updates", systemImage: "arrow.triangle.2.circlepath").font(.headline)
                Spacer()
                Picker("Channel", selection: $preview) {
                    Text("Stable").tag(false)
                    Text("Preview").tag(true)
                }.labelsHidden().fixedSize().disabled(updates.checking)
                    .onChange(of: preview) { Task { await updates.check() } }
            }
            Toggle("Check GitHub on launch and daily", isOn: $automatic).toggleStyle(PrecisionSwitch())
            if updates.trusted {
                Toggle("Download signed app updates in the background", isOn: $downloads).toggleStyle(PrecisionSwitch())
                    .disabled(!automatic)
            }
            if let release = updates.available, let image = release.image {
                Text(
                    "\(release.tag_name)  ·  \(ByteCountFormatter.string(fromByteCount: image.size, countStyle: .file))"
                ).bold()
                Text(String((release.body ?? "").prefix(400))).font(.callout).textSelection(.enabled)
                Button(updates.signedFeed ? "Review and update…" : "View release on GitHub ↗") {
                    updates.review()
                }
                .disabled(updates.signedFeed && updates.busy)
                if updates.signedFeed && updates.busy {
                    Text("Finish active work before updating.").font(.caption)
                }
            }
            HStack {
                Button("Check for Updates…") { Task { await updates.check() } }.disabled(
                    updates.checking)
                if updates.checking { ProgressView().controlSize(.small) }
                if let message = updates.message {
                    Text(message).font(.callout).foregroundStyle(.secondary)
                }
            }
            Text(
                updates.trusted
                    ? "Model downloads are managed separately."
                    : "This build uses manual app updates. Installed models stay on your Mac."
            )
            .font(.caption).foregroundStyle(.secondary)
        }.padding(ui.layout.section).tensorSurface(.surface, fill: ui.mist).frame(maxWidth: 460)
    }
}
