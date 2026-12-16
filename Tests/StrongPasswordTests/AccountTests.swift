import Foundation
import Security
import Testing
@testable import StrongPassword

@Test func validationAndSearch() throws {
    var record = AccountRecord(title: "  Example  ", website: "example.com", username: " user ", password: " secret ")
    let saved = try record.preparedForSave()
    #expect(saved.title == "Example")
    #expect(saved.username == "user")
    #expect(saved.password == " secret ")
    #expect(saved.matches("EXAMPLE"))
    #expect(saved.matches(" USER "))
    #expect(!saved.matches("secret"))
    record.title = " \n "
    #expect(throws: (any Error).self) { try record.preparedForSave() }
    #expect(try JSONDecoder().decode(AccountRecord.self, from: JSONEncoder().encode(saved)) == saved)
}

@Test func notesPersistAndLegacyRecordsRemainReadable() throws {
    let record = AccountRecord(title: "Example", username: "user", password: "password",
                               notes: "第一行\n第二行\n")
    let data = try JSONEncoder().encode(record)
    #expect(try JSONDecoder().decode(AccountRecord.self, from: data) == record)
    var legacy = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    legacy.removeValue(forKey: "notes")
    let restored = try JSONDecoder().decode(AccountRecord.self, from: JSONSerialization.data(withJSONObject: legacy))
    #expect(restored.notes.isEmpty)
    #expect(restored.id == record.id)
    #expect(restored.password == record.password)
}

@Test func gopassPreservesPasswordAndNotesWhileCleaningSingleLineFields() throws {
    let record = AccountRecord(title: " web\n/example\r\n ", website: " https://exa\rmple.com\n ",
                               username: " us\u{2028}er\u{2029} ", password: " pass\r\nword\u{0085} ",
                               notes: "第一行\n第二行\n", gopassPath: " web\n/example\r\n ")
    let saved = try record.preparedForSave()
    #expect(saved.title == "web/example")
    #expect(saved.gopassPath == "web/example")
    #expect(saved.website == "https://example.com")
    #expect(saved.username == "user")
    #expect(saved.password == record.password)
    #expect(saved.notes == record.notes)
    for newline in ["\n", "\r", "\r\n", "\u{0085}", "\u{2028}", "\u{2029}"] {
        #expect(AccountRecord.singleLine("a" + newline + "b") == "ab")
    }
    var invalid = record
    invalid.password = "\r\n"
    #expect(!invalid.isValid)
    #expect(throws: AccountStorageError.self) { try invalid.preparedForSave() }

    var keychain = record
    keychain.gopassPath = nil
    #expect(try keychain.preparedForSave().password == " password ")
}

@Test func generatedAccountPasswordsMeetDefaults() throws {
    let options = PasswordOptions()
    let allowed = Set(options.selectedCharacterSets.flatMap(\.characters))
    for _ in 0..<100 {
        let password = try PasswordGenerator.generate(options: options)
        #expect(password.count == 24)
        #expect(Set(password).isSubset(of: allowed))
        for characterSet in options.selectedCharacterSets {
            #expect(!Set(password).isDisjoint(with: characterSet.characters))
        }
    }
}

@Test func passwordColoringPreservesEveryCharacter() {
    let alphabet = String(PasswordOptions(excludeAmbiguous: false).selectedCharacterSets.flatMap(\.characters))
    for sample in [alphabet, String(repeating: "aA2!", count: 32), "[]()_*#%@"] {
        let formatted = PasswordCharacterType.formatted(sample)
        #expect(String(formatted.characters) == sample)
    }
}

@Test func strengthEstimateUsesCurrentCharacterRules() {
    var options = PasswordOptions(length: 2, includeUppercase: false, includeSymbols: false)
    #expect(options.minimumLength == 2)
    #expect(options.estimatedBits == 7) // One lowercase letter and one digit, 25 × 8 choices before shuffling.
    options.requireEachEnabledSet = false
    #expect(options.minimumLength == 1)
    #expect(options.estimatedBits == 10)
    options.includeLowercase = false
    options.includeDigits = false
    #expect(options.estimatedBits == 0)
}

private final class MemoryRepository: AccountRepository, @unchecked Sendable {
    var records: [AccountRecord] = []
    var fails = false
    var syncFails = false
    var syncCalls = 0
    func load() throws -> [AccountRecord] {
        if fails { throw AccountStorageError.keychain(errSecAuthFailed) }
        return records
    }
    func save(_ record: AccountRecord, isNew: Bool) throws {
        if fails { throw AccountStorageError.keychain(errSecAuthFailed) }
        records.removeAll { $0.id == record.id }
        records.append(record)
    }
    func delete(_ record: AccountRecord) throws {
        if fails { throw AccountStorageError.keychain(errSecAuthFailed) }
        records.removeAll { $0.id == record.id }
    }
    func sync() throws {
        syncCalls += 1
        if syncFails { throw GopassError.timedOut }
    }
}

@Test @MainActor func failedWritesPreserveAccounts() async throws {
    let repository = MemoryRepository()
    let store = AccountStore(repository: repository, backend: .keychain)
    var record = AccountRecord(title: "Example", username: "user", password: "password", notes: "original note")
    try await store.save(record, isNew: true)
    record.password = "changed"
    record.notes = "changed note\n第二行"
    repository.fails = true
    await #expect(throws: (any Error).self) { try await store.save(record, isNew: false) }
    #expect(store.records.first?.password == "password")
    #expect(store.records.first?.notes == "original note")
    await #expect(throws: (any Error).self) { try await store.delete(record) }
    #expect(store.records.count == 1)
    await store.reload()
    #expect(store.loadError != nil)
    repository.fails = false
    await store.reload()
    #expect(store.loadError == nil)
    #expect(store.records.count == 1)
    try await store.save(record, isNew: false)
    #expect(store.records.count == 1)
    #expect(store.records.first?.password == "changed")
    #expect(store.records.first?.notes == record.notes)
    try await store.delete(record)
    #expect(store.records.isEmpty)
    #expect(repository.syncCalls == 0)
}

@Test @MainActor func gopassMutationsSyncAndRemoteFailuresPreserveLocalSuccess() async throws {
    let repository = MemoryRepository()
    let store = AccountStore(repository: repository, backend: .gopass)
    var record = AccountRecord(title: "test", password: "password", notes: "original", gopassPath: "test")
    try await store.save(record, isNew: true)
    #expect(repository.syncCalls == 1)
    #expect(store.syncStatus == "Git 已同步")
    record.notes = "updated"
    repository.syncFails = true
    try await store.save(record, isNew: false)
    #expect(repository.syncCalls == 2)
    #expect(repository.records.first?.notes == "updated")
    #expect(store.records.count == 1)
    #expect(store.syncError != nil)
    #expect(!store.isBusy)
    repository.syncFails = false
    try await store.sync()
    #expect(repository.syncCalls == 3)
    #expect(store.syncError == nil)
    repository.fails = true
    await #expect(throws: (any Error).self) { try await store.save(record, isNew: false) }
    await #expect(throws: (any Error).self) { try await store.delete(record) }
    #expect(repository.syncCalls == 3)
    repository.fails = false
    repository.syncFails = true
    try await store.delete(record)
    #expect(repository.syncCalls == 4)
    #expect(store.records.isEmpty)
    #expect(repository.records.isEmpty)
    #expect(store.syncError != nil)
    #expect(!store.isBusy)
}

@Test @MainActor func gopassSummariesDoNotRetainMultilinePasswordsOrNotes() async throws {
    let repository = MemoryRepository()
    let store = AccountStore(repository: repository, backend: .gopass)
    let record = AccountRecord(title: "test", password: "first\nsecond\n", notes: "private note", gopassPath: "test")
    try await store.save(record, isNew: true)
    #expect(store.records.first?.password == "")
    #expect(repository.records.first?.password == record.password)
    #expect(store.records.first?.notes == "")
    #expect(repository.records.first?.notes == record.notes)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["STRONGPASSWORD_TEST_KEYCHAIN"] == "1"))
func keychainRoundTrip() throws {
    let service = "local.strong-password.tests.\(UUID().uuidString)"
    let repository = KeychainAccountRepository(service: service)
    var record = AccountRecord(title: "Test", username: "test-user", password: "test-only-password", notes: "测试备注\n第二行")
    print("Keychain integration: initial read")
    #expect(try repository.load().isEmpty)
    print("Keychain integration: insert")
    try repository.save(record, isNew: true)
    defer { try? repository.delete(id: record.id) }
    // A fresh repository exercises persistence independently of UI memory.
    print("Keychain integration: persisted read")
    #expect(try KeychainAccountRepository(service: service).load().first?.password == record.password)
    #expect(try KeychainAccountRepository(service: service).load().first?.notes == record.notes)
    #expect(throws: (any Error).self) { try repository.save(record, isNew: true) }
    record.password = "updated-test-password"
    record.notes = ""
    try repository.save(record, isNew: false)
    #expect(try repository.load().count == 1)
    #expect(try repository.load().first?.password == record.password)
    #expect(try repository.load().first?.notes == "")
    try repository.delete(id: record.id)
    #expect(try repository.load().isEmpty)
    #expect(throws: (any Error).self) { try repository.save(record, isNew: false) }
}
