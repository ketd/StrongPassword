import SwiftUI

struct PasswordGeneratorView: View {
    @EnvironmentObject private var accounts: AccountStore
    @Binding var section: WorkspaceSection
    @State var options = PasswordOptions()
    @State private var accountDraft: AccountRecord?
    @State private var passwords: [GeneratedPassword] = []
    @State private var generatedWith: PasswordOptions?
    @State private var copiedID: UUID?
    @State private var copiedAll = false
    @State private var error: String?

    private var validationMessage: String? {
        if options.selectedCharacterSets.isEmpty { return "至少选择一类字符" }
        if options.length < options.minimumLength { return "长度至少为 \(options.minimumLength)" }
        return nil
    }

    var body: some View {
        if section == .generator { generator }
    }

    private var generator: some View {
        WorkspaceLayout(section: $section) {
            controls
        } content: {
            VStack(spacing: 0) {
                toolbar
                AppTheme.rule.frame(height: 1)
                results
                AppTheme.rule.frame(height: 1)
                statusBar
            }
        }
        .onAppear { if generatedWith == nil { generate() } }
        .onChange(of: options.minimumLength) { minimum in
            if options.length < minimum { options.length = minimum }
        }
        .onDisappear { copiedID = nil; copiedAll = false }
        .sheet(item: $accountDraft) { draft in
            AccountEditor(record: draft, isNew: true)
                .environmentObject(accounts)
        }
        .alert("操作失败", isPresented: Binding(
            get: { error != nil }, set: { if !$0 { error = nil } }
        )) { Button("好") { error = nil } }
        message: { Text(error ?? "") }
    }

    @ViewBuilder private var controls: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(spacing: 12) {
                    NumberSetting(title: "密码长度", unit: "位", value: $options.length,
                                  range: options.minimumLength...128)
                    NumberSetting(title: "生成数量", unit: "条", value: $options.count, range: 1...50)
                }
                VStack(alignment: .leading, spacing: 12) {
                    groupTitle("字符类型")
                    Toggle("小写字母", isOn: $options.includeLowercase)
                    Toggle("大写字母", isOn: $options.includeUppercase)
                    Toggle("数字", isOn: $options.includeDigits)
                    Toggle("符号", isOn: $options.includeSymbols)
                }
                VStack(alignment: .leading, spacing: 12) {
                    groupTitle("生成规则")
                    Toggle("排除易混淆字符", isOn: $options.excludeAmbiguous)
                        .help("排除 0、O、1、I 和 l")
                    Toggle("每类至少一个", isOn: $options.requireEachEnabledSet)
                        .help("每种已选字符类型至少出现一次")
                }
            }
            .toggleStyle(.checkbox)
            .foregroundStyle(AppTheme.ink)
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
        Button { options = PasswordOptions() } label: {
            Label("恢复默认设置", systemImage: "arrow.counterclockwise")
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .frame(height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(AppTheme.sidebarLabel)
        .disabled(options == PasswordOptions())
        .overlay(alignment: .top) { AppTheme.rule.frame(height: 1) }
        .padding(.horizontal, 12)
    }

    private func groupTitle(_ title: String) -> some View {
        Text(title)
            .font(.callout.weight(.semibold))
            .foregroundStyle(AppTheme.sidebarLabel)
            .accessibilityAddTraits(.isHeader)
    }

    private var toolbar: some View {
        HStack(spacing: 12) {
            Text("生成结果")
                .font(MacLayout.paneTitle)
                .foregroundStyle(AppTheme.ink)
                .accessibilityAddTraits(.isHeader)
            StrengthPanel(options: options, validation: validationMessage)
            Spacer()
            Button {
                if copy(passwords.map(\.value).joined(separator: "\n")) {
                    copiedAll = true
                    copiedID = nil
                }
            } label: {
                Text(copiedAll ? "全部已复制" : "复制全部")
            }
            .disabled(passwords.isEmpty)
            Button(action: generate) {
                HStack(spacing: 8) {
                    Text("重新生成")
                    Text("⌘R").font(.callout)
                }
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut("r", modifiers: .command)
            .accessibilityLabel("重新生成")
            .disabled(validationMessage != nil)
        }
        .padding(.horizontal, MacLayout.contentInset)
        .frame(height: MacLayout.toolbarHeight)
        .controlSize(.large)
        .background(AppTheme.paper)
    }

    @ViewBuilder private var results: some View {
        if passwords.isEmpty {
            Text(validationMessage ?? "点击「重新生成」创建密码")
                .foregroundStyle(AppTheme.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(passwords.enumerated()), id: \.element.id) { index, item in
                        PasswordRow(index: index + 1, password: item.value, copied: copiedID == item.id) {
                            accountDraft = AccountRecord(password: item.value)
                        } onCopy: {
                            if copy(item.value) {
                                copiedID = item.id
                                copiedAll = false
                            }
                        }
                        .overlay(alignment: .bottom) { AppTheme.rule.frame(height: 1) }
                    }
                }
                .padding(.horizontal, MacLayout.contentInset)
            }
        }
    }

    private var statusBar: some View {
        HStack(spacing: 12) {
            if let generatedWith {
                Text("\(passwords.count) 条密码，每条 \(generatedWith.length) 位")
                    .monospacedDigit()
                if generatedWith != options {
                    Text("设置已更改，请重新生成")
                        .foregroundStyle(AppTheme.ink)
                }
            }
            Spacer()
            ForEach(PasswordCharacterType.allCases, id: \.self) { kind in
                Text(kind.rawValue).foregroundStyle(kind.color)
            }
        }
        .font(.callout)
        .foregroundStyle(AppTheme.secondary)
        .padding(.horizontal, MacLayout.contentInset)
        .frame(height: 36)
        .background(AppTheme.toolbar)
    }

    private func generate() {
        guard validationMessage == nil else { return }
        do {
            passwords = try (0..<options.count).map { _ in
                GeneratedPassword(value: try PasswordGenerator.generate(options: options))
            }
            generatedWith = options
            copiedID = nil
            copiedAll = false
        } catch {
            self.error = "生成失败，请重试。"
        }
    }

    private func copy(_ value: String) -> Bool {
        NSPasteboard.general.clearContents()
        guard NSPasteboard.general.setString(value, forType: .string) else {
            error = "无法写入剪贴板，请重试。"
            return false
        }
        return true
    }
}

private struct GeneratedPassword: Identifiable {
    let id = UUID()
    let value: String
}

private struct NumberSetting: View {
    let title: String
    let unit: String
    @Binding var value: Int
    let range: ClosedRange<Int>

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                Text(title)
                Spacer()
                Text("\(value) \(unit)")
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.sidebarLabel)
                Stepper(title, value: $value, in: range)
                    .labelsHidden()
                    .accessibilityValue("\(value) \(unit)")
            }
            Slider(value: Binding(
                get: { Double(max(range.lowerBound, value)) },
                set: { value = Int($0.rounded()) }
            ), in: Double(range.lowerBound)...Double(range.upperBound))
            .controlSize(.small)
            .accessibilityLabel(title)
            .accessibilityValue("\(value) \(unit)")
        }
    }
}

enum PasswordCharacterType: String, CaseIterable {
    case letter = "字母", digit = "数字", symbol = "符号"

    var color: Color {
        switch self {
        case .letter: AppTheme.ink
        case .digit: AppTheme.digit
        case .symbol: AppTheme.symbol
        }
    }

    static func formatted(_ password: String) -> AttributedString {
        var result = AttributedString(password)
        for index in result.characters.indices {
            let character = result.characters[index]
            let type: Self = character.isNumber ? .digit : character.isLetter ? .letter : .symbol
            result[index...index].foregroundColor = type.color
        }
        return result
    }
}

private struct PasswordRow: View {
    let index: Int
    let password: String
    let copied: Bool
    let onSave: () -> Void
    let onCopy: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(PasswordCharacterType.formatted(password))
                .font(.system(.title3, design: .monospaced))
                .textSelection(.enabled)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onSave) {
                Label("存为账户", systemImage: "person.badge.plus")
            }
            .help("将此密码保存为账户")
            .accessibilityLabel("保存第 \(index) 条密码为账户")
            Button(action: onCopy) {
                Text(copied ? "已复制" : "复制")
                    .frame(minWidth: 46)
            }
            .help(copied ? "已复制" : "复制密码")
            .accessibilityLabel("复制第 \(index) 条密码")
        }
        .padding(.vertical, 12)
        .frame(minHeight: MacLayout.rowHeight)
    }
}
