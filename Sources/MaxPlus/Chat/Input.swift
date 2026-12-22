import SwiftUI

/// Keep AppKit's selection, undo, dictation and marked-text semantics.
struct PromptEditor: NSViewRepresentable {
    @Environment(\.tensorTheme) private var ui
    @Binding var text: String
    @Binding var height: CGFloat
    @Binding var focused: Bool
    let ticket: Int
    let selection: UUID?
    let submit: () -> Void
    let stopResponse: (() -> Void)?
    let paste: (Data) -> Void
    let attach: ([URL]) -> Void

    final class Editor: NSTextView {
        var submit: (() -> Void)?
        var stopResponse: (() -> Void)?
        var acceptImage: ((Data) -> Void)?
        var acceptFiles: (([URL]) -> Void)?
        override func keyDown(with event: NSEvent) {
            // NSTextView can consume Escape before the SwiftUI menu command sees it.
            // Keep input-method cancellation and modified shortcuts in the responder chain.
            if event.keyCode == 53, let stopResponse, !hasMarkedText(),
                event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
            {
                stopResponse()
                return
            }
            if (event.keyCode == 36 || event.keyCode == 76) && !hasMarkedText() {
                if event.modifierFlags.contains(.shift) || event.modifierFlags.contains(.option) {
                    insertNewlineIgnoringFieldEditor(nil)
                } else {
                    submit?()
                }
                return
            }
            super.keyDown(with: event)
        }
        override func paste(_ sender: Any?) {
            let clipboard = NSPasteboard.general
            if let files = clipboard.readObjects(
                forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
                !files.isEmpty
            {
                acceptFiles?(files)
                return
            }
            if let image = clipboard.data(forType: .png) ?? clipboard.data(forType: .tiff) {
                acceptImage?(image)
                return
            }
            pasteAsPlainText(sender)
        }
    }
    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var host: PromptEditor
        let editorUndo = UndoManager()
        func undoManager(for view: NSTextView) -> UndoManager? { editorUndo }
        var ticket = -1
        var lastWidth: CGFloat = 0
        init(_ host: PromptEditor) { self.host = host }
        func textDidBeginEditing(_ notification: Notification) { host.focused = true }
        func textDidEndEditing(_ notification: Notification) { host.focused = false }
        func textDidChange(_ notification: Notification) {
            guard let v = notification.object as? NSTextView else { return }
            host.text = v.string
            measure(v)
        }
        func measure(_ view: NSTextView) {
            guard let lm = view.layoutManager, let container = view.textContainer else { return }
            lm.ensureLayout(for: container)
            let h = max(33, min(168, ceil(lm.usedRect(for: container).height + 10)))
            if host.height != h { Task { @MainActor in self.host.height = h } }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let view = Editor(frame: NSRect(x: 0, y: 0, width: 400, height: 33))
        view.isRichText = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.textColor = .labelColor
        view.textContainerInset = NSSize(width: 0, height: 4)
        view.textContainer?.widthTracksTextView = true
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.autoresizingMask = [.width]
        view.font = .systemFont(ofSize: ui.type.input)
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.delegate = context.coordinator
        view.setAccessibilityLabel("Message 0xTensor")
        scroll.documentView = view
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? Editor else { return }
        if view.font?.pointSize != ui.type.input { view.font = .systemFont(ofSize: ui.type.input) }
        let coord = context.coordinator
        let changedChat = coord.host.selection != selection
        coord.host = self
        view.submit = submit
        view.stopResponse = stopResponse
        view.acceptImage = paste
        view.acceptFiles = attach
        if view.string != text || changedChat {
            view.string = text
            coord.editorUndo.removeAllActions()
            view.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
            coord.measure(view)
        }
        if coord.lastWidth != scroll.bounds.width {
            coord.lastWidth = scroll.bounds.width
            coord.measure(view)
        }
        if coord.ticket != ticket {
            coord.ticket = ticket
            DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        }
    }
}
