import Darwin
import Foundation

enum GopassError: LocalizedError {
    case missingExecutable, invalidPath, duplicate, missing, conflict, busy, unsupportedFormat
    case commandFailed(Int32), timedOut
    case terminalPinentry, unlockCancelled, badPassphrase, missingSecretKey

    static func failure(code: Int32, diagnostic: String) -> GopassError {
        let message = diagnostic.lowercased()
        if ["inappropriate ioctl", "not a tty", "no pinentry", "cannot open /dev/tty"].contains(where: message.contains) {
            return .terminalPinentry
        }
        if message.contains("cancelled") || message.contains("canceled") { return .unlockCancelled }
        if message.contains("bad passphrase") { return .badPassphrase }
        if message.contains("no secret key") { return .missingSecretKey }
        return .commandFailed(code)
    }

    var errorDescription: String? {
        switch self {
        case .missingExecutable: return "未找到 gopass。请安装到 /opt/homebrew/bin、/usr/local/bin 或 PATH 中。"
        case .invalidPath: return "请填写有效的 gopass 条目路径，例如 websites/example。路径不能包含 ..、通配符或控制字符。"
        case .duplicate: return "此路径已有条目，请使用其他路径，或从列表打开后编辑。"
        case .missing: return "条目已不存在，请刷新账户列表。"
        case .conflict: return "条目已被其他程序修改，请取消编辑并重新打开，避免覆盖新内容。"
        case .busy: return "正在操作存储，请稍后重试。"
        case .unsupportedFormat: return "无法处理此条目格式。请检查密码和字段内容，或在终端使用 gopass edit 编辑。"
        case .terminalPinentry: return "GPG 正在使用终端版解锁程序，无法在 App 中输入口令。请配置 pinentry-mac 并重新加载 gpg-agent 后重试。"
        case .unlockCancelled: return "已取消 GPG 解锁，密码未读取。再次点击可重新解锁。"
        case .badPassphrase: return "GPG 私钥口令不正确，请重试。"
        case .missingSecretKey: return "当前 GPG 环境找不到此条目的解密私钥，请检查密钥和 GNUPGHOME 配置。"
        case .commandFailed(let code):
            return "gopass 操作失败（退出码 \(code)）。请检查终端 gopass 的解锁和 Git 配置；图形界面需要可用的 GPG agent / pinentry。若刚执行保存或同步，请刷新确认实际状态。"
        case .timedOut: return "gopass 操作超时。请检查解锁窗口或网络连接，并刷新确认实际状态。"
        }
    }
}

struct GopassCommand: Sendable {
    var executable: String?
    var environmentOverrides: [String: String] = [:]

    func run(_ arguments: [String], input: String? = nil) throws -> String {
        var environment = ProcessInfo.processInfo.environment
        environment.merge(environmentOverrides) { _, new in new }
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:" + (environment["PATH"] ?? "")
        environment["CHECKPOINT_DISABLE"] = "1"
        environment["NO_COLOR"] = "1"
        environment["GOPASS_NO_NOTIFY"] = "1"
        environment["GOPASS_NO_REMINDER"] = "1"
        environment["LC_MESSAGES"] = "C"
        // Per-process overrides leave the user's config and terminal workflow unchanged.
        let overrides = [("core.autosync", "false"), ("core.autopush", "false"),
                         ("core.nopager", "true"), ("show.autoclip", "false"), ("show.password", "false"),
                         ("core.follow-references", "false")]
        let offset = Int(environment["GOPASS_CONFIG_COUNT"] ?? "0") ?? 0
        for (index, pair) in overrides.enumerated() {
            environment["GOPASS_CONFIG_KEY_\(offset + index)"] = pair.0
            environment["GOPASS_CONFIG_VALUE_\(offset + index)"] = pair.1
        }
        environment["GOPASS_CONFIG_COUNT"] = String(offset + overrides.count)
        for key in environment.keys.filter({ $0.hasPrefix("GOPASS_DEBUG") }) {
            environment.removeValue(forKey: key)
        }
        let candidates = executable.map { [$0] } ?? (environment["PATH"] ?? "").split(separator: ":").map { "\($0)/gopass" }
        guard let binary = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            throw GopassError.missingExecutable
        }
        return try CommandProcess.run(binary, arguments: arguments, environment: environment, input: input)
    }
}

enum CommandProcess {
    private final class Output: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        func set(_ value: Data) { lock.lock(); defer { lock.unlock() }; data = value }
        func get() -> Data { lock.lock(); defer { lock.unlock() }; return data }
    }

    static func run(_ executable: String, arguments: [String], environment: [String: String], input: String? = nil) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = environment
        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        try process.run()
        let output = Output(), diagnostic = Output(), readFinished = DispatchGroup()
        for (pipe, buffer) in [(stdout, output), (stderr, diagnostic)] {
            readFinished.enter()
            DispatchQueue.global().async {
                buffer.set(pipe.fileHandleForReading.readDataToEndOfFile())
                readFinished.leave()
            }
        }
        DispatchQueue.global().async {
            if let input { try? stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8)) }
            try? stdin.fileHandleForWriting.close()
        }
        if exited.wait(timeout: .now() + 120) == .timedOut {
            process.terminate()
            if exited.wait(timeout: .now() + 2) == .timedOut { kill(process.processIdentifier, SIGKILL) }
            throw GopassError.timedOut
        }
        guard readFinished.wait(timeout: .now() + 2) == .success else { throw GopassError.timedOut }
        // Only a fixed error category leaves this scope; raw stderr can contain secrets.
        guard process.terminationStatus == 0 else {
            throw GopassError.failure(code: process.terminationStatus,
                                     diagnostic: String(decoding: diagnostic.get(), as: UTF8.self))
        }
        guard let value = String(data: output.get(), encoding: .utf8) else { throw GopassError.unsupportedFormat }
        return value
    }
}

struct GopassDocument {
    let raw: String
    private let lines: [String]
    // gopass treats only the first line as the password. Keep all secret bytes
    // there so that even "username: ..." inside a password stays out of the body.
    private static let multilineMarker = "strongpassword-format: multiline-base64-v1"
    private var markerIndex: Int? { lines.dropFirst().firstIndex(of: Self.multilineMarker) }

    init(raw: String) {
        self.raw = raw
        self.lines = raw.components(separatedBy: "\n")
    }

    var password: String {
        let first = lines[0]
        guard markerIndex != nil else { return first }
        guard let data = Data(base64Encoded: first),
              let decoded = String(data: data, encoding: .utf8),
              decoded.contains(where: \.isNewline), !decoded.contains("\0") else { return "" }
        return decoded
    }

    private func key(in line: String) -> String? {
        guard let colon = line.firstIndex(of: ":") else { return nil }
        return line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
    }

    // Continuation lines are indented so note text such as "username: ..."
    // cannot become account metadata. Unstructured legacy text stays untouched.
    private var notesRange: Range<Int>? {
        guard let start = lines.indices.dropFirst().first(where: {
            ["notes", "note"].contains(key(in: lines[$0]) ?? "")
        }) else { return nil }
        var end = start + 1
        while end < lines.count && (lines[end].hasPrefix("  ") || lines[end].hasPrefix("\t")) {
            end += 1
        }
        return start..<end
    }

    var notes: String {
        guard let range = notesRange, let colon = lines[range.lowerBound].firstIndex(of: ":") else { return "" }
        var first = String(lines[range.lowerBound][lines[range.lowerBound].index(after: colon)...])
        if first.hasPrefix(" ") { first.removeFirst() }
        let continuation = range.dropFirst().map { index in
            String(lines[index].dropFirst(lines[index].hasPrefix("\t") ? 1 : 2))
        }
        return ([first] + continuation).joined(separator: "\n")
    }

    private func fieldIndex(_ keys: [String]) -> Int? {
        let excluded = notesRange
        return lines.indices.dropFirst().first { index in
            !(excluded?.contains(index) ?? false) && keys.contains(key(in: lines[index]) ?? "")
        }
    }

    func field(_ keys: [String]) -> String {
        guard let index = fieldIndex(keys), let colon = lines[index].firstIndex(of: ":") else { return "" }
        return lines[index][lines[index].index(after: colon)...].trimmingCharacters(in: .whitespaces)
    }

    static let usernameKeys = ["username", "user", "login", "email"]
    static let websiteKeys = ["url", "website"]

    func updating(password: String, username: String, website: String, notes: String? = nil) throws -> String {
        guard password.contains(where: { !$0.isNewline }), password != "---", !password.contains("\0"),
              ![username, website].contains(where: { $0.contains(where: \.isNewline) || $0.contains("\0") }) else {
            throw GopassError.unsupportedFormat
        }
        if let notes, notes.unicodeScalars.contains("\r") || notes.contains("\0") {
            throw GopassError.unsupportedFormat
        }
        guard lines[0] != "---", !raw.contains("\0"), !raw.unicodeScalars.contains("\r") else {
            throw GopassError.unsupportedFormat
        }
        var result = lines
        if password.contains(where: \.isNewline) {
            result[0] = Data(password.utf8).base64EncodedString()
            if markerIndex == nil { result.insert(Self.multilineMarker, at: 1) }
        } else {
            result[0] = password
            if let markerIndex { result.remove(at: markerIndex) }
        }
        func update(_ keys: [String], _ value: String) {
            guard field(keys) != value else { return }
            let document = GopassDocument(raw: result.joined(separator: "\n"))
            if let index = document.fieldIndex(keys), let colon = result[index].firstIndex(of: ":") {
                result[index] = String(result[index][...colon]) + " " + value
            } else if !value.isEmpty {
                let index = result.last == "" ? result.count - 1 : result.count
                result.insert("\(keys[0]): \(value)", at: index)
            }
        }
        update(Self.usernameKeys, username)
        update(Self.websiteKeys, website)
        if let notes, notes != self.notes {
            let document = GopassDocument(raw: result.joined(separator: "\n"))
            let noteLines = notes.components(separatedBy: "\n")
            let replacement = notes.isEmpty ? [] : ["notes: " + noteLines[0]] + noteLines.dropFirst().map { "  " + $0 }
            if let range = document.notesRange {
                result.replaceSubrange(range, with: replacement)
            } else if !replacement.isEmpty {
                let index = result.last == "" ? result.count - 1 : result.count
                result.insert(contentsOf: replacement, at: index)
            }
        }
        return result.joined(separator: "\n")
    }
}

struct GopassAccountRepository: AccountRepository {
    var command = GopassCommand()

    static func validatePath(_ path: String) throws {
        let parts = path.components(separatedBy: "/")
        guard !path.isEmpty, !path.hasPrefix("-"),
              path.rangeOfCharacter(from: .controlCharacters) == nil,
              path.rangeOfCharacter(from: CharacterSet(charactersIn: "*?[]\\")) == nil,
              !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." || $0.hasPrefix(".") }) else {
            throw GopassError.invalidPath
        }
    }

    private func paths() throws -> [String] {
        try command.run(["--nosync", "list", "--flat"]).split(separator: "\n").map(String.init)
    }

    func load() throws -> [AccountRecord] {
        try paths().sorted().map { path in
            AccountRecord(title: path, gopassPath: path)
        }
    }

    func read(_ record: AccountRecord) throws -> AccountRecord {
        guard let path = record.gopassPath else { throw GopassError.invalidPath }
        try Self.validatePath(path)
        guard try paths().contains(path) else { throw GopassError.missing }
        let raw = try command.run(["--nosync", "show", "--force", "--noparsing", "--", path])
        let document = GopassDocument(raw: raw)
        let password = document.password
        guard !password.isEmpty, password != "---", !raw.contains("\0") else { throw GopassError.unsupportedFormat }
        var result = record
        result.password = password
        result.username = document.field(GopassDocument.usernameKeys)
        result.website = document.field(GopassDocument.websiteKeys)
        result.notes = document.notes
        result.originalSecret = raw
        return result
    }

    func save(_ record: AccountRecord, isNew: Bool) throws {
        guard let path = record.gopassPath else { throw GopassError.invalidPath }
        try Self.validatePath(path)
        let exists = try paths().contains(path)
        if isNew && exists { throw GopassError.duplicate }
        if !isNew && !exists { throw GopassError.missing }
        if !isNew {
            guard let original = record.originalSecret,
                  try read(record).originalSecret == original else { throw GopassError.conflict }
        }
        let original = record.originalSecret ?? "\n"
        let raw = try GopassDocument(raw: original).updating(password: record.password, username: record.username,
                                                         website: record.website, notes: record.notes)
        var arguments = ["--nosync", "insert", "--multiline"]
        if !isNew { arguments.append("--force") }
        arguments += ["--", path]
        _ = try command.run(arguments, input: raw)
    }

    func delete(_ record: AccountRecord) throws {
        guard let path = record.gopassPath else { throw GopassError.invalidPath }
        try Self.validatePath(path)
        guard try paths().contains(path) else { throw GopassError.missing }
        _ = try command.run(["--nosync", "delete", "--force", "--", path])
    }

    func sync() throws { _ = try command.run(["sync"]) }
}
