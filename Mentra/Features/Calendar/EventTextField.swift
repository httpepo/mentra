import AppKit
import SwiftUI

struct EventTextField: NSViewRepresentable {
    @Binding var text: String
    let prompt: String
    let submit: () -> Void

    func makeNSView(context: Context) -> NSTextField {
        let field = SelfFocusingTextField()
        let font = NSFont.systemFont(ofSize: 12, weight: .medium)
        field.appearance = NSAppearance(named: .darkAqua)
        field.font = font
        field.textColor = .white
        field.placeholderAttributedString = NSAttributedString(
            string: prompt, attributes: [.font: font, .foregroundColor: NSColor.white.withAlphaComponent(0.35)])
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.cell?.setAccessibilityLabel("New Event")
        field.delegate = context.coordinator
        field.onEdit = { [coordinator = context.coordinator] in coordinator.parent.text = $0 }
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: EventTextField

        init(parent: EventTextField) {
            self.parent = parent
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            guard command == #selector(NSResponder.insertNewline(_:)) else { return false }
            parent.submit()
            return true
        }
    }
}

private final class SelfFocusingTextField: NSTextField {
    var onEdit: (String) -> Void = { _ in }
    private var edits: NSObjectProtocol?

    deinit { edits.map(NotificationCenter.default.removeObserver) }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window, currentEditor() == nil, window.makeFirstResponder(self) else { return }
        currentEditor()?.selectedRange = NSRange(location: stringValue.utf16.count, length: 0)
    }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        if let editor = currentEditor() as? NSTextView { followUncommittedText(in: editor) }
        return true
    }

    private func followUncommittedText(in editor: NSTextView) {
        editor.inlinePredictionType = .no
        edits.map(NotificationCenter.default.removeObserver)
        edits = NotificationCenter.default.addObserver(forName: NSTextStorage.didProcessEditingNotification, object: editor.textStorage,
                                                       queue: nil) { [weak self, weak editor] _ in
            MainActor.assumeIsolated {
                guard let self, let editor, editor === self.currentEditor() else { return }
                self.onEdit(editor.string)
            }
        }
    }
}
