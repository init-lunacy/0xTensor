import SwiftUI

struct LivePanel: View {
    let transport: any LiveTransport
    let model: String
    let binding: String
    let route: String
    let thread: UUID?
    let last: UUID?
    let temporary: Bool
    let tint: Color
    let finished: (UUID?) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scene
    @State private var call = LiveSession()
    @AppStorage("live.voice") private var voice = LiveVoice.phonon
    @AppStorage("live.adaptive") private var adaptive = true
    @AppStorage("live.phoneInput") private var phoneInput = false
    @AppStorage("live.pause") private var pause = 640
    @AppStorage("live.phoneRendering") private var allowPhone = true

    #if os(iOS) && canImport(TensorPhonon)
    @State private var testing = false
    #endif

    private var running: Bool { call.active || call.opening }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Label("Live voice", systemImage: "waveform").font(.headline)
                Spacer()
                Label("Local", systemImage: "lock.fill").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Button { end() } label: { Image(systemName: "xmark").frame(width: 32, height: 32) }
                    .buttonStyle(.plain).accessibilityLabel("Close live voice")
            }
            #if os(iOS)
            ViewThatFits(in: .vertical) {
                content
                ScrollView { content.frame(maxWidth: .infinity) }
            }
            #else
            content
            #endif
            if running {
                HStack(spacing: 20) {
                    control(call.muted ? "mic.slash.fill" : "mic.fill", call.muted ? "Unmute" : "Mute",
                            action: call.toggleMute).disabled(!call.active)
                    control("phone.down.fill", "End", endCall: true, action: end)
                    control("forward.end.fill", "Interrupt", action: call.interrupt)
                        .disabled(!call.canInterrupt).opacity(call.canInterrupt ? 1 : 0.4)
                }
            } else {
                Button {
                    call.start(using: transport, open: .open(thread: thread, last: last, model: binding,
                                                             route: route, voice: voice), pauseMS: pause, allowPhone: allowPhone, adaptive: adaptive, phoneInput: phoneInput)
                } label: {
                    Label(call.closing ? "Ending call…" : call.failure == nil ? "Start voice" : "Try again",
                          systemImage: call.closing ? "phone.down" : call.failure == nil ? "waveform" : "arrow.clockwise")
                        .font(.headline).padding(.horizontal, 25).frame(height: 46)
                        .foregroundStyle(.background).background(.primary, in: Capsule())
                }.buttonStyle(.plain)
                    .disabled(call.closing)
                    .opacity(call.closing ? 0.55 : 1)
            }
        }
        .padding(24).tint(tint)
        #if os(iOS) && canImport(TensorPhonon)
        .sheet(isPresented: $testing) {
            HandoffTestView(link: transport, model: binding, route: route)
        }
        #endif
        #if os(macOS)
        .frame(width: 476, height: 580)
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidSleepNotification)) { _ in end() }
        .onReceive(DistributedNotificationCenter.default().publisher(for: .init("com.apple.screenIsLocked"))) { _ in end() }
        #endif
        .animation(reduced ? nil : .easeOut(duration: 0.2), value: running)
        .animation(reduced ? nil : .easeOut(duration: 0.16), value: call.status)
        .privacySensitive()
        .onDisappear { call.stop(); finished(call.thread) }
        .onChange(of: scene) { _, value in
            #if os(iOS)
            if value == .background || (value == .inactive && call.active) { end() }
            #endif
        }
    }

    private var content: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 4)
            BloomSignal(active: running, listening: call.recording, speaking: call.speaking,
                        thinking: call.status == "Thinking" || call.status == "Transcribing",
                        level: call.level, ink: tint, reduced: reduced)
                .frame(minHeight: call.notice == nil ? 110 : 62, idealHeight: 164, maxHeight: 202)
            VStack(spacing: 5) {
                Text(call.closing ? "Ending call" : call.failure == nil ? call.status : "Voice unavailable")
                    .font(.title2.weight(.medium)).contentTransition(.opacity)
                Text(model + " · Nano").font(.caption).lineLimit(1).foregroundStyle(.secondary)
                #if os(iOS)
                if call.active {
                    VoicePill(state: call.presence)
                }
                #endif
            }
            if running {
                VStack(spacing: 9) {
                    if !call.heard.isEmpty { Text(call.heard).foregroundStyle(.secondary).lineLimit(2) }
                    Text(call.answer.isEmpty ? "Speak naturally. You can interrupt at any time." : call.answer)
                        .lineLimit(4).truncationMode(.head)
                }.multilineTextAlignment(.center).frame(maxWidth: 440, minHeight: 76)
                if call.recording {
                    Button("Finish speaking") { call.finishPhrase() }.buttonStyle(.plain)
                } else {
                    Text(voice.name).font(.caption).foregroundStyle(.secondary)
                }
            } else {
                VStack(spacing: 12) {
                    Picker("Voice", selection: $voice) {
                        ForEach(LiveVoice.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                    #if os(iOS) && canImport(TensorPhonon)
                    if voice == .phonon {
                        Toggle(isOn: $allowPhone) {
                            Label("Use iPhone for voice", systemImage: "iphone")
                                .font(.subheadline.weight(.medium))
                        }
                        Text(allowPhone ? "Your Mac answers. This iPhone makes the voice when available."
                                        : "Your Mac generates the voice and sends audio here.")
                            .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                        if allowPhone && thread == nil {
                            Button("Test handoff", systemImage: "arrow.right.arrow.left") { testing = true }
                            Text("Runs silently and saves a synthetic question in this new chat.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    #endif
                    #if os(iOS)
                    if PhoneNano.installed {
                        Toggle("Prefer iPhone Nano", isOn: $phoneInput)
                        Text("If unavailable, voice audio goes to your paired Mac.").font(.caption).foregroundStyle(.secondary)
                    }
                    #endif
                    Toggle("Adapt to my pauses", isOn: $adaptive)
                    Text("Pause before replying").font(.caption).foregroundStyle(.secondary)
                    Picker("Pause", selection: $pause) {
                        Text("Quick").tag(440)
                        Text("Natural").tag(640)
                        Text("Patient").tag(1050)
                    }.pickerStyle(.segmented)
                }.frame(maxWidth: 350)
                Text(consent).font(.callout).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 390)
            }
            if let notice = call.notice {
                VStack(spacing: 6) {
                    Text(notice).font(.callout).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    if call.failure?.stage == .microphone {
                        #if os(iOS)
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            Link("Open Settings", destination: url)
                        }
                        #else
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                            Link("Open Microphone Settings", destination: url)
                        }
                        #endif
                    }
                }
                .padding(10)
                .background(.orange.opacity(0.1), in: .rect(cornerRadius: 12))
                .accessibilityElement(children: .contain)
            }
            Spacer(minLength: 4)
        }
    }

    private var consent: String {
        #if os(iOS)
        let input = "Spoken turns go to your paired Mac over encrypted Wi-Fi."
        #else
        let input = "Speech is processed on this Mac."
        #endif
        return input + (temporary ? " This chat stays temporary." : " Each turn is sent automatically and saved in this chat.")
    }

    private func control(_ icon: String, _ title: String, endCall: Bool = false,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 19, weight: .medium))
                    .frame(width: 50, height: 50)
                    .background(endCall ? Color.red : Color.primary.opacity(0.08), in: Circle())
                    .foregroundStyle(endCall ? Color.white : Color.primary)
                Text(title).font(.caption)
            }.frame(minWidth: 65)
        }.buttonStyle(.plain)
    }

    private func end() { call.stop(); dismiss() }
}

#if os(iOS)
private struct VoicePill: View {
    let state: VoicePresence
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let mic = state.muted ? "Mic muted" : "Mic on"
        let idle = state.phase == .listening || state.phase == .hearing
        HStack(spacing: 8) {
            Bloom(size: 16).foregroundStyle(state.ink)
            Text(idle ? "Local · " + mic : state.label).contentTransition(.opacity)
                .lineLimit(2).multilineTextAlignment(.center)
            Image(systemName: state.symbol).foregroundStyle(state.ink)
                .frame(width: 18).contentTransition(.symbolEffect(.replace))
            if !idle && state.muted { Image(systemName: "mic.slash.fill").foregroundStyle(.secondary) }
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 13).padding(.vertical, 8)
        .background(Color(white: 0.07), in: Capsule())
        .environment(\.colorScheme, .dark)
        .animation(reduced ? nil : .easeInOut(duration: 0.18), value: state)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(idle ? mic : state.label + ", " + mic)
    }
}
#endif

private struct BloomSignal: View {
    let active, listening, speaking, thinking: Bool
    let level: Double
    let ink: Color
    let reduced: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1/24, paused: reduced || !(speaking || thinking))) { tick in
            let t = reduced ? 0 : tick.date.timeIntervalSinceReferenceDate
            let pulse = speaking ? 0.055 * sin(5*t) : listening ? level * 0.14 : 0
            ZStack {
                Circle().stroke(ink.opacity(active ? 0.14 : 0.06), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [0.1, 6]))
                    .scaleEffect(0.86 + pulse)
                PetalField(ink: ink).padding(24)
                    .rotationEffect(.degrees(thinking && !reduced ? t.truncatingRemainder(dividingBy: 7) * 360/7 : 0))
                    .scaleEffect(reduced ? 1 : 1 + pulse)
                if active && !reduced {
                    Circle().trim(from: 0, to: max(0.005, min(1, level)))
                        .stroke(ink.opacity(0.75), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90)).scaleEffect(0.94)
                }
            }.aspectRatio(1, contentMode: .fit)
        }.accessibilityHidden(true)
    }
}
