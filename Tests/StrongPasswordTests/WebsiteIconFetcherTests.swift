import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import StrongPassword

@Test func websiteIconKeepsOnlyTheHTTPSOrigin() {
    for input in ["  Example.COM/path?item=1#section  ", "HTTP://example.com:80/",
                  "//example.com/file", "https://example.com:443/profile?next=https://other.org"] {
        #expect(WebsiteIconFetcher.origin(for: input)?.absoluteString == "https://example.com/")
    }
    #expect(WebsiteIconFetcher.origin(for: "shop.example.org")?.host == "shop.example.org")
    for input in ["", " ", "mailto:info@example.com", "ftp://example.com", "file:///tmp/example",
                  "https://name:password@example.com/", "https://name@example.com", "example.com:8443",
                  "https://example.com:80", "example.com:", "localhost", "host.local", "office.lan", "host.internal",
                  "127.0.0.1", "127.1", "[::1]", "2130706433", "bad host.org", "bad..org", "site.org\nother.org"] {
        #expect(WebsiteIconFetcher.origin(for: input) == nil)
    }
}

@Test func websiteIconLinksAndRedirectsStayOnSite() throws {
    let origin = try #require(URL(string: "https://www.example.org/en/"))
    #expect(WebsiteIconFetcher.iconURL("icons/apple.png?v=1#x", relativeTo: origin)?.absoluteString ==
            "https://www.example.org/en/icons/apple.png")
    #expect(WebsiteIconFetcher.iconURL("//example.org/icon", relativeTo: origin)?.absoluteString ==
            "https://example.org/icon")
    for link in ["//unrelated.org/icon", "https://static.example.org/favicon", "https://www.example.org.other.org/",
                 "http://example.org/", "https://www.example.org:8888/", "https://name@example.org/",
                 "data:image/png;base64,AA==", "file:///tmp/icon"] {
        #expect(WebsiteIconFetcher.iconURL(link, relativeTo: origin) == nil)
    }
}

func sampleIcon(width: Int = 256) throws -> Data {
    let context = try #require(CGContext(data: nil, width: width, height: 128, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(gray: 0.5, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: 128))
    let image = try #require(context.makeImage())
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    try #require(CGImageDestinationFinalize(destination))
    return data as Data
}

@Test func websiteIconPrefersDeclaredLargeIconAndResamplesIt() async throws {
    let website = try #require(URL(string: "https://example.org/account?id=private"))
    let page = try #require(URL(string: "https://www.example.org/en/"))
    let html = """
        <link rel="shortcut icon" sizes="16x16" href="/small.ico">
        <link rel="apple-touch-icon" href="//cdn.other.org/no.png">
        <LINK HREF='brand.png?v=1' SIZES='180x180' REL='APPLE-TOUCH-ICON'>
        """
    let icon = try sampleIcon()
    var requests: [String] = []
    let data = await WebsiteIconFetcher.load(from: website) { url, _ in
        requests.append(url.absoluteString)
        if requests.count == 1 { return (Data(html.utf8), page) }
        return (icon, url)
    }
    #expect(requests == ["https://example.org/", "https://www.example.org/en/brand.png"])
    let png = try #require(data)
    let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
    #expect(CGImageSourceGetType(source) as String? == UTType.png.identifier)
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    #expect(image.width == 128)
    #expect(image.height == 64)
}

@Test func websiteIconFallsBackAtRootAndRejectsInvalidImages() async throws {
    let origin = try #require(URL(string: "https://example.org/"))
    let page = try #require(URL(string: "https://www.example.org/login/"))
    // An ICO header with a single embedded, 128x128 PNG frame.
    let frame = try sampleIcon(width: 128)
    var icon = Data([0, 0, 1, 0, 1, 0, 128, 128, 0, 0, 1, 0, 32, 0])
    withUnsafeBytes(of: UInt32(frame.count).littleEndian) { icon.append(contentsOf: $0) }
    icon.append(contentsOf: [22, 0, 0, 0])
    icon.append(frame)
    let huge = try sampleIcon(width: 2049)
    var requests: [String] = []
    let result = await WebsiteIconFetcher.load(from: origin) { url, limit in
        requests.append(url.absoluteString)
        switch url.path {
        case "/": return (Data("<link rel=icon href=invalid><link rel=icon href=huge>".utf8), page)
        case "/login/invalid": return (Data("not an image".utf8), url)
        case "/login/huge": return (huge, url)
        case "/apple-touch-icon.png": return (Data(repeating: 0, count: limit + 1), url)
        default: return (icon, url)
        }
    }
    #expect(result?.starts(with: [137, 80, 78, 71]) == true)
    #expect(requests == ["https://example.org/", "https://www.example.org/login/invalid",
                         "https://www.example.org/login/huge", "https://www.example.org/apple-touch-icon.png",
                         "https://www.example.org/favicon.ico"])
}

@Test func websiteIconFailureDoesNotNeedTheNetwork() async throws {
    let input = try #require(URL(string: "https://example.org/"))
    var paths: [String] = []
    let data = await WebsiteIconFetcher.load(from: input) { url, _ in
        paths.append(url.path)
        throw URLError(.timedOut)
    }
    #expect(data == nil)
    #expect(paths == ["/", "/apple-touch-icon.png", "/favicon.ico"])
}
