#if DEBUG
    import SwiftUI

    /// Standalone mode never constructs a Workspace, starts an engine or registers for notifications.
    struct GalleryApp: App {
        var body: some Scene {
            Window("0xTensor · Interface Gallery", id: "gallery") {
                DirectionGallery()
                    .task {
                        if let path = ProcessInfo.processInfo.environment["TENSOR_GALLERY_SNAPSHOTS"] {
                            await GallerySnapshots.capture(in: URL(filePath: path))
                        }
                    }
            }.defaultSize(width: 1130, height: 760)
        }
    }

    enum GalleryPage: String, CaseIterable {
        case identity = "Precision Bloom"
        case controls = "Chat controls"
        case activity = "Activity & alerts"
        case responses = "Responses"
        case motion = "Motion"
        case transitions = "Transitions"
        case tokens = "Design tokens"

        var icon: String {
            switch self {
            case .identity: "circle.hexagongrid"
            case .controls: "rectangle.and.pencil.and.ellipsis"
            case .activity: "bell.badge"
            case .responses: "chart.bar"
            case .motion: "circle.grid.3x3"
            case .transitions: "rectangle.2.swap"
            case .tokens: "swatchpalette"
            }
        }
    }

    struct InterfaceGallery: View {
        var previewOutcome: PresenceOutcome?
        @State var page = GalleryPage.controls
        @State var choices = InterfaceChoices()
        @State var appearance = "System"
        @Environment(\.accessibilityReduceMotion) private var reduced

        var body: some View {
            let ui = InterfaceTheme(choices, reduceMotion: reduced)
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        PrecisionMark(size: 38)
                        VStack(alignment: .leading) {
                            Text("0xTensor").font(.title3.bold())
                            Text("Interface Gallery").foregroundStyle(.secondary)
                        }
                    }.padding(.bottom, 16)
                    ForEach(GalleryPage.allCases, id: \.self) { item in
                        RailButton(
                            title: item.rawValue, icon: item.icon, selected: page == item
                        ) { page = item }
                    }
                    Spacer(minLength: 14)
                    Divider().padding(.vertical, 8)
                    Text("Preview").font(.headline)
                    Picker("Appearance", selection: $appearance) {
                        ForEach(["System", "Light", "Dark"], id: \.self) { Text($0) }
                    }.pickerStyle(.segmented).labelsHidden().padding(.vertical, 6)
                    InterfaceControls(choices: $choices)
                    Text("Sample data only. Changes stay in this window.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(
                            horizontal: false, vertical: true
                        )
                        .padding(.top, 8)
                }.railTrack().padding(20).frame(width: 272).background { RailSurface() }
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        Text(page.rawValue).font(.largeTitle.weight(.semibold))
                        Group {
                            switch page {
                            case .identity: GalleryBloom()
                            case .controls: GalleryControls()
                            case .activity: GalleryActivity(outcome: previewOutcome)
                            case .responses: GalleryResponses()
                            case .motion: GalleryMotion()
                            case .transitions: GalleryTransitions()
                            case .tokens: GalleryTokens()
                            }
                        }.transition(.opacity)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(32)
                }.id(page).scrollBounceBehavior(.basedOnSize)
            }
            .frame(minWidth: 1000, minHeight: 680)
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(\.tensorTheme, ui).tint(ui.accent)
            .preferredColorScheme(appearance == "System" ? nil : appearance == "Dark" ? .dark : .light)
        }
    }

    private struct GalleryControls: View {
        @Environment(\.tensorTheme) private var ui
        @State private var query = ""
        @State private var draft = ""
        @State private var sending = false
        @State private var mode = ChatMode.local
        @State private var starters = true
        @State private var disabled = false
        @FocusState private var focused: Bool
        @FocusState private var searching: Bool

        var body: some View {
            SettingsGroup("Navigation & search") {
                HStack(spacing: 14) {
                    NewChatButton {
                        draft = ""
                        sending = false
                        focused = true
                    }.frame(width: 205)
                    SearchRow(focused: searching, style: .sidebar) {
                        TextField("Search chats", text: $query).focused($searching)
                        if query.isEmpty {
                            KeyHint("⌘K")
                        } else {
                            Glyph("xmark.circle.fill", "Clear search") { query = "" }
                        }
                    }
                    Glyph("sidebar.left", "Toggle disabled state") { disabled.toggle() }
                }.padding(ui.layout.padding)
            }
            SettingsGroup(
                "Composer",
                note: "Type a message to enable Send. Click again to stop the simulated reply."
            ) {
                VStack(spacing: ui.layout.section) {
                    VStack(alignment: .leading, spacing: ui.layout.gap) {
                        TextField("Message 0xTensor", text: $draft, axis: .vertical).textFieldStyle(
                            .plain
                        )
                        .font(.system(size: ui.type.input)).focused($focused).lineLimit(2...3)
                        HStack {
                            Glyph("plus", "Sample attachment") { draft = "Describe this image" }
                                .background(ui.mist, in: Circle())
                            Menu {
                                ForEach(ChatMode.allCases) { option in
                                    Button(option.label, systemImage: option.symbol) { mode = option }
                                }
                            } label: {
                                ModeBadge(mode: mode)
                            }.composerMenu()
                            Spacer()
                            if sending { ThinkingMatrix(size: .compact) }
                            SendButton(busy: sending, canSend: !draft.isEmpty) {
                                sending.toggle()
                                draft = ""
                            }
                        }
                    }.padding(ui.layout.padding).composerSurface(focused: focused)
                    SuggestionStrip(visible: starters && draft.isEmpty && !sending) { prompt in
                        draft = prompt ?? "Analyze the attached file"
                        focused = true
                    }
                }.padding(18).disabled(disabled)
            }
            SettingsGroup("Interaction") {
                SettingToggle("Show suggestions", "sparkles", $starters)
                SettingDivider()
                SettingToggle("Disable the composer", "hand.raised", $disabled)
                SettingDivider()
                HStack {
                    ForEach(ChatMode.allCases) { mode in
                        ModeBadge(mode: mode)
                        Spacer()
                    }
                }.padding(ui.layout.padding)
            }
        }
    }

    private struct GalleryTokens: View {
        @Environment(\.tensorTheme) private var ui
        var body: some View {
            SettingsGroup("Corner radii · pt") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110))], spacing: ui.layout.section) {
                    ForEach(InterfaceTheme.Corner.allCases, id: \.self) { role in
                        VStack {
                            RoundedRectangle(cornerRadius: ui.corner(role))
                                .fill(ui.accent.opacity(0.15)).frame(width: 86, height: 54)
                            Text("\(String(describing: role).capitalized) · \(Int(ui.corner(role)))")
                                .font(.caption)
                        }
                    }
                }.padding(ui.layout.section)
            }
            SettingsGroup("Type & spacing") {
                VStack(alignment: .leading, spacing: ui.layout.gap) {
                    Text("How can I help?").font(
                        .system(size: ui.type.welcome, weight: .semibold, design: .rounded))
                    Text("Message 0xTensor").font(.system(size: ui.type.input))
                    ModeBadge(mode: .web)
                    Divider()
                    dimension("Navigation", ui.layout.railRow)
                    dimension("Search", ui.layout.field)
                    dimension("Send", ui.layout.send)
                    dimension("Card padding", ui.layout.padding)
                }.padding(ui.layout.section)
            }
        }
        private func dimension(_ name: String, _ size: CGFloat) -> some View {
            HStack {
                Text(name).frame(width: 105, alignment: .leading)
                Capsule().fill(ui.accent.opacity(0.6)).frame(width: size * 4, height: 6)
                Text("\(Int(size)) pt").monospacedDigit()
            }
        }
    }
#endif
