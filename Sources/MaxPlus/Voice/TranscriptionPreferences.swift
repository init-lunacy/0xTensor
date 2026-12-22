import SwiftUI

struct TranscriptionPreferences: View {
    @Environment(\.tensorTheme) private var ui
    @Bindable var service: TranscriptionService

    var body: some View {
        SettingsGroup("Dictation", note: "Tap the microphone, then ✓ to add the transcript to your draft. Mac recordings stop at one minute. Manage the paired phone in Settings → iPhone.") {
            VStack(alignment: .leading, spacing: ui.layout.inset) {
                Picker("Transcribe with", selection: $service.kind) {
                    ForEach(TranscriptionPlan.Kind.allCases, id: \.self) { item in
                        Text(item.rawValue).tag(item).disabled(item == .nano && !NanoProvider.installed)
                    }
                }
                if service.kind != .apple {
                    Picker("Language", selection: $service.language) {
                        ForEach(TranscriptionService.languages, id: \.self) { code in
                            Text(code == "auto" ? "Detect automatically" :
                                Locale.current.localizedString(forLanguageCode: code)?.capitalized ?? code).tag(code)
                        }
                    }
                }
                switch service.kind {
                case .nano:
                    Picker("Style", selection: $service.clean) {
                        Text("Verbatim").tag(false)
                        Text("Clean").tag(true)
                    }.pickerStyle(.segmented)
                    Text(service.clean ? "Remove hesitations and filler words." : "Preserve hesitations and your original phrasing.")
                    Label("Offline · 450M · FP16 · CPU and Neural Engine", systemImage: "cpu")
                        .font(ui.type.annotation)
                    Text("Nano processes audio after recording. First use may take longer while Core ML prepares the model.")
                case .apple:
                    Text("Live Apple dictation uses your Mac’s on-device language. Paired Mac transcription is unavailable with this provider.")
                case .local:
                    TextField("Endpoint", text: $service.endpoint).textFieldStyle(.roundedBorder)
                    TextField("Model name", text: $service.model).textFieldStyle(.roundedBorder)
                    if service.plan.backend == nil {
                        Text("Enter a numeric loopback URL with port and a valid model name.").foregroundStyle(.orange)
                    }
                    Text("OpenAI-compatible audio/transcriptions on 127.0.0.1 or [::1]. Use a trusted offline server. It controls any storage or forwarding.")
                }
            }.font(.callout).foregroundStyle(.secondary).padding(ui.layout.padding)
        }
    }
}
