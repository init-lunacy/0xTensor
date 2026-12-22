import SwiftUI

struct FirstRun: View {
    @Environment(\.tensorTheme) private var ui
    @Environment(Workspace.self) private var store
    @State private var showModels = false
    @State private var reveal = false
    private var setup: LocalSetup { store.setup }

    var body: some View {
        ZStack {
            InterfaceTheme.canvas
            ScrollView {
                VStack(spacing: ui.layout.group) {
                    if setup.running {
                        MatrixMark(setup.event?.fraction == nil ? .loading : .download,
                                   scale: .feature, value: setup.event?.fraction ?? 0).frame(height:54)
                    } else {
                        PrecisionBloom(size:72,textured:!store.catalog.busy)
                    }
                    VStack(spacing: ui.layout.small) {
                        Text(
                            setup.running
                                ? (setup.installed ? "Opening 0xTensor" : "Setting up 0xTensor")
                                : (setup.installed ? "Open 0xTensor" : "Choose your first model")
                        )
                        .font(.system(size: ui.type.onboarding, weight: .semibold))
                        HStack(spacing: ui.layout.inset) {
                            Label(StudioHardware.chip, systemImage: "cpu")
                            Label(
                                "\(ProcessInfo.processInfo.physicalMemory >> 30) GB",
                                systemImage: "memorychip")
                            if let space = setup.available {
                                Label(space.diskLabel + " free", systemImage: "internaldrive")
                            }
                        }.foregroundStyle(InterfaceTheme.muted).font(.callout)
                    }
                    Group {
                        if setup.running { progress } else { picker }
                    }.animation(ui.motion.unfold, value: setup.running)
                    if !setup.installed {
                        Label("Once chat is ready, choose Connect iPhone in the sidebar.",
                              systemImage: "iphone")
                            .font(.callout).foregroundStyle(InterfaceTheme.muted)
                    }
                }
                .padding(.vertical, 20).frame(width: 530)
                .opacity(reveal || ui.motion.reduced ? 1 : 0)
                .offset(y: reveal || ui.motion.reduced ? 0 : 14)
                .frame(maxWidth: .infinity)
            }.defaultScrollAnchor(.center, for: .alignment)
        }.frame(minWidth: 730, minHeight: 620).tint(ui.accent)
            .sheet(isPresented: $showModels) { ModelBrowser() }
            .task {
                withAnimation(ui.motion.onboarding) { reveal = true }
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
            VStack(spacing: ui.layout.gap) {
                option(
                    .focus, "Max Plus",
                    "Tuned for reasoning on this Mac. Includes Heretic edits that can reduce refusals.",
                    "cpu")
                option(
                    .imprint, "Swift Imprint",
                    "The original model, useful for comparing speed and accuracy with Max Plus.",
                    "square.stack.3d.up")
            }
            VStack(spacing: ui.layout.tight) {
                Text("Swift Qwen4 · 35B-A3B   ·   Chat, vision and local tools")
                    .font(.callout.weight(.medium))
                Text(
                    "Both profiles share one 29 GB download. Allow 48 GB free for setup. Chat immediately after setup."
                )
                .foregroundStyle(InterfaceTheme.muted).fixedSize(horizontal: false, vertical: true)
                Link(
                    "Model sources and licenses ↗",
                    destination: URL(
                        string: "https://github.com/init-lunacy/0xTensor/blob/main/THIRD_PARTY.md"
                    )!
                ).font(.callout)
            }.multilineTextAlignment(.center)
        }
        if store.catalog.switching {
            Text(store.catalog.status).foregroundStyle(.secondary)
        } else if let error = setup.error ?? store.catalog.issue {
            Text(error).foregroundStyle(.orange).multilineTextAlignment(.center).textSelection(.enabled)
        } else if setup.insufficientMemory && !setup.installed {
            Text("The starter pair needs 32 GB. Browse Hugging Face to find a smaller model.")
                .multilineTextAlignment(.center)
        } else if setup.insufficientDisk && !setup.installed {
            Text(
                "Free up space to continue. Your Mac currently has \(bytes(setup.available ?? 0)) available."
            )
        } else if setup.paused {
            Text("Paused. Your downloads are saved on this Mac.").foregroundStyle(InterfaceTheme.muted)
        }
        VStack(spacing: 15) {
            Button {
                setup.begin(store)
            } label: {
                Text(
                    setup.installed
                        ? "Try again" : setup.canResume ? "Resume setup" : setup.choice == .focus ? "Download and start Max Plus" : "Download and start Swift Imprint"
                )
                .fontWeight(.semibold).frame(minWidth: 205)
            }.buttonStyle(PrimaryAction()).controlSize(.large).keyboardShortcut(.defaultAction)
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
            HStack(spacing: ui.layout.section) {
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
            withAnimation(ui.motion.touch) { setup.choice = model }
        } label: {
            HStack(spacing:ui.layout.inset) {
                Image(systemName: symbol).font(.title2).foregroundStyle(ui.accent)
                    .frame(width: 32, height: 32).background(
                        ui.accent.opacity(0.1), in: .rect(cornerRadius: ui.corner(.tile)))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(detail).font(.callout).foregroundStyle(InterfaceTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title2).foregroundStyle(selected ? ui.accent : .secondary)
                    .contentTransition(ui.motion.reduced ? .identity : .symbolEffect(.replace))
            }.padding(ui.layout.section)
                .background(InterfaceTheme.rail, in: .rect(cornerRadius: ui.corner(.surface)))
                .overlay(
                    RoundedRectangle(cornerRadius: ui.corner(.surface))
                        .stroke(
                            selected ? ui.accent : .secondary.opacity(0.2), lineWidth: selected ? 2 : 1)
                )
        }.buttonStyle(SoftButton(.surface)).accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var progress: some View {
        VStack(spacing: ui.layout.padding) {
            Text(setup.event?.message ?? "Getting ready…").font(.headline)
            if let event = setup.event, let fraction = event.fraction {
                ProgressView(value: fraction)
                HStack {
                    Text(event.file ?? "Verified").lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text("\(bytes(event.completed ?? 0)) of \(bytes(event.total ?? 0))")
                        .monospacedDigit()
                }.font(.caption).foregroundStyle(InterfaceTheme.muted)
                if !setup.installed && !store.catalog.downloading {
                    Button("Pause download") { setup.cancel() }
                }
            } else {
                ProgressView().controlSize(.small)
                if let file = setup.event?.file { Text(file).font(.caption).foregroundStyle(InterfaceTheme.muted) }
            }
        }.padding(28).background(InterfaceTheme.rail, in: .rect(cornerRadius: ui.corner(.setup)))
    }

    private func bytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }
}
