import CoreImage.CIFilterBuiltins
import SwiftUI

extension PhoneHost {
    enum Stage: Equatable {
        case off, waiting, scan, verify, finishing, ready, connected

        var label: String {
            switch self {
            case .off: "Connect iPhone"
            case .waiting: "Waiting for Wi-Fi"
            case .scan: "Scan with iPhone"
            case .verify: "Check both screens"
            case .finishing: "Securing connection"
            case .ready: "Waiting for iPhone"
            case .connected: "iPhone connected"
            }
        }

        var icon: String {
            switch self {
            case .off, .ready: "iphone"
            case .waiting: "wifi.exclamationmark"
            case .scan: "qrcode"
            case .verify: "number"
            case .finishing: "lock"
            case .connected: "iphone.gen3.radiowaves.left.and.right"
            }
        }
    }

    var stage: Stage {
        if connected { return .connected }
        if finishingPairing { return .finishing }
        if verification != nil { return .verify }
        guard available else { return listening ? .waiting : .off }
        return invitation == nil ? .ready : .scan
    }
}

struct PhoneConnection: View {
    @Environment(\.tensorTheme) private var ui
    let host: PhoneHost
    let canEnable: Bool
    let enable: () -> Void

    private var mark: DeviceLinkMark.State {
        switch host.stage {
        case .finishing, .waiting: .linking
        case .connected, .verify: .verified
        default: .idle
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                DeviceLinkMark(state: mark,
                               reduced: ui.motion.reduced, size: 20)
                    .foregroundStyle(ui.accent)
                Spacer()
                if let end = host.deadline {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        Text(Self.remaining(until: end)).monospacedDigit().font(.callout)
                            .accessibilityLabel("Code expires in \(Self.remaining(until: end))")
                    }
                } else {
                    Label("Local Wi-Fi", systemImage: "wifi").font(.callout)
                }
            }.foregroundStyle(InterfaceTheme.muted)
            HStack(alignment: .center, spacing: 18) {
                if host.stage == .scan, let grant = host.invitation {
                    PairingImage(grant: grant).transition(.identity)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(host.stage.label).font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    guidance
                    if let issue = host.issue {
                        Label(issue, systemImage: "exclamationmark.triangle").fontWeight(.medium)
                    }
                    HStack {
                        if host.stage == .verify {
                            Button("Codes match") { host.approve() }.buttonStyle(PrimaryAction())
                            Button("Cancel") { host.pause() }
                        } else if host.listening && !host.finishingPairing {
                            Button(host.invitation == nil ? "Pause sharing" : "Cancel pairing") {
                                host.pauseByUser()
                            }
                        } else if !host.listening {
                            Button("Enable sharing", action: enable)
                                .buttonStyle(PrimaryAction()).disabled(!canEnable)
                        }
                    }.padding(.top, 4)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .fixedSize(horizontal: false, vertical: true)
            .animation(ui.motion.travel, value: host.stage)
        }
        .foregroundStyle(InterfaceTheme.ink)
        .padding(18)
        .tensorSurface(.tile, fill: InterfaceTheme.rail, border: ui.border)
    }

    @ViewBuilder private var guidance: some View {
        switch host.stage {
        case .off:
            Text("Keep both devices on the same Wi-Fi. Enable sharing to show a code or reconnect your paired iPhone.")
            Text("One iPhone can read saved chats. Temporary chats, files and notes stay here.")
                .font(.callout)
            if !canEnable { Text("Finish opening your library to start pairing.") }
        case .waiting:
            if host.issue == nil { Text("Allow Local Network access on this Mac.") }
        case .scan:
            Text("Open 0xTensor on your iPhone, unlock it and tap Scan Mac code.")
            Text("Keep this code private. Compare the six digits before you approve.").font(.callout)
        case .verify:
            if let code = host.verification { LinkDigits(code: code).transition(.identity) }
            Text("Approve only if these six digits match the ones on your iPhone.")
        case .finishing:
            Text("Keep both apps open while the pairing key is saved.")
        case .ready:
            Text("Open 0xTensor on your paired iPhone and unlock it. Keep this Mac awake and on the same Wi-Fi.")
        case .connected:
            Label("Encrypted connection", systemImage: "lock")
            Text("Open a saved chat here to pick it up on iPhone. Review access below.").font(.callout)
        }
    }

    static func remaining(until end: ContinuousClock.Instant, now: ContinuousClock.Instant = .now) -> String {
        let delta = now.duration(to: end).components
        let seconds = max(0, delta.seconds + (delta.attoseconds > 0 ? 1 : 0))
        return String(format: "%lld:%02lld", seconds / 60, seconds % 60)
    }
}

private struct PairingImage: View {
    let grant: PhoneGrant
    var body: some View {
        let qr = CIFilter.qrCodeGenerator()
        let _ = qr.message = Data(grant.invitation.utf8)
        if let image = qr.outputImage, let code = CIContext().createCGImage(image, from: image.extent) {
            Image(decorative: code, scale: 1).interpolation(.none).resizable().frame(width: 160, height: 160)
                .padding(16).background(.white, in: .rect(cornerRadius: 9)).privacySensitive()
                .accessibilityLabel("Pairing QR code")
        } else {
            Text("Couldn’t draw the code. Cancel pairing and try again.")
        }
    }
}
