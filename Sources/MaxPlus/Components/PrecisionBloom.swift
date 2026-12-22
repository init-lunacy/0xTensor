import SwiftUI

/// Keep the silhouette registered as the engine wakes and the display print resolves.
struct WelcomeBloom: View {
    @Environment(\.tensorTheme) private var ui
    let size: CGFloat
    let state: EngineBloomState
    var textured = true

    var body: some View {
        let busy = state.thinking || state.phase.busy
        ZStack {
            PrecisionBloom(size: size, textured: textured && state.phase == .ready && !busy)
                .opacity(busy ? 0 : 1)
            if busy {
                EngineBloom(state: state, size: size * 2 * BloomPlate.radius / PrecisionBloom.canvas)
                    .transition(.opacity)
            }
        }
        .scaleEffect(state.pressure ? 0.94 : 1)
        .animation(ui.motion.unfold, value: state)
    }
}

/// A small print on the empty canvas. No timeline, shader or per-frame texture generation.
struct PrecisionBloom: View {
    @Environment(\.tensorTheme) private var ui
    @Environment(\.colorScheme) private var scheme
    static let canvas: CGFloat = 196
    var size: CGFloat = Self.canvas
    let textured: Bool
    @State private var turn = 0.0
    @State private var opened = false
    @State private var hovering = false

    var body: some View {
        let moving = textured && !ui.motion.reduced
        Button {
            guard moving else { return }
            withAnimation(ui.motion.petalTurn) { turn += 1 }
        } label: {
            BloomPrint(
                ink: InterfaceTheme.ink, dark: scheme == .dark,
                texture: textured ? 1 : 0, phase: opened || !moving ? 1 : 0,
                turn: moving ? turn + (hovering ? 0.12 : 0) : turn
            )
            .animation(ui.motion.unfold, value: textured)
            .modifier(ResolveMask(fraction: opened || !moving ? 1 : 0, pixels: moving))
            .frame(width: Self.canvas, height: Self.canvas)
            .scaleEffect(size / Self.canvas).frame(width: size, height: size)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(moving)
        .focusable(moving)
        .accessibilityHidden(!moving)
        .accessibilityLabel("Turn the halftone flower")
        .onHover { over in
            withAnimation(moving ? ui.motion.petalHover : nil) { hovering = over }
        }
        .onAppear {
            withAnimation(moving ? ui.motion.petalOpen : nil) { opened = true }
        }
    }
}

private struct BloomPrint: View, Animatable {
    let ink: Color
    let dark: Bool
    nonisolated var texture: Double
    nonisolated var phase: Double
    nonisolated var turn: Double
    nonisolated var animatableData: AnimatablePair<AnimatablePair<Double, Double>, Double> {
        get { .init(.init(phase, turn), texture) }
        set {
            phase = newValue.first.first
            turn = newValue.first.second
            texture = newValue.second
        }
    }

    var body: some View {
        Canvas { context, size in
            context.translateBy(x: size.width / 2, y: size.height / 2)
            let pitch = BloomPlate.pitch
            let tint =
                dark
                ? Color(red: 0.70, green: 0.67, blue: 1) : Color(red: 0.33, green: 0.25, blue: 0.72)
            for i in BloomPlate.indices {
                let theta = BloomPlate.angle(i)
                var layer = context
                layer.rotate(by: .radians(theta + turn * pitch + 0.23 * (1 - phase)))
                let spread = 0.83 + 0.17 * phase
                layer.scaleBy(x: spread, y: spread)
                // Hinge at the root. One click advances exactly one petal pitch.
                let root = BloomPlate.display.root
                layer.concatenate(BloomPlate.hinge(index: i, turn: turn, root: root))
                let delay = 0.75 * Double(i) / Double(BloomPlate.count - 1)
                let inkLevel = MatrixPattern.ease(texture * 1.75 - delay)
                if inkLevel > 0 {
                    var print = layer
                    print.clip(to: BloomPlate.display.outline)
                    let mixed = ink.mix(with: tint, by: 0.42 + 0.28 * cos(theta + turn * pitch))
                    let gradient = Gradient(colors: [mixed, ink])
                    print.opacity = phase * inkLevel
                    print.fill(
                        BloomPlate.screen,
                        with: .linearGradient(
                            gradient, startPoint: CGPoint(x: 0, y: -BloomPlate.radius),
                            endPoint: CGPoint(x: 0, y: -root)))
                }
                layer.stroke(
                    BloomPlate.display.outline, with: .color(ink.opacity(0.29 + 0.59 * inkLevel)), lineWidth: 0.8)
                layer.stroke(
                    BloomPlate.display.fold, with: .color(ink.opacity(0.17 + 0.55 * inkLevel)), lineWidth: 0.6)
            }
        }
    }
}
