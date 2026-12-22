#if DEBUG
    import SwiftUI

    /// No model, system audio or network. Timed edges are confined to this fixture.
    struct GalleryMotion: View {
        @Environment(\.tensorTheme) private var ui
        @State private var playing = false
        @State private var motif = MatrixMotif.search
        @State private var fraction = 0.64
        private let sequence: [MatrixMotif] = [
            .search, .reading, .thinking, .code, .tool, .chart, .success,
        ]
        var body: some View {
            SettingsGroup(
                "Tool transitions", note: "Simulated activity. Choose a mark or replay the sequence."
            ) {
                VStack(spacing: 20) {
                    HStack {
                        MatrixMark(motif, scale: .feature, value: fraction).foregroundStyle(ui.accent)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(motif.rawValue.capitalized).font(.headline)
                            Text(motif.cycles ? "Active" : "Still").font(.caption).foregroundStyle(
                                .secondary)
                        }
                        Spacer()
                        Button(playing ? "Stop" : "Play sequence") {
                            playing.toggle()
                            if !playing { motif = .settled }
                        }.buttonStyle(PrimaryAction())
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 8) {
                        ForEach(MatrixMotif.allCases, id: \.self) { item in
                            Button {
                                playing = false
                                motif = item
                            } label: {
                                VStack(spacing: 6) {
                                    MatrixPlate(
                                        pattern: MatrixPattern(item, phase: 0.2, value: fraction),
                                        scale: .compact, background: item != .settled)
                                    Text(item.rawValue.capitalized).font(.caption)
                                }
                                .frame(maxWidth: .infinity, minHeight: 60)
                                .background(
                                    motif == item ? ui.selection : ui.mist,
                                    in: .rect(cornerRadius: ui.corner(.control)))
                            }.buttonStyle(SoftButton())
                        }
                    }
                    Slider(value: $fraction, in: 0...1) { Text("Download or voice level") }
                }.padding(ui.layout.padding)
            }
            .task(id: playing) {
                guard playing else { return }
                for item in sequence {
                    guard !Task.isCancelled else { return }
                    motif = item
                    do { try await Task.sleep(for: .seconds(1.6)) } catch { return }
                }
                playing = false
            }
        }
    }
#endif
