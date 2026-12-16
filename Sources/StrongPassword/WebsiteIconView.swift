import SwiftUI

struct WebsiteIconView: View {
    @ObservedObject var icons: WebsiteIcons
    let record: AccountRecord
    let size: CGFloat

    var body: some View {
        ZStack {
            if case .loading = icons.state(for: record.iconID) {
                ProgressView().controlSize(.small)
                    .frame(width: size, height: size)
                    .accessibilityLabel("正在获取网站图标")
            } else {
                SiteBadge(image: icons.image(for: record.iconID), size: size)
            }
        }
        .task(id: record.website) {
            let pathOnly = record.gopassPath != nil && record.website.isEmpty
            await icons.load(id: record.iconID, website: pathOnly ? nil : record.website)
        }
    }
}

struct WebsiteIconAction: View {
    @ObservedObject var icons: WebsiteIcons
    let id: String
    let fetch: () -> Void
    let edit: () -> Void

    var body: some View {
        Group {
            switch icons.state(for: id) {
            case nil:
                Button("获取网站图标", action: fetch)
                    .help("读取当前条目的网站，可能需要解锁。不会显示或复制密码。")
            case .failed:
                Button("重试获取图标", action: fetch)
                    .help("上次未能获取网站图标，点击立即重试")
            case .missingWebsite:
                Button("填写网站…", action: edit)
            case .invalidWebsite:
                Button("检查网址…", action: edit)
                    .help("请填写可通过 HTTPS 访问的网站域名")
            case .ready, .loading:
                EmptyView()
            }
        }
        .buttonStyle(.link)
        .font(.callout)
        .fixedSize()
    }
}

struct WebsiteIconPreview: View {
    let icons: WebsiteIcons
    let website: String
    @State private var preview: NSImage?
    @State private var loading = false

    var body: some View {
        let origin = WebsiteIconFetcher.origin(for: website)
        Group {
            if loading {
                ProgressView().controlSize(.small)
                    .accessibilityLabel("获取网站图标")
            } else if let preview {
                SiteBadge(image: preview, size: 24)
            } else {
                Image(systemName: "globe").foregroundStyle(AppTheme.secondary)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: 24, height: 24)
        .help("填好网址后按 Tab 或直接保存，即可自动获取网站图标。")
        .task(id: origin) {
            preview = nil
            loading = origin != nil
            guard let origin else { return }
            let image = await icons.preview(for: origin)
            guard !Task.isCancelled else { return }
            preview = image
            loading = false
        }
    }
}

private struct SiteBadge: View {
    let image: NSImage?
    let size: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size / 4, style: .continuous)
        ZStack {
            if let image {
                shape.fill(Color.white)
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .padding(size * 0.09)
                shape.strokeBorder(AppTheme.rule)
            } else {
                let compact = size <= MacLayout.iconTarget
                shape.fill(compact ? Color.primary.opacity(0.055) : AppTheme.navigation)
                Image(systemName: compact ? "key.horizontal" : "key.horizontal.fill")
                    .font(.system(size: size / 2, weight: .medium))
                    .foregroundStyle(compact ? AppTheme.secondary : AppTheme.accent)
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .accessibilityHidden(true)
    }
}
