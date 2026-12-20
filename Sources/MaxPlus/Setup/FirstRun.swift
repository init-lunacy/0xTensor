import SwiftUI

struct FirstRun: View {
    @Environment(Workspace.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var showModels = false
    @State private var presenting = true
    @State private var reveal = false
    private var setup: LocalSetup { store.setup }

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            RadialGradient(
                colors: [.iris.opacity(0.15), .clear], center: .top,
                startRadius: 0, endRadius: 540
            ).allowsHitTesting(false)
            ScrollView {
                VStack(spacing: 21) {
                    Bloom(size: 78, active: setup.running || presenting)
                        .scaleEffect(reduce || reveal ? 1 : 0.72)
                        .rotation3DEffect(.degrees(reduce || reveal ? 0 : -32), axis: (1, 0.3, 0))
                        .shadow(color: .iris.opacity(0.14), radius: 20, y: 8)
                    VStack(spacing: 8) {
                        Text(
                            setup.running
                                ? (setup.installed ? "Opening 0xTensor" : "Setting up 0xTensor")
                                : (setup.installed ? "Open 0xTensor" : "Choose your first model")
                        )
                        .font(.system(size: 31, weight: .bold, design: .rounded))
                        HStack(spacing: 12) {
                            Label(StudioHardware.chip, systemImage: "cpu")
                            Label(
                                "\(ProcessInfo.processInfo.physicalMemory >> 30) GB",
                                systemImage: "memorychip")
                            if let space = setup.available {
                                Label(space.diskLabel + " free", systemImage: "internaldrive")
                            }
                        }.foregroundStyle(.secondary).font(.callout)
                    }
                    if setup.running {
                        progress.transition(.opacity)
                    } else {
                        picker.transition(.opacity)
                    }
                }
                .padding(.vertical, 30).frame(width: 530)
                .opacity(reveal || reduce ? 1 : 0)
                .offset(y: reveal || reduce ? 0 : 14)
                .frame(maxWidth: .infinity)
                .animation(reduce ? nil : Motion.reveal, value: setup.running)
            }.defaultScrollAnchor(.center, for: .alignment)
        }.frame(minWidth: 730, minHeight: 620).tint(.iris)
            .sheet(isPresented: $showModels) { ModelBrowser() }
            .task {
                withAnimation(reduce ? nil : .spring(duration: 0.55, bounce: 0.08)) { reveal = true }
                try? await Task.sleep(for: .milliseconds(950))
                presenting = false
            }
            .onAppear { setup.appear(store) }
            .onReceive(
                NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            ) { _ in
                setup.appear(store)
            }
    }

    @ViewBuilder private var picker: some View {
        if !setup.installed {
            VStack(spacing: 10) {
                option(
                    .focus, "Max Plus",
                    "Calibrated for reasoning on Apple silicon. Includes the Heretic edits, which can reduce refusals.",
                    "cpu")
                option(
                    .imprint, "Swift Imprint",
                    "The original mixed-precision checkpoint. A useful baseline for comparing your own changes.",
                    "square.stack.3d.up")
            }
            VStack(spacing: 6) {
                Text("Swift Qwen4 · 35B-A3B   ·   Chat, vision, tools and tuning")
                    .font(.callout.weight(.medium))
                Text(
                    "One 29 GB download installs both profiles. You can switch later in Model Studio. Allow 48 GB of free space during setup."
                )
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Link(
                    "Model sources and licenses ↗",
                    destination: URL(
                        string: "https://github.com/init-lunacy/0xTensor/blob/main/THIRD_PARTY.md"
                    )!
                ).font(.callout)
            }.multilineTextAlignment(.center)
        }
        if let error = setup.error {
            Text(error).foregroundStyle(.orange).multilineTextAlignment(.center).textSelection(.enabled)
        } else if setup.insufficientMemory && !setup.installed {
            Text("The starter pair needs 32 GB. Browse Hugging Face to find a smaller model.")
                .multilineTextAlignment(.center)
        } else if setup.insufficientDisk && !setup.installed {
            Text(
                "Free up space to continue. Your Mac currently has \(bytes(setup.available ?? 0)) available."
            )
        } else if setup.paused {
            Text("Paused. Your downloads are saved on this Mac.").foregroundStyle(.secondary)
        }
        VStack(spacing: 15) {
            Button {
                setup.begin(store)
            } label: {
                Text(
                    setup.installed
                        ? "Try again" : setup.canResume ? "Resume setup" : "Download and start"
                )
                .fontWeight(.semibold).frame(minWidth: 205)
            }.buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
                .disabled(
                    store.catalog.busy
                        || (!setup.installed && (setup.insufficientMemory || setup.insufficientDisk)))
            Button {
                showModels = true
            } label: {
                Label(
                    store.catalog.pending != nil
                        ? "Resume model download" : "Browse Hugging Face models",
                    systemImage: "square.stack.3d.up")
            }.controlSize(.large)
            if setup.error != nil { RuntimeMaintenance() }
            HStack(spacing: 16) {
                Button("Use an existing installation…") { setup.chooseExisting(store) }
                Button("Explore offline") { setup.offline = true }
            }.buttonStyle(.link)
        }
    }

    private func option(_ model: Weights, _ title: String, _ detail: String, _ symbol: String)
        -> some View
    {
        let selected = setup.choice == model
        return Button {
            withAnimation(reduce ? nil : Motion.touch) { setup.choice = model }
        } label: {
            HStack(spacing: 15) {
                Image(systemName: symbol).font(.title2).foregroundStyle(Color.iris)
                    .frame(width: 39, height: 39).background(
                        Color.iris.opacity(0.1), in: .rect(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(detail).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title2).foregroundStyle(selected ? Color.iris : .secondary)
                    .contentTransition(.symbolEffect(.replace))
            }.padding(16)
                .background(.regularMaterial, in: .rect(cornerRadius: 16))
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(
                            selected ? Color.iris : .secondary.opacity(0.2), lineWidth: selected ? 2 : 1)
                )
        }.buttonStyle(SoftButton(radius: 16)).accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var progress: some View {
        VStack(spacing: 14) {
            Text(setup.event?.message ?? "Getting ready…").font(.headline)
            if let event = setup.event, let fraction = event.fraction {
                ProgressView(value: fraction)
                HStack {
                    Text(event.file ?? "Verified").lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text("\(bytes(event.completed ?? 0)) of \(bytes(event.total ?? 0))")
                        .monospacedDigit()
                }.font(.caption).foregroundStyle(.secondary)
                if !setup.installed && !store.catalog.downloading {
                    Button("Pause download") { setup.cancel() }
                }
            } else {
                ProgressView().controlSize(.small)
                if let file = setup.event?.file { Text(file).font(.caption).foregroundStyle(.secondary) }
            }
        }.padding(28).background(.regularMaterial, in: .rect(cornerRadius: 20))
    }

    private func bytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }
}
