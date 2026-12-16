import AppKit
import CryptoKit

/// Only the decoded icon is published. Updating it must never replace an account
/// summary or cause an additional read from the password store.
@MainActor
final class WebsiteIcons: ObservableObject {
    typealias Fetch = @Sendable (URL) async -> Data?
    enum State {
        case loading, ready(NSImage), failed, missingWebsite, invalidWebsite
    }

    static var cacheDirectory: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("local.strong-password.app/WebsiteIcons", isDirectory: true)
    }

    @Published private var states: [String: State] = [:]
    private let cache: WebsiteIconCache
    private var requests: [String: Task<Void, Never>] = [:]
    private var origins: [String: URL] = [:]

    init(directory: URL? = nil, fetch: @escaping Fetch = WebsiteIconFetcher.fetch(from:)) {
        cache = WebsiteIconCache(directory: directory, fetch: fetch)
    }

    func state(for id: String) -> State? { states[id] }

    func image(for id: String) -> NSImage? {
        guard case let .ready(image) = states[id] else { return nil }
        return image
    }

    // Draft previews share a request but never write an unsaved account to disk.
    func preview(for origin: URL) async -> NSImage? {
        guard let data = await cache.fetchIcon(origin), !Task.isCancelled else { return nil }
        return NSImage(data: data)
    }

    /// nil is a path-only gopass summary. An empty string is a known, cleared field.
    func load(id: String, website: String?) async {
        if let website {
            update(id: id, website: website, retryFailure: false)
        } else if requests[id] == nil, states[id] == nil {
            start(id: id, origin: nil)
        }
        await requests[id]?.value
    }

    func update(id: String, website: String, retryFailure: Bool = true) {
        guard let origin = WebsiteIconFetcher.origin(for: website) else {
            let empty = website.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if empty, case .missingWebsite = states[id] { return }
            if !empty, case .invalidWebsite = states[id] { return }
            remove(id: id)
            states[id] = empty ? .missingWebsite : .invalidWebsite
            return
        }
        if origins[id] == origin {
            if requests[id] != nil || image(for: id) != nil { return }
        } else {
            cancel(id: id)
            origins[id] = origin
        }
        start(id: id, origin: origin, retryFailure: retryFailure)
    }

    /// An explicit retry can use the already known host without another gopass prompt.
    func retryIfKnown(id: String) -> Bool {
        guard let origin = origins[id] else { return false }
        if requests[id] == nil { start(id: id, origin: origin, retryFailure: true) }
        return true
    }

    private func start(id: String, origin: URL?, retryFailure: Bool = false) {
        if origin != nil { states[id] = .loading }
        requests[id] = Task { [weak self, cache] in
            let data = await cache.icon(id: id, origin: origin, retryFailure: retryFailure)
            guard let self, !Task.isCancelled else { return }
            self.requests[id] = nil
            if let data, let image = NSImage(data: data) {
                self.states[id] = .ready(image)
            } else if origin != nil {
                self.states[id] = .failed
            }
        }
    }

    func remove(id: String) {
        cancel(id: id)
        origins[id] = nil
        requests[id] = Task { [weak self, cache] in
            await cache.remove(id: id)
            if !Task.isCancelled { self?.requests[id] = nil }
        }
    }

    func reconcile(previous: [AccountRecord], current: [AccountRecord]) {
        let remaining = Set(current.map(\.iconID))
        for entry in previous where !remaining.contains(entry.iconID) {
            remove(id: entry.iconID)
        }
    }

    private func cancel(id: String) {
        requests.removeValue(forKey: id)?.cancel()
        if states[id] != nil { states[id] = nil }
    }
}

/// A short-lived per-origin memory cache coalesces concurrent loads. On disk
/// only the thumbnail and an origin fingerprint are associated with an entry.
private actor WebsiteIconCache {
    private struct Result {
        let data: Data?
        let expires: Date
    }

    private struct Thumbnail: Codable {
        let siteHash: Data
        let png: Data
        let savedAt: Date
    }

    private let directory: URL?
    private let fetch: WebsiteIcons.Fetch
    private var results: [URL: Result] = [:]
    private var pending: [URL: Task<Data?, Never>] = [:]

    init(directory: URL?, fetch: @escaping WebsiteIcons.Fetch) {
        self.directory = directory
        self.fetch = fetch
    }

    func icon(id: String, origin: URL?, retryFailure: Bool) async -> Data? {
        guard !Task.isCancelled else { return nil }
        let stored = read(id: id)
        guard let origin else { return stored?.png }
        let siteHash = Data(SHA256.hash(data: Data(origin.absoluteString.utf8)))
        let matches = stored?.siteHash == siteHash
        if let stored {
            if !matches {
                remove(id: id)
            } else if Date().timeIntervalSince(stored.savedAt) < 7 * 86_400 {
                return stored.png
            }
        }
        guard let png = await fetchIcon(origin, retryFailure: retryFailure) else { return matches ? stored?.png : nil }
        guard !Task.isCancelled else { return nil }
        if let directory, let file = file(for: id) {
            let entry = Thumbnail(siteHash: siteHash, png: png, savedAt: Date())
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                     attributes: [.posixPermissions: 0o700])
            try? PropertyListEncoder().encode(entry).write(to: file, options: .atomic)
        }
        return png
    }

    private func file(for id: String) -> URL? {
        guard let directory else { return nil }
        let name = SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(name + ".icon")
    }

    private func read(id: String) -> Thumbnail? {
        guard let file = file(for: id),
              let values = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
              values.isRegularFile == true, let size = values.fileSize, size <= 256 * 1024,
              let bytes = try? Data(contentsOf: file) else { return nil }
        return try? PropertyListDecoder().decode(Thumbnail.self, from: bytes)
    }

    func remove(id: String) {
        guard !Task.isCancelled, let file = file(for: id) else { return }
        try? FileManager.default.removeItem(at: file)
    }

    func fetchIcon(_ origin: URL, retryFailure: Bool = false) async -> Data? {
        if let cached = results[origin], cached.expires > Date(), cached.data != nil || !retryFailure {
            return cached.data
        }
        if let task = pending[origin] { return await task.value }
        let task = Task { await fetch(origin) }
        pending[origin] = task
        let data = await task.value
        pending[origin] = nil
        if results.count >= 128, let oldest = results.min(by: { $0.value.expires < $1.value.expires }) {
            results[oldest.key] = nil
        }
        results[origin] = Result(data: data, expires: Date().addingTimeInterval(data == nil ? 300 : 86_400))
        return data
    }
}
