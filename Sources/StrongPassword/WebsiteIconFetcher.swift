import Foundation
import ImageIO
import UniformTypeIdentifiers

enum WebsiteIconFetcher {
    // Do not reuse the account URL in a request: even its path may contain private information.
    static func origin(for website: String) -> URL? {
        let input = website.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty, !input.contains("\\"), input.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        let lower = input.lowercased()
        let prefix = ["https://", "http://", "//"].first(where: lower.hasPrefix) ?? ""
        let authority = input.dropFirst(prefix.count).prefix { !"/?#".contains($0) }
        guard !authority.contains("%"), !authority.contains("@"),
              !authority.contains(":") || authority.hasSuffix(prefix == "http://" ? ":80" : ":443"),
              let host = URL(string: "https://\(authority)")?.host?.lowercased(), host.utf8.count <= 253 else { return nil }

        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, let suffix = labels.last, suffix.count >= 2,
              suffix.allSatisfy(\.isLetter) || suffix.hasPrefix("xn--"),
              !["localhost", "localdomain", "local", "home", "lan", "internal", "arpa", "onion", "invalid", "example", "test"].contains(suffix),
              labels.allSatisfy({ label in
                  (1...63).contains(label.count) && label.first != "-" && label.last != "-" &&
                  label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
              }) else { return nil }
        return URL(string: "https://\(host)/")
    }

    // Apply the same policy to HTTP redirects and HTML metadata, including protocol-relative links.
    static func iconURL(_ href: String, relativeTo page: URL) -> URL? {
        func bare(_ host: String) -> Substring { host.hasPrefix("www.") ? host.dropFirst(4) : host[...] }
        let trimmed = href.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed, relativeTo: page)?.absoluteURL,
              url.scheme?.lowercased() == "https", let site = page.host?.lowercased(),
              let target = origin(for: url.absoluteString)?.host,
              bare(target) == bare(site),
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return nil }
        parts.host = target
        parts.query = nil
        parts.fragment = nil
        return parts.url
    }

    static func fetch(from origin: URL) async -> Data? {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 3
        config.timeoutIntervalForResource = 4
        let session = URLSession(configuration: config, delegate: IconSessionDelegate(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        return await withTaskGroup(of: Data?.self) { tasks in
            tasks.addTask {
                await load(from: origin) { url, limit in
                    try await download(url, limit: limit, session: session)
                }
            }
            tasks.addTask {
                try? await Task.sleep(for: .seconds(8))
                return nil
            }
            let result = await tasks.next()
            tasks.cancelAll()
            return result ?? nil
        }
    }

    private static let pageLimit = 128 * 1024
    private static let iconLimit = 1024 * 1024

    private static func download(_ url: URL, limit: Int, session: URLSession) async throws -> (Data, URL)? {
        let (stream, response) = try await session.bytes(from: url)
        defer { stream.task.cancel() }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let finalURL = http.url else { return nil }
        let isPage = limit == pageLimit
        guard isPage || response.expectedContentLength <= limit else { return nil }
        var data = Data()
        for try await byte in stream {
            if data.count == limit {
                if isPage { break } // The icon links are in the head.
                return nil
            }
            data.append(byte)
        }
        return (data, finalURL)
    }

    static func load(from input: URL, using request: (URL, Int) async throws -> (Data, URL)?) async -> Data? {
        guard let site = origin(for: input.absoluteString), !Task.isCancelled else { return nil }
        let page = try? await request(site, pageLimit)
        guard !Task.isCancelled else { return nil }
        let base = page?.1 ?? site
        guard let root = origin(for: base.absoluteString) else { return nil }
        var candidates = page.map { declaredIcons(in: $0.0.prefix(pageLimit), base: base) } ?? []
        candidates = Array(candidates.prefix(2))
        candidates.append(root.appendingPathComponent("apple-touch-icon.png"))
        candidates.append(root.appendingPathComponent("favicon.ico"))
        var attempted = Set<URL>()
        for url in candidates where attempted.insert(url).inserted {
            if Task.isCancelled { return nil }
            guard let (data, _) = try? await request(url, iconLimit), data.count <= iconLimit else { continue }
            if let png = thumbnail(data) { return png }
        }
        return nil
    }

    private static func declaredIcons(in data: Data, base: URL) -> [URL] {
        let html = String(decoding: data, as: UTF8.self)
        let head = html.prefix(upTo: html.range(of: "</head", options: .caseInsensitive)?.lowerBound ?? html.endIndex)
        var choices: [(url: URL, size: Int)] = []
        for tag in head.matches(of: #/(?i)<link\s[^>]{1,4096}>/#) {
            var attributes: [String: String] = [:]
            for attr in tag.0.matches(of: #/(?i)\s(rel|href|sizes)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))/#) {
                if let value = attr.2 ?? attr.3 ?? attr.4 {
                    attributes[attr.1.lowercased()] = String(value)
                }
            }
            let rel = attributes["rel"]?.lowercased().split(whereSeparator: \.isWhitespace) ?? []
            let touch = rel.contains("apple-touch-icon") || rel.contains("apple-touch-icon-precomposed")
            guard touch || rel.contains("icon"), let href = attributes["href"],
                  let url = iconURL(href, relativeTo: base), url != base, url.pathExtension.lowercased() != "svg" else { continue }
            let size = attributes["sizes"].flatMap { Int($0.prefix(while: \.isNumber)) } ?? (touch ? 180 : 32)
            choices.append((url, size))
        }
        return choices.sorted { $0.size > $1.size }.map(\.url)
    }

    // Decode a bounded raster, never pass through a site's original file or metadata.
    private static func thumbnail(_ data: Data) -> Data? {
        let formats: [UTType] = [.png, .jpeg, .ico, .gif, .webP]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) as String?,
              formats.contains(where: { $0.identifier == type }) else { return nil }
        var best = 0
        var index = 0
        for i in 0..<min(CGImageSourceGetCount(source), 32) {
            guard let info = CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [CFString: Any],
                  let width = info[kCGImagePropertyPixelWidth] as? Int,
                  let height = info[kCGImagePropertyPixelHeight] as? Int,
                  min(width, height) >= 8, max(width, height) <= 2048,
                  min(width, height) > best else { continue }
            best = min(width, height)
            index = i
        }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                       kCGImageSourceCreateThumbnailWithTransform: true,
                                       kCGImageSourceThumbnailMaxPixelSize: 128]
        let png = NSMutableData()
        guard best > 0, let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary),
              let destination = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination), png.length <= 192 * 1024 else { return nil }
        return png as Data
    }
}

private final class IconSessionDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        // Allow a single hop; start with a new request so no headers carry over.
        guard let original = task.originalRequest?.url, response.url == original, let next = request.url,
              let url = WebsiteIconFetcher.iconURL(next.absoluteString, relativeTo: original), url != original else {
            completionHandler(nil)
            return
        }
        completionHandler(URLRequest(url: url))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        urlSession(session, didReceive: challenge, completionHandler: completionHandler)
    }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let trust = challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
        completionHandler(trust ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
    }
}
