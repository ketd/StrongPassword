import AppKit
import Carbon.HIToolbox
import SwiftUI

struct GopassPasswordEditor: NSViewRepresentable {
    @Binding var text: String
    let revealed: Bool
    let onSubmit: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true
        let editor = PasswordTextView(frame: scroll.contentView.bounds)
        editor.delegate = editor
        editor.setAccessibilityLabel("密码")
        editor.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        editor.drawsBackground = false
        editor.textContainerInset = NSSize(width: 2, height: 5)
        editor.isVerticallyResizable = true
        editor.autoresizingMask = [.width]
        editor.isRichText = false
        editor.allowsUndo = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isAutomaticTextCompletionEnabled = false
        editor.isContinuousSpellCheckingEnabled = false
        editor.smartInsertDeleteEnabled = false
        if #available(macOS 15.0, *) { editor.writingToolsBehavior = .none }
        scroll.documentView = editor
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let editor = scroll.documentView as? PasswordTextView else { return }
        editor.isEditable = isEnabled
        editor.onSubmit = onSubmit
        editor.configure(value: $text, revealed: revealed)
    }
}

// NSSecureTextField masks line breaks too. Here the hidden text storage contains
// one bullet per Character and real line breaks, so vertical navigation works.
final class PasswordTextView: NSTextView, NSTextViewDelegate {
    var onSubmit: (() -> Void)?
    private var value: Binding<String> = .constant("")
    private var revealed = false
    private var secureInput = false
    private var multiline: Bool { value.wrappedValue.contains(where: \.isNewline) }

    private func mask(_ password: String) -> String {
        String(password.map { $0.isNewline ? "\n" : "•" })
    }

    func configure(value: Binding<String>, revealed: Bool) {
        self.value = value
        let password = value.wrappedValue
        let displayed = revealed ? password : mask(password)
        if string != displayed {
            let selection = Range(selectedRange(), in: string)
            let start = selection.map { string[..<$0.lowerBound].count } ?? 0
            let length = selection.map { string[$0].count } ?? 0
            string = displayed
            let lower = string.index(string.startIndex, offsetBy: min(start, string.count))
            let upper = string.index(lower, offsetBy: length, limitedBy: string.endIndex) ?? string.endIndex
            setSelectedRange(NSRange(lower..<upper, in: string))
        }
        self.revealed = revealed
        let expand = multiline
        if enclosingScrollView?.hasVerticalScroller != expand || isHorizontallyResizable == expand {
            isHorizontallyResizable = !expand
            textContainer?.widthTracksTextView = expand
            enclosingScrollView?.hasVerticalScroller = expand
            if !expand {
                textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            } else if let scroll = enclosingScrollView {
                setFrameSize(NSSize(width: scroll.contentSize.width, height: frame.height))
            }
            scrollRangeToVisible(selectedRange())
        }
    }

    // Mask before AppKit commits the edit. The editable mask has one UTF-16
    // unit per original Character, including CRLF and composed Unicode.
    func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?) -> Bool {
        guard !revealed, let replacementString else { return true }
        replaceMaskedText(in: range, with: replacementString)
        return false
    }

    private func replaceMaskedText(in range: NSRange, with replacement: String) {
        let password = value.wrappedValue
        guard isEditable, range.location != NSNotFound, NSMaxRange(range) <= password.count else { return }
        let start = password.index(password.startIndex, offsetBy: range.location)
        let end = password.index(start, offsetBy: range.length)
        let prefix = password[..<start] + replacement
        let updated = String(prefix + password[end...])
        string = mask(updated)
        setSelectedRange(NSRange(location: min(prefix.count, string.utf16.count), length: 0))
        scrollRangeToVisible(selectedRange())
        value.wrappedValue = updated
    }

    override func readSelection(from pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard !revealed, let pasted = pasteboard.string(forType: .string) else {
            return super.readSelection(from: pasteboard, type: type)
        }
        replaceMaskedText(in: selectedRange(), with: pasted)
        return true
    }

    func textDidChange(_ notification: Notification) {
        if revealed { value.wrappedValue = string }
    }

    private func insertLineBreakIfRequested(_ event: NSEvent) -> Bool {
        guard isEditable, window?.firstResponder === self,
              event.keyCode == kVK_Return || event.keyCode == kVK_ANSI_KeypadEnter,
              event.modifierFlags.intersection([.shift, .command, .option, .control]) == .shift else { return false }
        super.insertNewline(nil)
        return true
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        insertLineBreakIfRequested(event) || super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if !insertLineBreakIfRequested(event) { super.keyDown(with: event) }
    }

    override func insertNewline(_ sender: Any?) {
        if multiline { super.insertNewline(sender) } else { onSubmit?() }
    }

    override func insertTab(_ sender: Any?) { window?.selectNextKeyView(self) }
    override func insertBacktab(_ sender: Any?) { window?.selectPreviousKeyView(self) }

    // Balance secure keyboard entry across focus, sheet dismissal and app switches.
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        stopSecureInput()
        let center = NotificationCenter.default
        center.removeObserver(self, name: NSWindow.didBecomeKeyNotification, object: window)
        center.removeObserver(self, name: NSWindow.didResignKeyNotification, object: window)
        if let newWindow {
            for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
                center.addObserver(self, selector: #selector(keyWindowChanged(_:)), name: name, object: newWindow)
            }
        }
        super.viewWillMove(toWindow: newWindow)
    }

    @objc private func keyWindowChanged(_ notification: Notification) {
        if notification.name == NSWindow.didBecomeKeyNotification, window?.firstResponder === self {
            startSecureInput()
        } else {
            stopSecureInput()
        }
    }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        startSecureInput()
        return true
    }

    override func resignFirstResponder() -> Bool {
        guard super.resignFirstResponder() else { return false }
        stopSecureInput()
        return true
    }

    private func startSecureInput() {
        guard !secureInput, window?.isKeyWindow == true else { return }
        secureInput = EnableSecureEventInput() == noErr
    }

    private func stopSecureInput() {
        guard secureInput else { return }
        DisableSecureEventInput()
        secureInput = false
    }
}
