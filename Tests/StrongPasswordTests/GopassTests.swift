import Foundation
import Testing
@testable import StrongPassword

@Test func preservesExtraFieldsAndNotes() throws {
    let raw = " old password \nlogin: me@example.com\nurl: https://example.com\notpauth: untouched\n\nnotes: do not lose\nsecond note\n"
    let document = GopassDocument(raw: raw)
    #expect(document.password == " old password ")
    #expect(document.field(GopassDocument.usernameKeys) == "me@example.com")
    #expect(try document.updating(password: document.password, username: "me@example.com", website: "https://example.com") == raw)
    let changed = try document.updating(password: "new-password", username: "new-user", website: "")
    #expect(changed.contains("login: new-user\nurl: \notpauth: untouched\n\nnotes: do not lose\nsecond note\n"))
    #expect(throws: (any Error).self) { try GopassDocument(raw: "---\npassword: value").updating(password: "new", username: "", website: "") }
}

@Test func multilinePasswordsStaySeparateFromMetadata() throws {
    let raw = "old\nlogin: me\nurl: example.com\notpauth: keep\n\nfree text\nnotes: note\n  more\n"
    let original = GopassDocument(raw: raw)
    for password in ["one\ntwo", "\n  第一行\n\nusername: hidden\nurl: hidden\nnotes: hidden\n---\n ",
                     " first\r\nsecond\r\n", "one\rtwo", "line\u{2028}break\n\n"] {
        let saved = try original.updating(password: password, username: "me", website: "example.com")
        let document = GopassDocument(raw: saved)
        #expect(document.password.utf8.elementsEqual(password.utf8))
        #expect(document.field(GopassDocument.usernameKeys) == "me")
        #expect(document.field(GopassDocument.websiteKeys) == "example.com")
        #expect(document.notes == "note\nmore")
        #expect(!saved.contains("hidden"))
        #expect(try document.updating(password: password, username: "me", website: "example.com") == saved)
        #expect(try document.updating(password: "old", username: "me", website: "example.com") == raw)
    }
}

@Test func onlyMarkedMultilinePasswordsAreDecoded() throws {
    let password = "first\nsecond\n"
    let encoded = Data(password.utf8).base64EncodedString()
    let plain = GopassDocument(raw: encoded + "\nfree text\n")
    #expect(plain.password == encoded)
    let marker = "strongpassword-format: multiline-base64-v1"
    #expect(GopassDocument(raw: encoded + "\nnotes: example\n  \(marker)\n").password == encoded)
    #expect(GopassDocument(raw: "not-base64\n\(marker)\n").password.isEmpty)
    let saved = try plain.updating(password: password, username: "me", website: "", notes: "test")
    #expect(saved.hasPrefix(encoded + "\n\(marker)\n"))
    let edited = try GopassDocument(raw: saved).updating(password: "next\nvalue", username: "new",
                                                         website: "example.com", notes: "changed")
    let document = GopassDocument(raw: edited)
    #expect(document.password == "next\nvalue")
    #expect(document.field(GopassDocument.usernameKeys) == "new")
    #expect(document.field(GopassDocument.websiteKeys) == "example.com")
    #expect(document.notes == "changed")
    #expect(edited.contains("\nfree text\n"))
    let restored = try document.updating(password: "single", username: "new", website: "example.com")
    #expect(!restored.contains(marker))
    #expect(GopassDocument(raw: restored).password == "single")
}

@Test func rejectsInvalidPasswordsAndMultilineMetadata() {
    let document = GopassDocument(raw: "\n")
    for invalid in ["", "\r\n\n", "first\nbad\0value", "---"] {
        #expect(throws: GopassError.self) { try document.updating(password: invalid, username: "", website: "") }
    }
    for invalid in ["a\nb", "a\rb", "a\r\nb", "a\0b"] {
        #expect(throws: GopassError.self) { try document.updating(password: "one\ntwo", username: invalid, website: "") }
        #expect(throws: GopassError.self) { try document.updating(password: "one\ntwo", username: "", website: invalid) }
    }
}

@Test func multilineNotesRoundTripWithoutChangingMetadata() throws {
    let raw = "password\nlogin: actual-user\nurl: https://example.com\notpauth: keep\n\nlegacy text\n"
    let notes = "第一行\nusername: only a note\nurl: not metadata\n\n  缩进\n"
    let saved = try GopassDocument(raw: raw).updating(password: "password", username: "actual-user",
                                                    website: "https://example.com", notes: notes)
    let document = GopassDocument(raw: saved)
    #expect(document.notes == notes)
    #expect(document.field(GopassDocument.usernameKeys) == "actual-user")
    #expect(document.field(GopassDocument.websiteKeys) == "https://example.com")
    #expect(saved.contains("otpauth: keep\n\nlegacy text\n"))
    #expect(try document.updating(password: "password", username: "actual-user",
                                  website: "https://example.com", notes: notes) == saved)
    #expect(try document.updating(password: "password", username: "actual-user",
                                  website: "https://example.com", notes: "") == raw)
}

@Test func editingNotesPreservesLegacyFieldsAndFreeText() throws {
    let raw = "password\nnote: old\n  continuation\notpauth: keep\nfree text\n"
    let document = GopassDocument(raw: raw)
    #expect(document.notes == "old\ncontinuation")
    let saved = try document.updating(password: "new", username: "user", website: "", notes: "new note\nnext line")
    #expect(saved == "new\nnotes: new note\n  next line\notpauth: keep\nfree text\nusername: user\n")
    for invalid in ["bad\0note", "bad\rnote"] {
        #expect(throws: (any Error).self) {
            try document.updating(password: "password", username: "", website: "", notes: invalid)
        }
    }
}

@Test func metadataLikeNotesNeverBecomeAccountFields() throws {
    let raw = "password\nnotes: context\n  username: not a login\n  url: not a website\n"
    let document = GopassDocument(raw: raw)
    #expect(document.field(GopassDocument.usernameKeys).isEmpty)
    #expect(document.field(GopassDocument.websiteKeys).isEmpty)
    let saved = try document.updating(password: "password", username: "actual-user", website: "https://example.com",
                                      notes: document.notes)
    #expect(GopassDocument(raw: saved).notes == document.notes)
    #expect(GopassDocument(raw: saved).field(GopassDocument.usernameKeys) == "actual-user")
    #expect(GopassDocument(raw: saved).field(GopassDocument.websiteKeys) == "https://example.com")
}

@Test func validatesExactEntryPaths() throws {
    for path in ["", "../a", "a/../b", "/a", "a//b", "a/*", "-r", "a\nb", "a/", ".gpg-id"] {
        #expect(throws: (any Error).self) { try GopassAccountRepository.validatePath(path) }
    }
    for path in ["websites/example", "账户/测试", "user@example.com", "name with spaces"] {
        try GopassAccountRepository.validatePath(path)
    }
}

@Test func diagnosticsNeverExposeRawSecretMaterial() {
    let sentinel = "DO-NOT-EXPOSE-TEST-SECRET"
    for (diagnostic, expected) in [("Inappropriate ioctl for device", "终端版"),
                                    ("Operation cancelled", "取消"),
                                    ("Bad passphrase", "口令不正确"),
                                    ("No secret key", "解密私钥"),
                                    ("unknown failure", "退出码 11")] {
        let error = GopassError.failure(code: 11, diagnostic: diagnostic + " " + sentinel)
        #expect(error.localizedDescription.contains(expected))
        #expect(!error.localizedDescription.contains(sentinel))
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["STRONGPASSWORD_TEST_GOPASS"] == "1"))
@MainActor func isolatedGopassRoundTrip() async throws {
    // GPG agent socket paths must fit the Unix-domain socket length limit.
    let root = URL(fileURLWithPath: "/tmp").appendingPathComponent("sp-gopass-\(UUID().uuidString)")
    let gnupg = root.appendingPathComponent("gnupg")
    try FileManager.default.createDirectory(at: gnupg, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    defer { try? FileManager.default.removeItem(at: root) }
    var environment = ProcessInfo.processInfo.environment
    environment["GNUPGHOME"] = gnupg.path
    environment["GOPASS_CONFIG"] = root.appendingPathComponent("config").path
    environment["GOPASS_HOMEDIR"] = root.path
    environment["GOPASS_CONFIG_NOSYSTEM"] = "1"
    environment["GIT_AUTHOR_NAME"] = "StrongPassword Test"
    environment["GIT_AUTHOR_EMAIL"] = "test@example.invalid"
    environment["GIT_COMMITTER_NAME"] = "StrongPassword Test"
    environment["GIT_COMMITTER_EMAIL"] = "test@example.invalid"
    environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
    environment.removeValue(forKey: "GPG_TTY")
    environment["TERM"] = "dumb"
    print("Gopass integration: generate isolated key")
    let gpg = ["/opt/homebrew/bin/gpg", "/usr/local/bin/gpg"].first { FileManager.default.isExecutableFile(atPath: $0) }!
    let gpgconf = gpg.replacingOccurrences(of: "/gpg", with: "/gpgconf")
    let agentConfig = gnupg.appendingPathComponent("gpg-agent.conf")
    let terminalPinentry = gpg.replacingOccurrences(of: "/gpg", with: "/pinentry-tty")
    try "pinentry-program \(terminalPinentry)\n".write(to: agentConfig, atomically: true, encoding: .utf8)
    _ = try CommandProcess.run(gpg, arguments: ["--batch", "--pinentry-mode", "loopback", "--passphrase-fd", "0", "--quick-generate-key", "test@example.invalid", "default", "default", "never"], environment: environment, input: "test-only-passphrase\n")
    defer {
        _ = try? CommandProcess.run(gpg.replacingOccurrences(of: "/gpg", with: "/gpgconf"), arguments: ["--kill", "all"], environment: environment)
    }
    let command = GopassCommand(environmentOverrides: environment)
    print("Gopass integration: initialize isolated store")
    let storePath = root.appendingPathComponent("store").path
    _ = try command.run(["init", "--crypto", "gpgcli", "--storage", "gitfs", "--path", storePath, "test@example.invalid"])
    let remotePath = root.appendingPathComponent("remote.git").path
    print("Gopass integration: local Git remote")
    _ = try CommandProcess.run("/usr/bin/git", arguments: ["init", "--bare", remotePath], environment: environment)
    _ = try CommandProcess.run("/usr/bin/git", arguments: ["-C", storePath, "remote", "add", "origin", remotePath], environment: environment)
    let repository = GopassAccountRepository(command: command)
    print("Gopass integration: initial list")
    #expect(try repository.load().isEmpty)
    let path = "test/example"
    var record = AccountRecord(title: path, username: "test-user", password: "dummy-password",
                               notes: "测试备注\nusername: note only\n", gopassPath: path)
    print("Gopass integration: insert")
    try repository.save(record, isNew: true)
    let summaries = try repository.load()
    #expect(summaries.count == 1)
    #expect(summaries[0].password.isEmpty)
    _ = try CommandProcess.run(gpgconf, arguments: ["--reload", "gpg-agent"], environment: environment)
    do {
        _ = try repository.read(summaries[0])
        Issue.record("A locked key with terminal-only pinentry should fail without a TTY")
    } catch {
        // Depending on /dev/tty availability, pinentry-tty reports ENOTTY or cancellation.
        #expect(error.localizedDescription.contains("终端版") || error.localizedDescription.contains("取消 GPG 解锁"))
        #expect(!error.localizedDescription.contains("dummy-password"))
    }
    // Test-only Assuan helper replaces user input, without touching the real agent.
    let fixture = root.appendingPathComponent("test-pinentry")
    try """
    #!/bin/sh
    printf 'OK test fixture\\n'
    while IFS= read -r line; do
        case "$line" in
            GETPIN*) printf 'D test-only-passphrase\\nOK\\n' ;;
            BYE*) printf 'OK\\n'; exit 0 ;;
            *) printf 'OK\\n' ;;
        esac
    done
    """.write(to: fixture, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fixture.path)
    try "pinentry-program \(fixture.path)\n".write(to: agentConfig, atomically: true, encoding: .utf8)
    _ = try CommandProcess.run(gpgconf, arguments: ["--reload", "gpg-agent"], environment: environment)
    record = try repository.read(summaries[0])
    print("Gopass integration: read complete")
    #expect(record.password == "dummy-password")
    #expect(record.username == "test-user")
    #expect(record.notes == "测试备注\nusername: note only\n")
    #expect(throws: (any Error).self) { try repository.save(record, isNew: true) }
    let stale = record
    record.password = "updated-password"
    record.notes = "更新的备注\n第二行"
    print("Gopass integration: update")
    try repository.save(record, isNew: false)
    #expect(try repository.read(record).password == "updated-password")
    #expect(try repository.read(record).notes == record.notes)
    #expect(throws: (any Error).self) { try repository.save(stale, isNew: false) }
    _ = try command.run(["--nosync", "insert", "--force", "--multiline", "--", path],
                        input: "updated-password\nlogin: test-user\notpauth: test-only\n\nnotes: keep this\n")
    var withNotes = try repository.read(record)
    withNotes.password = "changed-with-notes"
    try repository.save(withNotes, isNew: false)
    let retained = try repository.read(record)
    #expect(retained.originalSecret?.contains("otpauth: test-only") == true)
    #expect(retained.originalSecret?.contains("notes: keep this") == true)
    let remoteRefs = try CommandProcess.run("/usr/bin/git", arguments: ["--git-dir", remotePath, "for-each-ref"], environment: environment)
    #expect(remoteRefs.isEmpty)
    print("Gopass integration: sync local remote")
    try repository.sync()
    let syncedRefs = try CommandProcess.run("/usr/bin/git", arguments: ["--git-dir", remotePath, "for-each-ref"], environment: environment)
    #expect(!syncedRefs.isEmpty)
    print("Gopass integration: automatic sync after save, edit and delete")
    let accountStore = AccountStore(repository: repository, backend: .gopass)
    let automatic = AccountRecord(title: "test/automatic", password: "first\r\n\nusername: hidden\nnotes: hidden\n",
                                   notes: "auto-sync note",
                                   gopassPath: "test/automatic")
    try await accountStore.save(automatic, isNew: true)
    #expect(accountStore.syncError == nil)
    let afterSave = try CommandProcess.run("/usr/bin/git", arguments: ["--git-dir", remotePath, "for-each-ref"], environment: environment)
    #expect(afterSave != syncedRefs)
    var edited = try repository.read(automatic)
    #expect(edited.password == automatic.password)
    #expect(edited.username.isEmpty)
    #expect(edited.notes == automatic.notes)
    let firstLine = try command.run(["--nosync", "show", "--password", "--", automatic.title])
    #expect(firstLine.trimmingCharacters(in: .newlines) == Data(automatic.password.utf8).base64EncodedString())
    edited.password = "updated\n  second line\n"
    edited.notes = "updated auto-sync note"
    try await accountStore.save(edited, isNew: false)
    #expect(accountStore.syncError == nil)
    #expect(try repository.read(automatic).password == edited.password)
    let afterEdit = try CommandProcess.run("/usr/bin/git", arguments: ["--git-dir", remotePath, "for-each-ref"], environment: environment)
    #expect(afterEdit != afterSave)
    try await accountStore.delete(edited)
    #expect(accountStore.syncError == nil)
    let afterDelete = try CommandProcess.run("/usr/bin/git", arguments: ["--git-dir", remotePath, "for-each-ref"], environment: environment)
    #expect(afterDelete != afterEdit)
    try repository.delete(record)
    #expect(try repository.load().isEmpty)
    #expect(throws: (any Error).self) { try repository.read(record) }
}
