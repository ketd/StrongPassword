import AppKit
import Foundation
import ImageIO
import Testing
@testable import StrongPassword

private actor IconRequests {
    private(set) var urls: [URL] = []
    let png: Data
    init(_ png: Data) { self.png = png }

    func fetch(_ origin: URL) async -> Data? {
        urls.append(origin)
        try? await Task.sleep(for: .milliseconds(20))
        return origin.host == "missing.example.org" ? nil : png
    }
}

private func temporaryIconDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}

@Test @MainActor func websiteIconsShareRequestsAndKeepDraftsOffDisk() async throws {
    let directory = try temporaryIconDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let requests = IconRequests(try sampleIcon())
    let icons = WebsiteIcons(directory: directory, fetch: requests.fetch)
    let origin = try #require(WebsiteIconFetcher.origin(for: "example.org"))
    #expect(await icons.preview(for: origin) != nil)
    #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
    icons.update(id: "one", website: "https://example.org/user?id=123")
    await icons.load(id: "two", website: "example.org")
    await icons.load(id: "one", website: nil)
    #expect(icons.image(for: "one") != nil)
    #expect(icons.image(for: "two") != nil)
    #expect(await requests.urls == [origin])
    icons.update(id: "one", website: "missing.example.org")
    await icons.load(id: "three", website: "missing.example.org")
    await icons.load(id: "one", website: nil)
    #expect(icons.image(for: "one") == nil)
    #expect(icons.image(for: "two") != nil)
    #expect(await requests.urls.count == 2)
}

@Test @MainActor func websiteIconsRestoreWithoutURLAndForgetRemovedSites() async throws {
    let directory = try temporaryIconDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let requests = IconRequests(try sampleIcon())
    let entry = AccountRecord(website: "https://example.org/private-page?field=test",
                              gopassPath: "private-folder/example")
    let first = WebsiteIcons(directory: directory, fetch: requests.fetch)
    await first.load(id: entry.iconID, website: entry.website)
    let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    let file = try #require(files.first)
    #expect(files.count == 1)
    let bytes = try Data(contentsOf: file)
    for text in ["example.org", "private-folder", "private-page", "field=test"] {
        #expect(!file.lastPathComponent.contains(text))
        #expect(bytes.range(of: Data(text.utf8)) == nil)
    }
    let next = WebsiteIcons(directory: directory, fetch: requests.fetch)
    await next.load(id: entry.iconID, website: nil)
    #expect(next.image(for: entry.iconID) != nil)
    await next.load(id: entry.iconID, website: entry.website)
    #expect(await requests.urls.count == 1)
    await next.load(id: entry.iconID, website: "")
    #expect(next.image(for: entry.iconID) == nil)
    #expect(!FileManager.default.fileExists(atPath: file.path))
}

@Test @MainActor func websiteIconsIgnoreLateResponseAfterSiteChangeOrRemoval() async throws {
    let requests = IconRequests(try sampleIcon())
    let icons = WebsiteIcons(fetch: requests.fetch)
    icons.update(id: "change", website: "example.org")
    icons.update(id: "delete", website: "example.org")
    await Task.yield()
    icons.remove(id: "delete")
    await icons.load(id: "change", website: "missing.example.org")
    await icons.load(id: "unrelated", website: "example.org")
    #expect(icons.image(for: "change") == nil)
    #expect(icons.image(for: "delete") == nil)
    #expect(icons.image(for: "unrelated") != nil)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["STRONGPASSWORD_TEST_WEBSITE_ICONS"] == "1"))
func fetchPublicWebsiteIcon() async throws {
    let origin = try #require(WebsiteIconFetcher.origin(for: "www.apple.com"))
    let png = try #require(await WebsiteIconFetcher.fetch(from: origin))
    let image = try #require(CGImageSourceCreateWithData(png as CFData, nil))
    #expect(CGImageSourceGetType(image) as String? == "public.png")
    let frame = try #require(CGImageSourceCreateImageAtIndex(image, 0, nil))
    #expect(max(frame.width, frame.height) <= 128)
}

private final class ListingRepository: AccountRepository, @unchecked Sendable {
    var stored: AccountRecord?
    var readCount = 0

    func load() -> [AccountRecord] {
        guard let path = stored?.gopassPath else { return [] }
        return [AccountRecord(title: path, gopassPath: path)]
    }

    func read(_ record: AccountRecord) throws -> AccountRecord {
        readCount += 1
        guard let stored else { throw GopassError.missing }
        return stored
    }

    func save(_ record: AccountRecord, isNew: Bool) { stored = record }
    func delete(_ record: AccountRecord) { stored = nil }
}

@Test @MainActor func websiteIconsFollowGopassReadSaveReloadAndDelete() async throws {
    let directory = try temporaryIconDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let requests = IconRequests(try sampleIcon())
    let icons = WebsiteIcons(directory: directory, fetch: requests.fetch)
    let repository = ListingRepository()
    let path = "work/team"
    repository.stored = AccountRecord(title: path, website: "example.org/login?private=1",
                                      password: "sample", gopassPath: path)
    let store = AccountStore(repository: repository, icons: icons)
    await store.reload()
    let summary = try #require(store.records.first)
    await icons.load(id: summary.iconID, website: nil)
    #expect(icons.image(for: summary.iconID) == nil)
    #expect(await requests.urls.isEmpty)
    #expect(repository.readCount == 0)

    var edited = try await store.read(summary)
    await icons.load(id: summary.iconID, website: nil)
    #expect(icons.image(for: summary.iconID) != nil)
    #expect(store.records[0].website.isEmpty)
    edited.website = "https://other.example.org/sign-in"
    try await store.save(edited, isNew: false)
    let refreshed = try #require(store.records.first)
    #expect(refreshed.id != summary.id)
    #expect(refreshed.website.isEmpty)
    await icons.load(id: refreshed.iconID, website: nil)
    #expect(icons.image(for: refreshed.iconID) != nil)
    #expect(await requests.urls.map(\.absoluteString) == ["https://example.org/", "https://other.example.org/"])
    #expect(repository.readCount == 1)

    try await store.delete(refreshed)
    await icons.load(id: refreshed.iconID, website: nil)
    #expect(icons.image(for: refreshed.iconID) == nil)
    #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
}

private actor RecoveringSite {
    private(set) var attempts = 0
    let icon: Data
    init(icon: Data) { self.icon = icon }

    func fetch(_ url: URL) async -> Data? {
        attempts += 1
        return attempts == 1 ? nil : icon
    }
}

@Test @MainActor func savingAfterFailedWebsiteIconReadRetriesImmediately() async throws {
    let directory = try temporaryIconDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let site = RecoveringSite(icon: try sampleIcon())
    let icons = WebsiteIcons(directory: directory, fetch: site.fetch)
    let repository = ListingRepository()
    repository.stored = AccountRecord(title: "entry", website: "https://example.org/", password: "fixture", gopassPath: "entry")
    let store = AccountStore(repository: repository, icons: icons)
    await store.reload()
    let summary = try #require(store.records.first)
    let draft = try await store.read(summary)
    await icons.load(id: summary.iconID, website: nil)
    #expect(icons.image(for: summary.iconID) == nil)
    #expect(await site.attempts == 1)

    try await store.save(draft, isNew: false)
    let refreshed = try #require(store.records.first)
    await icons.load(id: refreshed.iconID, website: nil)
    #expect(await site.attempts == 2)
    #expect(icons.image(for: refreshed.iconID) != nil)
    let restarted = WebsiteIcons(directory: directory, fetch: site.fetch)
    await restarted.load(id: refreshed.iconID, website: nil)
    #expect(restarted.image(for: refreshed.iconID) != nil)
    #expect(await site.attempts == 2)
}

@Test @MainActor func selectedEntryCanRequestAndRetryItsIconWithoutAnotherUnlock() async throws {
    let site = RecoveringSite(icon: try sampleIcon())
    let icons = WebsiteIcons(fetch: site.fetch)
    let repository = ListingRepository()
    repository.stored = AccountRecord(title: "entry", website: "example.org", password: "fixture", gopassPath: "entry")
    let store = AccountStore(repository: repository, icons: icons)
    await store.reload()
    let summary = try #require(store.records.first)

    await icons.load(id: summary.iconID, website: nil)
    #expect(repository.readCount == 0)
    try await store.fetchWebsiteIcon(summary)
    await icons.load(id: summary.iconID, website: nil)
    guard case .failed = icons.state(for: summary.iconID) else {
        Issue.record("The first failed lookup must expose a retry action")
        return
    }
    #expect(!store.isBusy)
    #expect(repository.readCount == 1)
    #expect(store.records[0].website.isEmpty)
    #expect(store.records[0].password.isEmpty)
    await icons.load(id: summary.iconID, website: nil)
    #expect(await site.attempts == 1)

    try await store.fetchWebsiteIcon(summary)
    await icons.load(id: summary.iconID, website: nil)
    #expect(repository.readCount == 1)
    #expect(await site.attempts == 2)
    #expect(icons.image(for: summary.iconID) != nil)
}

@Test @MainActor func websiteIconDistinguishesMissingAndUnsupportedSitesFromNetworkFailure() async throws {
    let icons = WebsiteIcons { _ in
        Issue.record("Invalid fields must not trigger a network request")
        return nil
    }
    await icons.load(id: "one", website: "")
    guard case .missingWebsite = icons.state(for: "one") else {
        Issue.record("Expected an invitation to add a website")
        return
    }
    await icons.load(id: "one", website: "local")
    guard case .invalidWebsite = icons.state(for: "one") else {
        Issue.record("Expected an invitation to correct the website")
        return
    }
}
