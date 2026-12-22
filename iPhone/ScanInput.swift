import AVFoundation
import SwiftUI
import VisionKit

/// The user reviews the exact outbound text and optional photo. Scans are
/// re-rendered locally to remove metadata. No photo library or file access.
struct ScanInput: View {
    let session: Companion
    let document: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.phoneUI) private var ui
    @State private var image: Data?
    @State private var words = ""
    @State private var sharePhoto = false
    @State private var busy = false
    @State private var captured = false
    @State private var problem: String?
    @State private var allowed = false
    private var permitted: Bool {
        session.phase == .online && (document ? session.controls?.documents : session.controls?.camera) == true
    }

    var body: some View {
        NavigationStack {
            Group {
                if let problem {
                    ContentUnavailableView("Capture unavailable", systemImage: "camera", description: Text(problem))
                } else if captured {
                    Form {
                        if let image, let photo = UIImage(data: image) {
                            Image(uiImage: photo).resizable().scaledToFit().frame(maxHeight: 230)
                            Toggle("Include this image", isOn: $sharePhoto)
                            if sharePhoto { Text("Edits to the text won’t hide anything in the image.").font(.footnote) }
                        }
                        if busy { HStack { ActivityInk(motif: .reading, width: 42); Text("Reading on iPhone…") } }
                        else {
                            Section("Review recognized text") {
                                TextEditor(text: $words).frame(minHeight: 132)
                                Button("Append text to iPhone draft") {
                                    session.draft = DictatedText.join(session.draft, words)
                                    dismiss()
                                }.disabled(words.isEmpty)
                            }
                            Section {
                                Button(words.isEmpty ? "Offer image to Mac" : "Keep text and offer to Mac") {
                                    session.transferScan(kind: document ? .document : .camera,
                                                         words: words, jpeg: sharePhoto ? image : nil)
                                    dismiss()
                                }.disabled(!permitted || session.sending || session.dictation.active ||
                                           words.utf8.count > 8000 || words.isEmpty && !sharePhoto)
                            } footer: {
                                Text("The text is also kept in your iPhone draft. Only the reviewed text and an included image travel to the Mac.")
                            }
                        }
                    }
                } else if allowed {
                    Camera(document: document, result: read, cancel: { dismiss() })
                } else { ProgressView() }
            }
            .navigationTitle(document ? "Scan document" : "Look")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
            .task {
                guard permitted, document ? VNDocumentCameraViewController.isSupported :
                    UIImagePickerController.isSourceTypeAvailable(.camera),
                      await AVCaptureDevice.requestAccess(for: .video) else {
                    problem = "Check Camera access and your Mac’s iPhone permissions."
                    return
                }
                allowed = true
            }
        }.tint(ui.accent).privacySensitive()
    }

    private func read(_ pages: [UIImage]) {
        guard !pages.isEmpty, pages.count <= 8 else {
            problem = "Scan one to eight pages at a time."
            return
        }
        captured = true
        busy = true
        Task {
            var text: [String] = []
            for page in pages {
                let scale = min(1, 1800 / max(page.size.width, page.size.height))
                let size = CGSize(width: page.size.width * scale, height: page.size.height * scale)
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                format.opaque = true
                let rendered = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                    page.draw(in: CGRect(origin: .zero, size: size))
                }
                if !document {
                    image = [0.8, 0.6, 0.4, 0.25].lazy.compactMap { rendered.jpegData(compressionQuality: $0) }
                        .first { $0.count <= 512 << 10 }
                }
                if let bytes = rendered.jpegData(compressionQuality: 0.9) {
                    let line = (try? await ScanText.read(bytes)) ?? ""
                    if !line.isEmpty { text.append(line) }
                }
            }
            words = text.joined(separator: "\n\n")
            if document && text.count != pages.count {
                words += "\n\n[Some pages could not be read. Check the scan.]"
            }
            if image == nil && text.isEmpty { problem = "Try a closer, brighter view of the page." }
            busy = false
        }
    }
}

private struct Camera: UIViewControllerRepresentable {
    let document: Bool
    let result: ([UIImage]) -> Void
    let cancel: () -> Void

    func makeCoordinator() -> Delegate { Delegate(self) }
    func makeUIViewController(context: Context) -> UIViewController {
        if document {
            let scanner = VNDocumentCameraViewController()
            scanner.delegate = context.coordinator
            return scanner
        }
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.allowsEditing = true
        camera.delegate = context.coordinator
        return camera
    }
    func updateUIViewController(_ controller: UIViewController, context: Context) {}

    @MainActor final class Delegate: NSObject, @MainActor VNDocumentCameraViewControllerDelegate,
                                     UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let owner: Camera
        init(_ owner: Camera) { self.owner = owner }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { owner.cancel() }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController,
                                          didFailWithError error: Error) { owner.result([]) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController,
                                          didFinishWith scan: VNDocumentCameraScan) {
            guard scan.pageCount <= 8 else { owner.result([]); return }
            owner.result((0..<scan.pageCount).map { scan.imageOfPage(at: $0) })
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { owner.cancel() }
        func imagePickerController(_ picker: UIImagePickerController,
             didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            guard let page = (info[.editedImage] ?? info[.originalImage]) as? UIImage else { owner.result([]); return }
            owner.result([page])
        }
    }
}
