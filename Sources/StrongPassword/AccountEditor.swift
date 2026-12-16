import SwiftUI

struct AccountEditor: View {
    @EnvironmentObject private var store: AccountStore
    @Environment(\.dismiss) private var dismiss
    @State var record: AccountRecord
    let isNew: Bool
    @State private var reveal = false
    @State private var errorMessage: String?
    @FocusState private var editingWebsite: Bool
    @State private var originalWebsite: String?

    private func singleLine(_ keyPath: WritableKeyPath<AccountRecord, String>) -> Binding<String> {
        Binding(get: { record[keyPath: keyPath] }, set: {
            record[keyPath: keyPath] = AccountRecord.singleLine($0)
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text(isNew ? "添加账户" : "编辑账户")
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Label(store.backend.rawValue, systemImage: "lock.shield")
                    .font(.callout).foregroundStyle(AppTheme.secondary)
            }

            fields
                .textFieldStyle(.roundedBorder)
                .disabled(store.isBusy)

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.circle")
                    .font(.callout).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 12) {
                if store.isBusy {
                    ProgressView().controlSize(.small)
                    Text(store.syncStatus == "正在同步 Git…" ? "本地已保存，正在同步 Git…" : "正在保存…")
                        .font(.callout).foregroundStyle(AppTheme.secondary)
                }
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(store.isBusy)
                Button("保存", action: save)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(isMultiline ? nil : .defaultAction)
                    .disabled(!record.isValid || store.isBusy)
            }
            .controlSize(.large)
        }
        .padding(24)
        .frame(width: isMultiline ? 592 : 512)
        .interactiveDismissDisabled(store.isBusy)
        .onAppear {
            if store.backend == .gopass && record.gopassPath == nil { record.gopassPath = "" }
            if !isNew { originalWebsite = record.website }
        }
    }

    private var fields: some View {
        let gopass = store.backend == .gopass
        let title = gopass ? "条目路径" : "名称"
        let username = gopass ? "用户名（选填）" : "用户名 / 邮箱"
        return Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow {
                Text(title).accessibilityHidden(true)
                if gopass && !isNew {
                    HStack(spacing: 6) {
                        Image(systemName: "lock.fill")
                            .font(.callout).foregroundStyle(AppTheme.secondary).accessibilityHidden(true)
                        Text(record.title)
                            .textSelection(.enabled)
                            .lineLimit(1).truncationMode(.middle)
                            .help(record.title)
                            .accessibilityLabel("条目路径（只读）")
                            .accessibilityValue(record.title)
                    }
                } else {
                    TextField("", text: singleLine(\.title), prompt: gopass ? Text("例如 websites/example") : nil)
                        .accessibilityLabel(title)
                }
            }
            GridRow {
                Text("网站（选填）").accessibilityHidden(true)
                HStack(spacing: 8) {
                    TextField("", text: singleLine(\.website), prompt: Text("https://"))
                        .accessibilityLabel("网站（选填）")
                        .focused($editingWebsite)
                    if !isNew && !record.website.isEmpty && (originalWebsite == nil || originalWebsite == record.website) {
                        WebsiteIconView(icons: store.icons, record: record, size: 24)
                    } else {
                        // Wait for focus to leave the field. A partially typed host can be a different website.
                        WebsiteIconPreview(icons: store.icons, website: editingWebsite ? "" : record.website)
                    }
                }
            }
            GridRow {
                Text(username).accessibilityHidden(true)
                TextField("", text: singleLine(\.username))
                    .accessibilityLabel(username)
            }
            GridRow(alignment: .top) {
                Text("密码").padding(.top, 4).accessibilityHidden(true)
                passwordField
            }
            GridRow(alignment: .top) {
                Text("备注（选填）").padding(.top, 4).accessibilityHidden(true)
                TextEditor(text: $record.notes)
                    .scrollContentBackground(.hidden)
                    .font(.body)
                    .padding(.vertical, 4)
                    .frame(height: 76)
                    .modifier(MultilineFieldBackground())
                    .accessibilityLabel("备注（选填）")
            }
        }
    }

    private func save() {
        guard record.isValid, !store.isBusy else { return }
        if store.backend == .gopass && isNew {
            record.gopassPath = record.title.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        Task {
            do { try await store.save(record, isNew: isNew); dismiss() }
            catch { errorMessage = error.localizedDescription }
        }
    }

    private var isMultiline: Bool {
        store.backend == .gopass && record.password.contains(where: \.isNewline)
    }

    private var passwordField: some View {
        // Move actions below the editor without replacing the focused text view.
        let layout = isMultiline
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            if store.backend == .gopass {
                GopassPasswordEditor(text: $record.password, revealed: reveal, onSubmit: save)
                    .frame(maxWidth: .infinity)
                    .frame(height: isMultiline ? 124 : 28)
                    .modifier(MultilineFieldBackground())
                    .overlay(alignment: .leading) {
                        if record.password.isEmpty {
                            Text("Shift + 回车换行")
                                .foregroundStyle(AppTheme.secondary).padding(.leading, 7)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                    .help("按 Shift + 回车换行，或直接粘贴多行密码")
            } else {
                Group {
                    if reveal { TextField("", text: singleLine(\.password)) }
                    else { SecureField("", text: singleLine(\.password)) }
                }
                .accessibilityLabel("密码")
            }
            HStack(spacing: 8) {
                if isMultiline {
                    let count = record.password.reduce(1) { $1.isNewline ? $0 + 1 : $0 }
                    Text("\(count) 行 · gopass show -o 返回 Base64 编码")
                        .font(.callout).foregroundStyle(AppTheme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                }
                passwordActions
            }
        }
    }

    @ViewBuilder private var passwordActions: some View {
        Button { reveal.toggle() } label: {
            Image(systemName: reveal ? "eye.slash" : "eye")
        }
        .help(reveal ? "隐藏密码" : "显示密码")
        .accessibilityLabel(reveal ? "隐藏密码" : "显示密码")
        Button("生成") {
            do {
                record.password = try PasswordGenerator.generate(options: PasswordOptions())
                errorMessage = nil
            } catch {
                errorMessage = "密码生成失败，请重试。"
            }
        }
        .help("生成 24 位密码，包含大小写字母、数字和符号")
        .accessibilityLabel("生成密码")
    }
}

private struct MultilineFieldBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(nsColor: .separatorColor)))
    }
}
