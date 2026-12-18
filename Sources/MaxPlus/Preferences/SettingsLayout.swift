import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable {
    case general = "General"
    case display = "Appearance"
    case answers = "Answers"
    case search = "Web search"
    case voice = "Voice"
    case privacy = "Privacy"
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
        case .about: "info.circle"
        }
    }
    var tint: Color {
        switch self {
        case .general, .display, .about: .iris
        case .answers: .purple
        case .search: .blue
        case .voice: .pink
        case .privacy: .teal
        }
    }
}

struct SettingsList<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 21) { content }
                .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 25)
                .frame(maxWidth: .infinity, alignment: .leading)
        }.scrollBounceBehavior(.basedOnSize)
    }
}

struct SettingsGroup<Content: View>: View {
    let title: String
    let note: String
    let content: Content
    init(_ title: String, note: String = "", @ViewBuilder content: () -> Content) {
        self.title = title
        self.note = note
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).padding(.leading, 3).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    Color(nsColor: .controlBackgroundColor).opacity(0.77),
                    in: .rect(cornerRadius: 14)
                )
                .overlay { RoundedRectangle(cornerRadius: 14).stroke(Color.primary.opacity(0.075)) }
            if !note.isEmpty {
                Text(note).font(.callout).foregroundStyle(.secondary).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
            }
        }
    }
}

struct SettingToggle: View {
    let name: String
    let icon: String
    @Binding var on: Bool
    @State private var hover = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduce

    init(_ name: String, _ icon: String, _ on: Binding<Bool>) {
        self.name = name
        self.icon = icon
        _on = on
    }
    var body: some View {
        Toggle(isOn: $on) {
            HStack(spacing: 10) {
                Image(systemName: icon).frame(width: 18).foregroundStyle(on ? Color.iris : .secondary)
                Text(name).font(.system(size: 13))
                Spacer(minLength: 8)
            }.contentShape(Rectangle())
        }.toggleStyle(.switch).controlSize(.small).padding(.horizontal, 12)
            .frame(minHeight: 41).background(
                hover && enabled ? Color.iris.opacity(0.055) : .clear,
                in: .rect(cornerRadius: 10)
            )
            .padding(3).onHover { hover = $0 }
            .animation(reduce ? nil : Motion.touch, value: hover)
    }
}

struct SettingDivider: View {
    var body: some View { Divider().padding(.leading, 43).padding(.trailing, 14) }
}

struct AppearanceSettings: View {
    @AppStorage("appearance") private var appearance = "System"
    @AppStorage("fontSize") private var size = 15.0
    @AppStorage("showStats") private var stats = true
    @AppStorage("historyPreviews") private var previews = false
    @AppStorage("showStarters") private var starters = true
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        SettingsList {
            VStack(alignment: .leading, spacing: 10) {
                Text("Theme").font(.headline)
                HStack(spacing: 14) {
                    ForEach(["System", "Light", "Dark"], id: \.self) { name in
                        Button {
                            appearance = name
                        } label: {
                            VStack(spacing: 7) {
                                ThemeSample(theme: name).frame(height: 76)
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 12).strokeBorder(
                                            appearance == name
                                                ? Color.iris : Color.primary.opacity(0.12),
                                            lineWidth: appearance == name ? 2 : 1)
                                    }
                                Text(name).font(.callout.weight(.medium))
                                    .foregroundStyle(appearance == name ? Color.iris : .primary)
                            }.padding(4)
                        }.buttonStyle(SoftButton(radius: 14)).accessibilityLabel(name)
                            .accessibilityAddTraits(appearance == name ? .isSelected : [])
                    }
                }.animation(reduce ? nil : Motion.touch, value: appearance)
            }
            SettingsGroup("Message size") {
                HStack {
                    Text("Aa").font(.system(size: size, weight: .medium, design: .rounded))
                        .frame(width: 36)
                    Slider(value: $size, in: 13...20, step: 1).accessibilityLabel("Message size")
                    Text("\(Int(size)) pt").monospacedDigit().frame(width: 40, alignment: .trailing)
                }.padding(14)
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
        }.clipShape(.rect(cornerRadius: 12)).accessibilityHidden(true)
    }
    private func sample(dark: Bool) -> some View {
        let ink = dark ? Color.white : .black
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 2) {
                    ForEach(0..<3, id: \.self) { _ in Circle().fill(ink.opacity(0.24)).frame(width: 4) }
                }
                Capsule().fill(Color.indigo.opacity(0.7)).frame(height: 6)
                Capsule().fill(ink.opacity(0.16)).frame(height: 3)
                Capsule().fill(ink.opacity(0.11)).frame(height: 3)
                Spacer(minLength: 0)
            }.padding(8).frame(width: 38).background(ink.opacity(0.06))
            VStack(spacing: 6) {
                Spacer()
                Bloom(size: 21)
                Capsule().fill(ink.opacity(0.14)).frame(width: 37, height: 3)
                Capsule().stroke(ink.opacity(0.24)).frame(height: 10)
                Spacer()
            }.padding(.horizontal, 9)
        }.background(dark ? Color(white: 0.13) : .white)
    }
}
