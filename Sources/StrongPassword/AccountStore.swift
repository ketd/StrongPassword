import Foundation
import Security
import SwiftUI

struct AccountRecord: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var title = ""
    var website = ""
    var username = ""
    var password = ""
    var notes = ""
    var updatedAt = Date()
    var gopassPath: String?
    var originalSecret: String?

    var isValid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (gopassPath != nil || !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            && password.contains(where: { !$0.isNewline })
    }

    func matches(_ search: String) -> Bool {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty || [title, website, username].contains {
            $0.localizedStandardContains(query)
        }
    }

    func preparedForSave() throws -> AccountRecord {
        var record = self
        record.title = Self.singleLine(title).trimmingCharacters(in: .whitespaces)
        record.website = Self.singleLine(website).trimmingCharacters(in: .whitespaces)
        record.username = Self.singleLine(username).trimmingCharacters(in: .whitespaces)
        if let gopassPath {
            record.gopassPath = Self.singleLine(gopassPath).trimmingCharacters(in: .whitespaces)
        } else {
            record.password = Self.singleLine(password)
        }
        guard record.isValid else { throw AccountStorageError.invalidRecord }
        record.updatedAt = Date()
        return record
    }

    static func singleLine(_ value: String) -> String {
        value.components(separatedBy: .newlines).joined()
    }
}

extension AccountRecord {
    // Older Keychain records predate notes; keep them readable without migration.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        title = try values.decode(String.self, forKey: .title)
        website = try values.decode(String.self, forKey: .website)
        username = try values.decode(String.self, forKey: .username)
        password = try values.decode(String.self, forKey: .password)
        notes = try values.decodeIfPresent(String.self, forKey: .notes) ?? ""
        updatedAt = try values.decode(Date.self, forKey: .updatedAt)
        gopassPath = try values.decodeIfPresent(String.self, forKey: .gopassPath)
        originalSecret = try values.decodeIfPresent(String.self, forKey: .originalSecret)
    }
}

enum AccountStorageError: LocalizedError {
    case invalidRecord
    case corruptData
    case keychain(OSStatus)

    var errorDescription: String? {
        switch self {
        case .invalidRecord:
            return "请填写账户名称、用户名和密码。"
        case .corruptData:
            return "账户数据无法读取，原有钥匙串记录未作更改。"
        case .keychain(let status):
            let detail = SecCopyErrorMessageString(status, nil) as String? ?? "未知错误"
            return "钥匙串操作失败（\(status)）：\(detail)"
        }
    }
}

protocol AccountRepository: Sendable {
    func load() throws -> [AccountRecord]
    func read(_ record: AccountRecord) throws -> AccountRecord
    func save(_ record: AccountRecord, isNew: Bool) throws
    func delete(_ record: AccountRecord) throws
    func sync() throws
}

extension AccountRepository {
    func read(_ record: AccountRecord) throws -> AccountRecord { record }
    func sync() throws {}
}

struct KeychainAccountRepository: AccountRepository {
    let service: String

    init(service: String = "local.strong-password.app.accounts.v1") {
        self.service = service
    }

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrSynchronizable as String: false]
    }

    func load() throws -> [AccountRecord] {
        var request = query
        request[kSecReturnAttributes as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess else { throw AccountStorageError.keychain(status) }
        guard let items = result as? [[String: Any]] else {
            throw AccountStorageError.corruptData
        }
        return try items.map { item in
            guard let account = item[kSecAttrAccount as String] as? String else {
                throw AccountStorageError.corruptData
            }
            // macOS requires individual data queries for password items.
            var dataQuery = query
            dataQuery[kSecAttrAccount as String] = account
            dataQuery[kSecReturnData as String] = true
            dataQuery[kSecMatchLimit as String] = kSecMatchLimitOne
            var value: CFTypeRef?
            let readStatus = SecItemCopyMatching(dataQuery as CFDictionary, &value)
            guard readStatus == errSecSuccess else { throw AccountStorageError.keychain(readStatus) }
            guard let data = value as? Data,
                  let record = try? JSONDecoder().decode(AccountRecord.self, from: data),
                  account == record.id.uuidString else {
                throw AccountStorageError.corruptData
            }
            return record
        }
    }

    func save(_ record: AccountRecord, isNew: Bool) throws {
        let value = try record.preparedForSave()
        var request = query
        request[kSecAttrAccount as String] = value.id.uuidString
        let data = try JSONEncoder().encode(value)
        let status: OSStatus
        if isNew {
            request[kSecValueData as String] = data
            request[kSecAttrLabel as String] = "StrongPassword Account"
            request[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(request as CFDictionary, nil)
        } else {
            status = SecItemUpdate(request as CFDictionary,
                                   [kSecValueData as String: data] as CFDictionary)
        }
        guard status == errSecSuccess else { throw AccountStorageError.keychain(status) }
    }

    func delete(id: UUID) throws {
        var request = query
        request[kSecAttrAccount as String] = id.uuidString
        let status = SecItemDelete(request as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw AccountStorageError.keychain(status)
        }
    }

    func delete(_ record: AccountRecord) throws { try delete(id: record.id) }
}

enum AccountBackend: String, CaseIterable, Identifiable {
    case gopass = "gopass"
    case keychain = "本机钥匙串"
    var id: String { rawValue }
}

@MainActor
final class AccountStore: ObservableObject {
    @Published private(set) var records: [AccountRecord] = []
    @Published private(set) var loadError: String?
    @Published private(set) var isBusy = false
    @Published private(set) var syncStatus = ""
    @Published private(set) var syncError: String?
    @Published private(set) var backend = AccountBackend.gopass
    let icons: WebsiteIcons
    private var repository: any AccountRepository

    init(repository: any AccountRepository = GopassAccountRepository(), backend: AccountBackend = .gopass,
         icons: WebsiteIcons = WebsiteIcons()) {
        self.repository = repository
        self.backend = backend
        self.icons = icons
    }

    func select(_ backend: AccountBackend) async {
        guard !isBusy else { return }
        self.backend = backend
        repository = backend == .gopass ? GopassAccountRepository() : KeychainAccountRepository()
        records = []
        syncStatus = ""
        syncError = nil
        await reload()
    }

    func reload() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try await loadSummaries(repository)
        } catch {
            records = []
            loadError = error.localizedDescription
        }
    }

    func read(_ record: AccountRecord) async throws -> AccountRecord {
        guard !isBusy else { throw GopassError.busy }
        isBusy = true
        defer { isBusy = false }
        let repository = repository
        let value = try await Task.detached { try repository.read(record) }.value
        icons.update(id: value.iconID, website: value.website)
        return value
    }

    func fetchWebsiteIcon(_ record: AccountRecord) async throws {
        guard !isBusy else { throw GopassError.busy }
        if icons.retryIfKnown(id: record.iconID) { return }
        if backend == .gopass && record.website.isEmpty {
            // A user-initiated request for this entry only. Keep the decrypted
            // document out of the inspector and never put it on the clipboard.
            isBusy = true
            defer { isBusy = false }
            let repository = repository
            let website = try await Task.detached { try repository.read(record).website }.value
            try Task.checkCancellation()
            icons.update(id: record.iconID, website: website)
        } else {
            icons.update(id: record.iconID, website: record.website)
        }
    }

    func save(_ record: AccountRecord, isNew: Bool) async throws {
        guard !isBusy else { throw GopassError.busy }
        let value = try record.preparedForSave()
        isBusy = true
        defer { isBusy = false }
        let repository = repository
        try await Task.detached { try repository.save(value, isNew: isNew) }.value
        icons.update(id: value.iconID, website: value.website)
        records.removeAll { $0.id == value.id }
        records.insert(summary(value), at: 0)
        if backend == .gopass {
            // A remote failure must not turn a successful local save into a retryable insert.
            do { try await synchronize(repository) } catch { /* Reported through syncError. */ }
        }
    }

    func delete(_ record: AccountRecord) async throws {
        guard !isBusy else { throw GopassError.busy }
        isBusy = true
        defer { isBusy = false }
        let repository = repository
        try await Task.detached { try repository.delete(record) }.value
        icons.remove(id: record.iconID)
        records.removeAll { $0.id == record.id }
        if backend == .gopass {
            do { try await synchronize(repository) } catch { /* Local deletion already succeeded. */ }
        }
    }

    func sync() async throws {
        guard !isBusy else { throw GopassError.busy }
        isBusy = true
        defer { isBusy = false }
        try await synchronize(repository)
    }

    private func summary(_ record: AccountRecord) -> AccountRecord {
        var value = record
        if backend == .gopass {
            value.password = ""
            value.notes = ""
            value.originalSecret = nil
        }
        return value
    }

    private func loadSummaries(_ repository: any AccountRepository) async throws {
        let refreshed = try await Task.detached { try repository.load() }.value.map(summary)
        icons.reconcile(previous: records, current: refreshed)
        records = refreshed
        loadError = nil
    }

    private func synchronize(_ repository: any AccountRepository) async throws {
        syncStatus = "正在同步 Git…"
        syncError = nil
        do {
            try await Task.detached { try repository.sync() }.value
            syncStatus = "Git 已同步"
        } catch {
            syncStatus = "Git 同步失败，本地修改已保留"
            syncError = error.localizedDescription
            throw error
        }
        // Sync may pull entries changed elsewhere. Refresh summaries without decrypting them.
        do {
            try await loadSummaries(repository)
        } catch {
            loadError = error.localizedDescription
        }
    }
}
