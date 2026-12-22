import SwiftUI

/// Triggered once on a real state change. Hit testing and accessibility remain on the button.
struct DotSwap: ViewModifier {
    @Environment(\.tensorTheme) private var ui
    let state: Bool
    func body(content: Content) -> some View {
        if ui.motion.reduced {
            content
        } else {
            content.keyframeAnimator(initialValue: 0.0, trigger: state) { view, amount in
                view.opacity(1 - amount).scaleEffect(1 - 0.34 * amount)
                    .overlay {
                        Canvas { c, size in
                            guard amount > 0 else { return }
                            for y in -2...2 {
                                for x in -2...2 {
                                    let weight = MatrixPattern.threshold(x, y)
                                    let pitch = 1.4 + 2.1 * amount
                                    let rect = CGRect(
                                        x: size.width / 2 + Double(x) * pitch - 1,
                                        y: size.height / 2 + Double(y) * pitch - 1,
                                        width: 2, height: 2)
                                    c.opacity = amount * (0.48 + 0.52 * weight)
                                    c.fill(Path(ellipseIn: rect), with: .foreground)
                                }
                            }
                        }.allowsHitTesting(false)
                    }
            } keyframes: { _ in
                MoveKeyframe(1.0)
                CubicKeyframe(0.0, duration: ui.motion.morphDuration)
            }
        }
    }
}

struct CopyButton: View {
    @Environment(Workspace.self) private var store
    @Environment(\.tensorTheme) private var ui
    @State private var receipt: UUID?
    let text: String
    let title: String
    var labeled = false
    var copied: () -> Void = {}
    var body: some View {
        Button {
            if store.copy(text) {
                receipt = UUID()
                copied()
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: receipt == nil ? "doc.on.doc" : "checkmark")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: ui.layout.icon, height: ui.layout.icon)
                    .modifier(DotSwap(state: receipt != nil))
                if labeled { Text(title) }
            }
        }.buttonStyle(SoftButton()).help(title)
            .accessibilityLabel(receipt == nil ? title : "Copied")
            .task(id: receipt) {
                guard let current = receipt else { return }
                try? await Task.sleep(for: InterfaceMotion.copyLifetime)
                if !Task.isCancelled && current == receipt { receipt = nil }
            }
    }
}

struct EntryMotion: ViewModifier {
    @Environment(\.tensorTheme) private var ui
    @State private var shown = false
    let index: Int
    func body(content: Content) -> some View {
        content.offset(y: shown || ui.motion.reduced ? 0 : 3)
            .opacity(shown || ui.motion.reduced ? 1 : 0.54)
            .onAppear { withAnimation(ui.motion.arrival(index)) { shown = true } }
    }
}

struct SwitchGlint: View, Animatable {
    nonisolated var position: Double
    nonisolated var animatableData: Double {
        get { position }
        set { position = newValue }
    }
    var body: some View {
        Capsule().fill(.white.opacity(0.58)).frame(width: 5, height: 13)
            .offset(x: 28 * (position - 0.5)).opacity(sin(.pi * position))
            .allowsHitTesting(false)
    }
}

struct DropBoundary: View {
    @Environment(\.tensorTheme) private var ui
    @State private var arrived = false
    var body: some View {
        let open = arrived || ui.motion.reduced
        RoundedRectangle(cornerRadius: ui.corner(.composer))
            .strokeBorder(
                ui.accent,
                style: StrokeStyle(
                    lineWidth: 2.4, lineCap: .round,
                    dash: [0.1, 6], dashPhase: open ? 0 : 14)
            )
            .padding(open ? 0 : 14)
            .opacity(open ? 1 : 0)
            .onAppear { withAnimation(ui.motion.bloom) { arrived = true } }
    }
}

/// Pixel coverage is deterministic at every frame, including when reversing mid-transition.
struct ResolveMask: ViewModifier, Animatable {
    nonisolated var fraction: Double
    let pixels: Bool
    nonisolated var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }
    func body(content: Content) -> some View {
        if !pixels {
            content.opacity(fraction)
        } else {
            content.mask {
                Canvas { context, size in
                    if fraction >= 1 {
                        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
                    } else if fraction > 0 {
                        var path = Path()
                        let pitch = size.width > 300 ? 4 : 2
                        for x in 0...Int(size.width) / pitch {
                            let edge = Double(x * pitch) / max(1, size.width)
                            for y in 0...Int(size.height) / pitch {
                                let noise = MatrixPattern.threshold(x, y)
                                if noise * 0.36 + edge * 0.64 < fraction {
                                    path.addRect(
                                        CGRect(
                                            x: x * pitch, y: y * pitch, width: pitch, height: pitch))
                                }
                            }
                        }
                        context.fill(path, with: .color(.white))
                    }
                }
            }
        }
    }
}
