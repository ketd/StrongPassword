import SwiftUI

struct AccountInspector: View {
    @EnvironmentObject private var store: AccountStore
    let record: AccountRecord
    let status: String
    let onCopy: (String, String) -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    @State private var details: AccountRecord?
    @State private var errorMessage: String?
    @State private var pending: ReadAction?

    private enum ReadAction { case reveal, copy, icon }
    private var displayed: AccountRecord { details ?? record }

    var copyPathAction: (() -> Void)? {
        guard let path = record.gopassPath, !path.isEmpty else { return nil }
        return { onCopy(path, "条目路径") }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("账户详情").font(.body.weight(.medium)).foregroundStyle(AppTheme.secondary)
                Spacer()
                if !status.isEmpty {
                    Label(status, systemImage: "checkmark.circle.fill")
                        .font(.callout).foregroundStyle(AppTheme.accent)
                }
                Button("编辑", action: onEdit).help("编辑账户")
                Menu {
                    Button("删除账户…", role: .destructive, action: onDelete)
                } label: { Image(systemName: "ellipsis") }
                .menuIndicator(.hidden)
                .fixedSize()
                .help("更多操作").accessibilityLabel("更多操作")
            }
            .controlSize(.large)
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, MacLayout.inspectorInset).frame(height: MacLayout.toolbarHeight)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    identity
                    if store.backend == .gopass, let path = record.gopassPath, let copyPathAction {
                        field("条目路径") { value(path) } actions: {
                            Button("复制路径", action: copyPathAction)
                                .keyboardShortcut("c", modifiers: [.command, .shift])
                                .help("复制条目路径").accessibilityLabel("复制条目路径")
                        }
                    }
                    if !displayed.username.isEmpty {
                        field("用户名") { value(displayed.username) } actions: {
                            Button("复制用户名") { onCopy(displayed.username, "用户名") }
                        }
                    }
                    password
                    if !displayed.website.isEmpty { field("网站") { value(displayed.website) } actions: { EmptyView() } }
                    if !displayed.notes.isEmpty { field("备注") { value(displayed.notes) } actions: { EmptyView() } }
                    if store.backend == .gopass && details == nil {
                        Text("显示密码后可查看用户名、网站和备注。")
                            .font(.callout).foregroundStyle(AppTheme.secondary)
                            .padding(.top, 16)
                    }
                }
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, MacLayout.inspectorInset)
                .padding(.bottom, 24)
            }
        }
        .disabled(store.isBusy)
        .onChange(of: record) { _ in details = nil }
        .onDisappear { details = nil; pending = nil }
        .task(id: pending) {
            guard let pending else { return }
            await read(pending)
        }
        .alert("读取失败", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("好") { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
    }

    private var identity: some View {
        HStack(spacing: 16) {
            WebsiteIconView(icons: store.icons, record: record, size: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text(record.entryName)
                    .font(.title.weight(.semibold))
                    .foregroundStyle(AppTheme.ink)
                    .textSelection(.enabled)
                    .lineLimit(2).truncationMode(.middle).help(record.entryName)
                    .accessibilityAddTraits(.isHeader)
                Text(record.gopassPath == nil ? store.backend.rawValue : record.parentPath.isEmpty ? "根目录" : record.parentPath)
                    .foregroundStyle(AppTheme.secondary)
                    .lineLimit(1).truncationMode(.middle).help(record.parentPath)
            }
            Spacer(minLength: 0)
            WebsiteIconAction(icons: store.icons, id: record.iconID, fetch: { pending = .icon }, edit: onEdit)
        }
        .padding(.vertical, 28)
    }

    private var password: some View {
        field("密码") {
            if let details {
                value(details.password).font(.system(.title3, design: .monospaced))
            } else {
                Text("••••••••").tracking(2).accessibilityLabel("密码已隐藏")
            }
        } actions: {
            Button {
                if details != nil { details = nil }
                else { pending = .reveal }
            } label: {
                if pending == .reveal {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: details == nil ? "eye" : "eye.slash").toolbarIcon()
                }
            }
            .buttonStyle(.borderless)
            .help(details == nil ? "显示密码" : "隐藏密码")
            .accessibilityLabel(details == nil ? "显示密码" : "隐藏密码")
            Button(pending == .copy ? "正在读取…" : "复制密码") { pending = .copy }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("c", modifiers: [.command, .option])
        }
    }

    private func value(_ text: String) -> some View {
        Text(text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }

    private func field(_ title: String, @ViewBuilder content: () -> some View,
                       @ViewBuilder actions: () -> some View) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.callout).foregroundStyle(AppTheme.secondary)
                    content().font(.title3).foregroundStyle(AppTheme.ink)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 8) { actions() }.controlSize(.large).fixedSize()
            }
            .padding(.vertical, 16)
        }
    }

    private func read(_ action: ReadAction) async {
        defer { pending = nil }
        do {
            if action == .icon {
                try await store.fetchWebsiteIcon(record)
                return
            }
            let value = try await store.read(record)
            guard !Task.isCancelled else { return }
            if action == .copy { onCopy(value.password, "密码") }
            else { details = value }
        } catch { if !Task.isCancelled { errorMessage = error.localizedDescription } }
    }
}
