import AppKit
import SwiftUI
import Testing
@testable import StrongPassword

// Give the offscreen controls the same appearance as a foreground Mac window.
@MainActor private final class PreviewWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
}

@MainActor private func firstTable(in view: NSView) -> NSTableView? {
    if let table = view as? NSTableView { return table }
    for child in view.subviews {
        if let table = firstTable(in: child) { return table }
    }
    return nil
}

private struct PreviewRepository: AccountRepository {
    enum Sample { case standard, keychain, empty, longPath, unavailable }
    var sample: Sample = .standard

    func load() throws -> [AccountRecord] {
        switch sample {
        case .keychain:
            return [AccountRecord(title: "工作邮箱", website: "https://mail.example.org",
                                  username: "sample@example.org", password: "Preview only", notes: "团队邮箱")]
        case .empty:
            return []
        case .unavailable:
            throw GopassError.timedOut
        case .longPath:
            let long = String(repeating: "Demo-account-", count: 6)
            return ["工作/项目管理/团队账号/测试环境/\(long)", "个人/邮箱/\(long)"].map {
                AccountRecord(title: $0, gopassPath: $0)
            }
        case .standard:
            break
        }
        return [
            "个人/邮箱/Demo Mail", "个人/影音/Sample Music", "个人/阅读/Demo Books",
            "工作/开发/Demo Code", "工作/开发/Sample Cloud", "工作/设计/Demo",
            "工作/设计/Sample Studio", "工作/项目管理/Demo Tasks", "Wi-Fi"
        ].map { AccountRecord(title: $0, gopassPath: $0) }
    }

    func read(_ record: AccountRecord) throws -> AccountRecord {
        Issue.record("Browsing must not request account secrets")
        throw GopassError.invalidPath
    }

    func save(_ record: AccountRecord, isNew: Bool) { Issue.record("Unexpected save in preview") }
    func delete(_ record: AccountRecord) { Issue.record("Unexpected deletion in preview") }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["STRONGPASSWORD_PREVIEWS"] == "1"))
@MainActor func renderWorkspacePreviews() async throws {
    _ = NSApplication.shared
    let directory = URL(fileURLWithPath: ".build/previews", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    // The app artwork stands in for a mock website icon. Never contact a site in a preview.
    let artwork = try Data(contentsOf: URL(fileURLWithPath: "Support/AppIcon.png"))
    let icons = WebsiteIcons { _ in artwork }
    let store = AccountStore(repository: PreviewRepository(), backend: .gopass, icons: icons)
    await store.reload()
    await icons.load(id: "gopass/工作/设计/Demo", website: "https://design.example.com")

    for scheme in [ColorScheme.light, .dark] {
        let dark = scheme == .dark
        let size = dark ? NSSize(width: 880, height: 660) : NSSize(width: 960, height: 700)
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)

        @MainActor func capture(_ view: some View, _ name: String, size: NSSize? = nil,
                                accounts: AccountStore = store) async throws {
            let host = NSHostingView(rootView: view
                .environmentObject(accounts)
                .frame(width: size?.width, height: size?.height)
                .background(Color(nsColor: .windowBackgroundColor))
                .environment(\.colorScheme, scheme)
                .environment(\.controlActiveState, .key))
            host.appearance = appearance
            let window = PreviewWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize),
                                  styleMask: [.titled], backing: .buffered, defer: false)
            window.appearance = appearance
            window.contentView = host
            defer { window.contentView = nil }
            host.layoutSubtreeIfNeeded()
            // Allow SwiftUI's initial generation and in-memory account reload to settle.
            try await Task.sleep(for: .milliseconds(100))
            window.setContentSize(host.fittingSize)
            host.layoutSubtreeIfNeeded()
            if let size {
                #expect(host.bounds.size == size)
            } else {
                #expect(host.bounds.height <= 660)
            }
            if let table = firstTable(in: host) {
                _ = window.makeFirstResponder(table)
                if name == "accounts-wide" {
                    try #require(table.numberOfRows == 9)
                    table.selectRowIndexes(IndexSet(integer: 2), byExtendingSelection: false)
                    await Task.yield()
                    host.layoutSubtreeIfNeeded()
                    #expect(table.selectedRow == 2)
                }
            }
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let data = try #require(bitmap.representation(using: .png, properties: [:]))
            let file = "\(name)-\(dark ? "dark" : "light").png"
            try data.write(to: directory.appendingPathComponent(file))
        }

        try await capture(WorkspaceView(section: .generator), "generator", size: size)
        try await capture(WorkspaceView(section: .accounts), "accounts", size: size)
        if !dark {
            let wide = NSSize(width: 1280, height: 800)
            try await capture(WorkspaceView(), "accounts-wide", size: wide)
            try await capture(WorkspaceView(section: .generator), "generator-wide", size: wide)
        }
        if dark {
            let long = PasswordOptions(length: 128, count: 50)
            let generator = PasswordGeneratorView(section: .constant(.generator), options: long)
            try await capture(generator, "long-passwords", size: size)
            for sample in [PreviewRepository.Sample.keychain, .empty, .longPath, .unavailable] {
                let local = AccountStore(repository: PreviewRepository(sample: sample),
                                         backend: sample == .keychain ? .keychain : .gopass, icons: icons)
                await local.reload()
                try await capture(WorkspaceView(section: .accounts), String(describing: sample), size: size, accounts: local)
            }
        }

        let path = "工作/设计/Demo"
        var draft = AccountRecord(title: path, website: "https://design.example.com",
                                  username: "demo@example.com", password: "Preview only", gopassPath: path)
        try await capture(AccountEditor(record: draft, isNew: true), "editor")
        draft.password = "Preview only\nSecond line\nThird line"
        draft.notes = "设计团队的共享工作区"
        try await capture(AccountEditor(record: draft, isNew: false), "editor-multiline")
    }
}
