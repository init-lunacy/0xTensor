import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable {
    case general = "General"
    case display = "Appearance"
    case answers = "Answers"
    case search = "Web search"
    case voice = "Voice"
    case privacy = "Privacy"
    case phone = "iPhone"
    case about = "About"
    var id: Self { self }
    var icon: String {
        switch self {
        case .general: "slider.horizontal.3"
        case .display: "circle.lefthalf.filled"
        case .answers: "rectangle.3.group"
        case .search: "globe"
        case .voice: "waveform"
        case .privacy: "hand.raised"
        case .phone: "iphone"
        case .about: "info.circle"
        }
    }
}

struct SettingsList<Content: View>: View {
    @Environment(\.tensorTheme) private var ui
    var margin: CGFloat = 24
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: ui.layout.group) { content }
                .padding(.horizontal, margin).padding(.top, 8).padding(.bottom, 25)
                .frame(maxWidth: .infinity, alignment: .leading)
        }.scrollBounceBehavior(.basedOnSize)
    }
}

/// Compact, scrollable form sections share the same hierarchy as Settings.
/// Values and bindings are owned by the feature, including validation and keyboard behavior.
private struct InspectorValue: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            configuration.label
            Spacer(minLength: 4)
            configuration.content.foregroundStyle(.secondary).monospacedDigit().multilineTextAlignment(
                .trailing)
        }
    }
}

struct InspectorSection<Content: View>: View {
    @Environment(\.tensorTheme) private var ui
    let title: String
    @ViewBuilder let content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }
    var body: some View {
        SettingsGroup(title) {
            VStack(alignment: .leading, spacing: ui.layout.inset) { content }
                .labeledContentStyle(InspectorValue())
                .padding(.top, ui.layout.inset)
        }
    }
}

struct InspectorPicker<Value: Hashable, Options: View>: View {
    let label: String
    @Binding var selection: Value
    @ViewBuilder let options: Options
    init(_ label: String, selection: Binding<Value>, @ViewBuilder content: () -> Options) {
        self.label = label
        _selection = selection
        options = content()
    }
    var body: some View {
        HStack {
            Text(label)
            Spacer(minLength: 12)
            Picker(label, selection: $selection) { options }.labelsHidden().frame(
                width: 232, alignment: .trailing)
        }
    }
}

struct SettingsGroup<Content: View>: View {
    @Environment(\.tensorTheme) private var ui
    let title: String
    let note: String
    let content: Content
    init(_ title: String, note: String = "", @ViewBuilder content: () -> Content) {
        self.title = title
        self.note = note
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: ui.layout.small) {
            Text(title).font(.headline).padding(.leading, 3).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .top) { Rectangle().fill(ui.border).frame(height: 1) }
            if !note.isEmpty {
                Text(note).font(.callout).foregroundStyle(InterfaceTheme.muted).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
            }
        }
    }
}

struct SettingToggle: View {
    @Environment(\.tensorTheme) private var ui
    let name: String
    let icon: String
    @Binding var on: Bool
    @State private var hover = false
    @Environment(\.isEnabled) private var enabled

    init(_ name: String, _ icon: String, _ on: Binding<Bool>) {
        self.name = name
        self.icon = icon
        _on = on
    }
    var body: some View {
        Toggle(isOn: $on) {
            HStack(spacing: ui.layout.gap) {
                Image(systemName: icon).frame(width: 18).foregroundStyle(on ? ui.accent : .secondary)
                Text(name).font(.system(size: ui.type.control))
                Spacer(minLength: 8)
            }.contentShape(Rectangle())
        }.toggleStyle(PrecisionSwitch()).controlSize(.small).padding(.horizontal, ui.layout.inset)
            .frame(minHeight: ui.layout.toggle).background(
                hover && enabled ? ui.accent.opacity(0.055) : .clear,
                in: .rect(cornerRadius: ui.corner(.row))
            )
            .padding(.vertical, 1).onHover { hover = $0 }
            .animation(ui.motion.touch, value: hover)
    }
}

struct SettingDivider: View {
    var body: some View { Divider().padding(.leading, 43).padding(.trailing, 14) }
}

struct AppearanceSettings: View {
    @Environment(\.tensorTheme) private var ui
    private var interface = InterfaceSettings()
    @AppStorage("appearance") private var appearance = "System"
    @AppStorage("fontSize") private var size = 15.0
    @AppStorage("showStats") private var stats = true
    @AppStorage("historyPreviews") private var previews = false
    @AppStorage("showStarters") private var starters = true
    var body: some View {
        SettingsList {
            VStack(alignment: .leading, spacing: ui.layout.gap) {
                Text("Theme").font(.headline)
                HStack(spacing: ui.layout.padding) {
                    ForEach(["System", "Light", "Dark"], id: \.self) { name in
                        Button {
                            appearance = name
                        } label: {
                            VStack(spacing: 7) {
                                ThemeSample(theme: name).frame(height: 76)
                                    .overlay {
                                        RoundedRectangle(cornerRadius: ui.corner(.inset)).strokeBorder(
                                            appearance == name
                                                ? ui.accent : Color.primary.opacity(0.12),
                                            lineWidth: appearance == name ? 2 : 1)
                                    }
                                Text(name).font(.callout.weight(.medium))
                                    .foregroundStyle(appearance == name ? ui.accent : .primary)
                            }.padding(4)
                        }.buttonStyle(SoftButton(.card)).accessibilityLabel(name)
                            .accessibilityAddTraits(appearance == name ? .isSelected : [])
                    }
                }.animation(ui.motion.touch, value: appearance)
            }
            SettingsGroup("Interface", note: "Reduce Motion on your Mac always takes priority.") {
                InterfaceControls(choices: interface.binding).padding(ui.layout.padding)
            }
            SettingsGroup("Message size") {
                HStack {
                    Text("Aa").font(.system(size: size, weight: .medium, design: .default))
                        .frame(width: 36)
                    Slider(value: $size, in: 13...20, step: 1).accessibilityLabel("Message size")
                    Text("\(Int(size)) pt").monospacedDigit().frame(width: 40, alignment: .trailing)
                }.padding(ui.layout.padding)
            }
            SettingsGroup("Chat details") {
                SettingToggle("Show recent message previews", "text.alignleft", $previews)
                SettingDivider()
                SettingToggle("Show suggestions in new chats", "sparkles", $starters)
                SettingDivider()
                SettingToggle("Show response times and speed", "speedometer", $stats)
            }
        }
    }
}

private struct ThemeSample: View {
    @Environment(\.tensorTheme) private var ui
    let theme: String
    var body: some View {
        ZStack {
            if theme == "System" {
                sample(dark: false)
                sample(dark: true).mask {
                    GeometryReader { proxy in
                        Rectangle().offset(x: proxy.size.width / 2)
                    }
                }
            } else {
                sample(dark: theme == "Dark")
            }
        }.clipShape(.rect(cornerRadius: ui.corner(.inset))).accessibilityHidden(true)
    }
    private func sample(dark: Bool) -> some View {
        let ink = dark ? Color.white : .black
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: ui.layout.tight) {
                HStack(spacing: 2) {
                    ForEach(0..<3, id: \.self) { _ in Circle().fill(ink.opacity(0.24)).frame(width: 4) }
                }
                Capsule().fill((ui.choices.accent == .graphite ? ink : ui.send).opacity(0.7)).frame(
                    height: 6)
                Capsule().fill(ink.opacity(0.16)).frame(height: 3)
                Capsule().fill(ink.opacity(0.11)).frame(height: 3)
                Spacer(minLength: 0)
            }.padding(ui.layout.small).frame(width: 38).background(ink.opacity(0.06))
            VStack(spacing: ui.layout.tight) {
                Spacer()
                PrecisionMark(size: 13).foregroundStyle(ink)
                Capsule().fill(ink.opacity(0.14)).frame(width: 37, height: 3)
                Capsule().stroke(ink.opacity(0.24)).frame(height: 10)
                Spacer()
            }.padding(.horizontal, 9)
        }.background(dark ? Color(white: 0.13) : .white)
    }
}
