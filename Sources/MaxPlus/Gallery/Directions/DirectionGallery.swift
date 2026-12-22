#if DEBUG
    import SwiftUI

    struct DirectionGallery: View {
        @State var direction = GalleryVariant.bloom
        @State var session = DirectionSession()
        @State private var components = false
        @State private var drag: CGFloat = 0
        @Environment(\.colorScheme) private var barScheme
        @State private var info = false
        @State private var inspector = false
        @Environment(\.accessibilityReduceMotion) private var systemReduced

        var body: some View {
            let style = DirectionStyle(
                direction: direction.workspace, dark: session.dark,
                reduced: session.reduced || systemReduced)
            VStack(spacing: 0) {
                controls
                LabRule()
                if components {
                    InterfaceGallery()
                } else {
                    HStack(spacing: 0) {
                        SampleRail().frame(
                            width: RailDivider.bounded((session.railWidth ?? style.width) + drag)
                        ).background(
                            style.rail
                        )
                        .overlay(alignment: .trailing) {
                            RailDivider(
                                width: Binding(
                                    get: { session.railWidth ?? style.width },
                                    set: { session.railWidth = $0 }), translation: $drag,
                                baseline: style.width
                            ).offset(x: 3)
                        }
                        Rectangle().fill(style.line).frame(width: 1)
                        VStack(spacing: 0) {
                            SampleHeader(inspector: $inspector)
                            Group {
                                switch session.page {
                                case .chat: SampleConversation(variant: direction)
                                case .settings: SamplePreferences()
                                }
                            }.frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .overlay(alignment: .top) {
                        if session.alertVisible {
                            SampleAlert().padding(.top, 8).transition(.identity)
                        }
                    }
                    .foregroundStyle(style.ink)
                    .background(style.canvas)
                    .tint(style.accent)
                }
            }
            .frame(minWidth: 1000, minHeight: 730)
            .environment(\.directionStyle, style)
            .environment(\.tensorTheme, InterfaceTheme(reduceMotion: style.reduced))
            .environment(session)
            .preferredColorScheme(components ? nil : session.dark ? .dark : .light)
            .task(id: session.job?.id) {
                guard let job = session.job else { return }
                let steps = Int(job.operation.duration * 20)
                for i in 1...steps {
                    do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
                    session.advance(id: job.id, fraction: Double(i) / Double(steps))
                }
            }
            .task(id: session.completion?.id) {
                guard let id = session.completion?.id else { return }
                do { try await Task.sleep(for: .seconds(2.2)) } catch { return }
                if session.completion?.id == id { session.completion = nil }
            }
        }

        private var controls: some View {
            HStack(spacing: 10) {
                Button {
                    components.toggle()
                } label: {
                    Label(
                        components ? "Directions" : "Components",
                        systemImage: components ? "arrow.left" : "square.grid.2x2"
                    )
                    .padding(.horizontal, 9).frame(height: 26)
                }.buttonStyle(LabButton()).help("Toggle the original component gallery")
                Spacer()
                if !components {
                    HStack(spacing: 3) {
                        ForEach(GalleryVariant.allCases) { item in
                            let active = item == direction
                            Button {
                                direction = item
                            } label: {
                                HStack(spacing: 7) {
                                    Text(item.letter).font(
                                        .system(size: 10, weight: .bold, design: .monospaced)
                                    )
                                    .foregroundStyle(active ? Color.primary : .secondary)
                                    .frame(width: 16, height: 16)
                                    .background(Color.primary.opacity(0.09), in: .rect(cornerRadius: 3))
                                    Text(item.rawValue).fontWeight(active ? .semibold : .regular)
                                }.padding(.horizontal, 12).frame(height: 28).contentShape(Rectangle())
                                    .background(
                                        Color.primary.opacity(active ? 0.095 : 0),
                                        in: .rect(cornerRadius: 6))
                            }.buttonStyle(.plain).keyboardShortcut(item.key)
                                .accessibilityAddTraits(active ? .isSelected : [])
                                .help("Switch to \(item.rawValue)  ⌘\(String(item.key.character))")
                        }
                    }
                    Spacer()
                    Button {
                        session.demo()
                    } label: {
                        Label(
                            session.job == nil ? "Play demo" : "Stop demo",
                            systemImage: session.job == nil ? "play.fill" : "stop.fill"
                        )
                        .padding(.horizontal, 9).frame(height: 26)
                    }.buttonStyle(LabButton()).keyboardShortcut("r").help(
                        "Play a simulated chat with an interactive chart  ⌘R")
                    LabGlyph(session.dark ? "sun.max" : "moon", "Switch appearance") {
                        session.dark.toggle()
                    }
                    LabGlyph(
                        session.reduced || systemReduced ? "pause.circle.fill" : "waveform.path",
                        "Reduce motion"
                    ) {
                        session.reduced.toggle()
                    }.disabled(systemReduced).accessibilityValue(
                        session.reduced || systemReduced ? "On" : "Off")
                }
                LabGlyph("questionmark.circle", "Gallery guide") { info.toggle() }
                    .popover(isPresented: $info) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Compare the directions").font(.headline)
                            Text(
                                "Use ⌘1 through ⌘4 to switch during any activity. Precision Bloom pairs Precision with a halftone flower on a fresh chat."
                            )
                            Text(
                                "Click the artwork to move it. Play demo runs a sample reply. Try the microphone, model picker and Settings."
                            )
                            Text(
                                "All messages, downloads, microphone input are simulated. No data leaves this window."
                            ).foregroundStyle(.secondary)
                        }.padding(18).frame(width: 315)
                    }
            }.padding(.horizontal, 14).frame(height: 44).font(.system(size: 12))
                .background(Color(nsColor: .windowBackgroundColor))
                .environment(
                    \.directionStyle,
                    DirectionStyle(direction: .precision, dark: barScheme == .dark, reduced: true))
        }
    }

    private struct SampleAlert: View {
        @Environment(DirectionSession.self) var session
        @Environment(\.directionStyle) var s
        @State private var appeared = false
        var body: some View {
            Button {
                if let work = session.job?.operation {
                    switch work {
                    case .reply(let chat): session.select(chat)
                    default: session.stop()
                    }
                } else {
                    session.completion = nil
                }
            } label: {
                HStack(spacing: 9) {
                    if s.direction == .precision, case .reply = session.job?.operation {
                        ThinkingMatrix(size: .compact)
                    } else if session.job != nil {
                        WorkSignal().frame(width: 31, height: 13)
                    } else if session.completion?.outcome == .failed {
                        Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                    } else {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(s.accent)
                    }
                    Text(s.instrument ? session.alertTitle.uppercased() : session.alertTitle).font(
                        s.font(11, .medium))
                    if session.job != nil {
                        Text(session.progress.formatted(.percent.precision(.fractionLength(0)))).font(
                            s.meta)
                    }
                }.padding(.horizontal, 13).frame(height: 30)
                    .background(s.surface, in: .rect(cornerRadius: s.instrument ? 2 : s.dither ? 15 : 6))
                    .overlay {
                        RoundedRectangle(cornerRadius: s.instrument ? 2 : s.dither ? 15 : 6).stroke(
                            s.dither ? s.accent.opacity(0.5) : s.line)
                    }
                    .overlay(alignment: .bottomLeading) {
                        if s.instrument, session.job != nil {
                            GeometryReader { proxy in
                                Rectangle().fill(s.accent).frame(
                                    width: proxy.size.width * session.progress, height: 2)
                            }.frame(height: 2)
                        }
                    }
                    .shadow(color: .black.opacity(0.09), radius: 7, y: 3)
            }.buttonStyle(.plain)
                .modifier(ResolveMask(fraction: appeared || s.reduced ? 1 : 0, pixels: s.dither))
                .offset(y: appeared || s.reduced ? 0 : -14)
                .onAppear { withAnimation(s.settle) { appeared = true } }
                .help(
                    "Show running chat, stop microphone or model loading, or dismiss completion"
                )
        }
    }

    private struct SampleHeader: View {
        @Environment(DirectionSession.self) private var session
        @Environment(\.directionStyle) private var s
        @Binding var inspector: Bool

        var body: some View {
            HStack {
                Menu {
                    ForEach(["Max Plus", "Swift Imprint", "Qwen · MLX"], id: \.self) { name in
                        Button(name) { session.start(.load(name)) }.disabled(
                            session.job != nil || session.model == name)
                    }
                } label: {
                    Text(session.model).font(s.font(13, .semibold))
                }.menuStyle(.borderlessButton).menuIndicator(.visible).fixedSize()
                    .help("Simulate loading a model")
                Spacer()
                if session.page != .chat {
                    Button("Back to chat") { session.page = .chat }.buttonStyle(.plain).font(s.font(12))
                } else {
                    Text(s.instrument ? "ON DEVICE" : "On this Mac").font(
                        s.instrument ? s.meta : .system(size: 11)
                    ).foregroundStyle(s.muted)
                }
                LabGlyph("sidebar.right", "Inspect model") { inspector.toggle() }
                    .popover(isPresented: $inspector) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(session.model).font(.headline)
                            LabeledContent("Status", value: session.label)
                            LabeledContent("Hardware", value: "Apple M4")
                            LabeledContent(
                                "Context", value: session.model.contains("MLX") ? "8,192" : "65,536")
                            Text("Simulated engine data").foregroundStyle(.secondary).font(.caption)
                        }.padding(18).frame(width: 265)
                    }
            }.padding(.horizontal, 19).frame(height: 46)
            if s.instrument { LabRule() }
        }
    }

    extension View {
        func labMenu() -> some View {
            menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
    }

#endif
