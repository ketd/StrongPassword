import AppKit
import SwiftUI
import Testing
@testable import StrongPassword

@MainActor private func passwordView(in view: NSView) -> PasswordTextView? {
    if let field = view as? PasswordTextView { return field }
    for child in view.subviews {
        if let field = passwordView(in: child) { return field }
    }
    return nil
}

@MainActor private func shiftReturn(in window: NSWindow) throws -> NSEvent {
    try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .shift,
                                 timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                 characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
}

@Test @MainActor func passwordFieldHandlesShiftReturnAndPaste() throws {
    _ = NSApplication.shared
    var value = "a🔒b"
    var submissions = 0
    let binding = Binding(get: { value }, set: { value = $0 })
    let field = GopassPasswordEditor(text: binding, revealed: false) { submissions += 1 }
    let host = NSHostingView(rootView: field.frame(width: 210, height: 26))
    let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize),
                          styleMask: [.titled], backing: .buffered, defer: false)
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    let editor = try #require(passwordView(in: host))
    try #require(window.makeFirstResponder(editor))
    #expect(editor.string == "•••")
    editor.insertNewline(nil)
    #expect(submissions == 1)
    #expect(value == "a🔒b")
    editor.setSelectedRange(NSRange(location: 2, length: 0))
    editor.keyDown(with: try shiftReturn(in: window))
    #expect(value == "a🔒\nb")
    #expect(editor.string == "••\n•")
    #expect(editor.selectedRange().location == 3)
    editor.insertNewline(nil)
    #expect(value == "a🔒\n\nb")
    #expect(submissions == 1)
    editor.configure(value: binding, revealed: true)
    #expect(editor.string == value)
    #expect(editor.selectedRange().location == 5)
    let event = try shiftReturn(in: window)
    #expect(editor.performKeyEquivalent(with: event))
    #expect(value == "a🔒\n\n\nb")
    editor.configure(value: binding, revealed: false)
    #expect(editor.string == "••\n\n\n•")
    editor.selectAll(nil)
    editor.insertText("single", replacementRange: editor.selectedRange())
    #expect(value == "single")

    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }
    let pasted = "first\r\n\nusername: hidden\nlast"
    editor.selectAll(nil)
    try #require(pasteboard.setString(pasted, forType: .string))
    try #require(editor.readSelection(from: pasteboard))
    #expect(value == pasted)
    #expect(editor.string == "•••••\n\n••••••••••••••••\n••••")
    editor.insertNewline(nil)
    editor.insertText("more", replacementRange: editor.selectedRange())
    window.makeFirstResponder(nil)
    #expect(value == pasted + "\nmore")
    #expect(submissions == 1)
}

@Test @MainActor func accountEditorExpandsWithoutLosingPasswordFocus() async throws {
    _ = NSApplication.shared
    let record = AccountRecord(title: "test/example", password: "abc", gopassPath: "test/example")
    let host = NSHostingView(rootView: AccountEditor(record: record, isNew: false).environmentObject(AccountStore()))
    let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize),
                          styleMask: [.titled], backing: .buffered, defer: false)
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    let editor = try #require(passwordView(in: host))
    let scroll = try #require(editor.enclosingScrollView)
    let compact = scroll.frame.size
    #expect(compact.height < 35)
    try #require(window.makeFirstResponder(editor))
    editor.setSelectedRange(NSRange(location: 3, length: 0))
    editor.keyDown(with: try shiftReturn(in: window))
    await Task.yield()
    window.setContentSize(host.fittingSize)
    host.layoutSubtreeIfNeeded()
    #expect(window.firstResponder === editor)
    #expect(scroll.frame.height >= 100)
    #expect(scroll.frame.width > compact.width)
    #expect(scroll.hasVerticalScroller)
    editor.deleteBackward(nil)
    await Task.yield()
    window.setContentSize(host.fittingSize)
    host.layoutSubtreeIfNeeded()
    #expect(scroll.frame.height == compact.height)
    #expect(editor.string == "•••")

    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }
    try #require(pasteboard.setString("first\nsecond\nthird", forType: .string))
    editor.selectAll(nil)
    try #require(editor.readSelection(from: pasteboard))
    await Task.yield()
    window.setContentSize(host.fittingSize)
    host.layoutSubtreeIfNeeded()
    #expect(scroll.frame.height >= 100)
    #expect(editor.string == "•••••\n••••••\n•••••")
    #expect(window.firstResponder === editor)
}

@Test @MainActor func existingMultilinePasswordOpensExpandedAndMasked() throws {
    _ = NSApplication.shared
    let record = AccountRecord(title: "test/example", password: "one\n\n二", gopassPath: "test/example")
    let host = NSHostingView(rootView: AccountEditor(record: record, isNew: false).environmentObject(AccountStore()))
    let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize),
                          styleMask: [.titled], backing: .buffered, defer: false)
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    let editor = try #require(passwordView(in: host))
    let scroll = try #require(editor.enclosingScrollView)
    #expect(scroll.frame.height >= 100)
    #expect(scroll.hasVerticalScroller)
    #expect(editor.string == "•••\n\n•")
}
