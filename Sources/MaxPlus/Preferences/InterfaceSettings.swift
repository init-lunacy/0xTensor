import SwiftUI

/// Only application scenes access persisted choices. The gallery binds to local state instead.
struct InterfaceSettings: DynamicProperty {
    @AppStorage("interface.accent") private var accent = InterfaceChoices().accent
    @AppStorage("interface.density") private var density = InterfaceChoices().density
    @AppStorage("interface.corners") private var corners = InterfaceChoices().corners
    @AppStorage("interface.motion") private var motion = InterfaceChoices().motion

    var choices: InterfaceChoices {
        InterfaceChoices(accent: accent, density: density, corners: corners, motion: motion)
    }
    var binding: Binding<InterfaceChoices> {
        Binding(
            get: { choices },
            set: { new in
                accent = new.accent
                density = new.density
                corners = new.corners
                motion = new.motion
            })
    }
}

private struct ApplicationTheme: ViewModifier {
    private var settings = InterfaceSettings()
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduced
    func body(content: Content) -> some View {
        let theme = InterfaceTheme(settings.choices, reduceMotion: reduced, increasedContrast: contrast == .increased)
        content.environment(\.tensorTheme, theme).tint(theme.accent).modifier(MotionMonitor())
    }
}

extension View {
    func applicationTheme() -> some View { modifier(ApplicationTheme()) }
}

struct InterfaceControls: View {
    @Binding var choices: InterfaceChoices
    @Environment(\.tensorTheme) private var ui
    var body: some View {
        VStack(alignment: .leading, spacing: ui.layout.gap) {
            option("Accent", $choices.accent)
            option("Spacing", $choices.density)
            option("Corners", $choices.corners)
            option("Motion", $choices.motion)
            HStack {
                if ui.motion.reduced {
                    Text("Reduced motion is active.").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Reset these four settings") { choices = .init() }
                    .disabled(choices == InterfaceChoices()).controlSize(.small)
            }
        }
    }
    private func option<T: CaseIterable & RawRepresentable & Hashable>(
        _ label: String, _ binding: Binding<T>
    ) -> some View where T.RawValue == String {
        HStack {
            Text(label)
            Spacer()
            Picker(label, selection: binding) {
                ForEach(Array(T.allCases), id: \.self) { item in Text(item.rawValue).tag(item) }
            }.labelsHidden().fixedSize()
        }
    }
}
