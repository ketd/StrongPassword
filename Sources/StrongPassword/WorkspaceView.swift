import SwiftUI

enum AppTheme {
    static let paper = adaptive(0xFFFFFF, 0x1E2024)
    static let alternate = adaptive(0xFAFBFC, 0x24262A)
    static let toolbar = paper
    static let navigation = adaptive(0xD7E2EF, 0x374659)
    static let sidebar = adaptive(0xEDF1F6, 0x292E35)
    static let sidebarLabel = adaptive(0x546376, 0xBDC7D4)
    static let accent = adaptive(0x0963C6, 0x79B9FF)
    static let ink = adaptive(0x1B2738, 0xF1F4F9)
    static let secondary = adaptive(0x536377, 0xB1BCCD)
    static let digit = adaptive(0x1957BB, 0x88BEFF)
    static let symbol = adaptive(0x99452B, 0xF7AF90)
    static let rule = Color.primary.opacity(0.11)

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }
}

// Text uses the macOS semantic scale. These are our desktop layout dimensions in points.
enum MacLayout {
    static let toolbarHeight: CGFloat = 56
    static let rowHeight: CGFloat = 52
    static let sidebarRowHeight: CGFloat = 32
    static let directoryRowHeight: CGFloat = 28
    static let iconTarget: CGFloat = 28
    static let inspectorInset: CGFloat = 28
    static let contentInset: CGFloat = 20
    static let paneTitle = Font.title3.weight(.semibold)
    static let rowTitle = Font.body.weight(.semibold)
}

extension Image {
    func toolbarIcon() -> some View {
        self.font(.system(size: 14, weight: .medium))
            .frame(width: MacLayout.iconTarget, height: MacLayout.iconTarget)
            .contentShape(Rectangle())
    }
}

enum WorkspaceSection {
    case generator, accounts
}

struct WorkspaceView: View {
    @State var section: WorkspaceSection = .accounts

    var body: some View {
        // Only mount the active page. Keep filters and generator settings during navigation.
        ZStack {
            PasswordGeneratorView(section: $section)
            AccountsView(section: $section)
        }
        .frame(minWidth: 880, minHeight: 660)
    }
}

struct WorkspaceLayout<Sidebar: View, Content: View>: View {
    @Binding var section: WorkspaceSection
    @ViewBuilder let sidebar: Sidebar
    @ViewBuilder let content: Content

    var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 0) {
                Text("StrongPassword")
                    .font(.title2.weight(.semibold))
                    .padding(.horizontal, MacLayout.contentInset)
                    .frame(height: MacLayout.toolbarHeight)
                VStack(spacing: 4) {
                    destination(.accounts, "账户管理", "key.horizontal", "2")
                    destination(.generator, "密码生成", "wand.and.stars", "1")
                }
                .padding(.horizontal, 10)
                Divider()
                    .padding(.horizontal, 16).padding(.vertical, 16)
                sidebar
            }
            .frame(minWidth: 192, idealWidth: 208, maxWidth: 268)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(AppTheme.sidebar)
            content
                .frame(minWidth: 636, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .layoutPriority(1)
                .background(AppTheme.paper)
        }
    }

    private func destination(_ destination: WorkspaceSection, _ name: String, _ icon: String,
                             _ key: KeyEquivalent) -> some View {
        let selected = section == destination
        return Button { section = destination } label: {
            HStack(spacing: 8) {
                Image(systemName: icon).foregroundStyle(Color.accentColor).frame(width: 20)
                Text(name)
            }
            .font(.body.weight(selected ? .semibold : .regular))
            .foregroundStyle(AppTheme.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .frame(height: MacLayout.sidebarRowHeight)
            .background(selected ? AppTheme.navigation : .clear,
                        in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(key, modifiers: .command)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
