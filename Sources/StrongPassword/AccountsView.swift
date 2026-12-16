import AppKit
import SwiftUI

struct AccountsView: View {
    @EnvironmentObject private var store: AccountStore
    @Binding var section: WorkspaceSection
    @FocusState private var searchFocused: Bool
    @FocusState private var listFocused: Bool
    @State private var search = ""
    @State private var selection: String?
    @State private var editor: AccountEditorRequest?
    @State private var editRequest: AccountRecord?
    @State private var deleted = false
    @State private var deletion: AccountRecord?
    @State private var errorMessage: String?
    @State private var status = ""
    @State private var selectedFolder: String?
    @State private var expandedFolders = Set<String>()
    @State private var initializedFolders = false

    private var directories: [AccountDirectory] { AccountDirectory.build(from: store.records) }
    private var isSearching: Bool { !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var filtered: [AccountRecord] {
        store.records.filter {
            $0.matches(search) && (isSearching || AccountDirectory.contains($0, in: selectedFolder))
        }
        .sorted {
            let order = $0.entryName.localizedStandardCompare($1.entryName)
            return order == .orderedSame ? $0.title.localizedStandardCompare($1.title) == .orderedAscending : order == .orderedAscending
        }
    }

    var body: some View {
        if section == .accounts { accounts }
    }

    private var accounts: some View {
        let entries = filtered
        let selected = entries.first { $0.listID == selection } ?? entries.first
        return WorkspaceLayout(section: $section) {
            storage
            directorySidebar
            if store.backend == .gopass { syncControl }
        } content: {
            HSplitView {
                entryList(entries, current: selected?.listID)
                    .frame(minWidth: 252, idealWidth: 268, maxWidth: 352)
                    .background(AppTheme.alternate)
                detailPane(selected)
                    .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
                    .layoutPriority(1)
            }
        }
        .onChange(of: entries.map(\.listID)) { ids in
            if !ids.contains(where: { $0 == selection }) { selection = ids.first }
        }
        .onChange(of: selection) { _ in
            status = ""
            editRequest = nil
        }
        .task(id: editRequest?.id) {
            guard let record = editRequest else { return }
            defer { editRequest = nil }
            do {
                let value = try await store.read(record)
                guard !Task.isCancelled else { return }
                editor = AccountEditorRequest(record: value, isNew: false)
            } catch { if !Task.isCancelled { errorMessage = error.localizedDescription } }
        }
        .onDisappear { editRequest = nil }
        .task(id: deleted) {
            guard deleted else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { deleted = false }
        }
        .task(id: status) {
            guard !status.isEmpty else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { status = "" }
        }
        .task {
            await store.reload()
            reconcileDirectories()
            status = ""
        }
        .onChange(of: store.backend) { _ in
            selection = nil
            selectedFolder = nil
            search = ""
            expandedFolders = []
            initializedFolders = false
        }
        .onChange(of: store.records) { _ in reconcileDirectories() }
        .sheet(item: $editor) { request in
            AccountEditor(record: request.record, isNew: request.isNew)
                .environmentObject(store)
        }
        .alert("删除账户？", isPresented: Binding(
            get: { deletion != nil }, set: { if !$0 { deletion = nil } }
        )) {
            Button("取消", role: .cancel) { deletion = nil }
            Button("删除", role: .destructive) {
                guard let record = deletion else { return }
                Task {
                    do { try await store.delete(record); deleted = true }
                    catch { errorMessage = error.localizedDescription }
                }
                deletion = nil
            }
        } message: {
            Text(store.backend == .gopass
                 ? "将从 gopass 删除“\(deletion?.title ?? "")”。Git 历史可能仍保留旧版本。"
                 : "将从钥匙串移除“\(deletion?.title ?? "")”及其密码，此操作无法撤销。")
        }
        .alert("操作失败", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) { Button("好") { errorMessage = nil } }
        message: { Text(errorMessage ?? "") }
    }

    private var storage: some View {
        Picker("存储位置", selection: Binding(get: { store.backend }, set: { backend in
            Task { await store.select(backend); status = "" }
        })) {
            ForEach(AccountBackend.allCases) { backend in
                Label(backend.rawValue, systemImage: backend == .gopass ? "externaldrive" : "key.horizontal")
                    .tag(backend)
            }
        }
        .labelsHidden()
        .controlSize(.regular)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        .disabled(store.isBusy)
    }

    @ViewBuilder private func detailPane(_ selected: AccountRecord?) -> some View {
        if let loadError = store.loadError {
            VStack(spacing: 14) {
                Image(systemName: "lock.trianglebadge.exclamationmark")
                    .font(.largeTitle).foregroundStyle(AppTheme.secondary)
                Text(loadError).multilineTextAlignment(.center).textSelection(.enabled)
                Button("重试") { Task { await store.reload() } }.disabled(store.isBusy)
            }
            .padding(30)
        } else if let selected {
            AccountInspector(record: selected, status: status, onCopy: copy, onEdit: { editRequest = selected },
                             onDelete: { deletion = selected })
                .id(selected.id)
        } else if store.isBusy {
            ProgressView()
        } else {
            VStack(spacing: 12) {
                Image(systemName: isSearching ? "magnifyingglass" : "folder")
                    .font(.system(size: 28)).foregroundStyle(AppTheme.secondary)
                Text(isSearching ? "没有匹配的账户" : "暂无账户").font(.headline)
                if isSearching { Button("清除搜索") { search = "" } }
                else { Button("添加账户", action: addAccount) }
            }
        }
    }

    private func entryList(_ entries: [AccountRecord], current: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                folderTitle
                    .font(MacLayout.paneTitle)
                    .foregroundStyle(AppTheme.ink)
                Spacer(minLength: 0)
                if store.isBusy {
                    ProgressView().controlSize(.small)
                } else {
                    Button { Task { await store.reload(); status = "" } } label: {
                        Image(systemName: "arrow.clockwise").toolbarIcon()
                    }
                    .help("刷新账户").accessibilityLabel("刷新账户")
                    .keyboardShortcut("r", modifiers: .command)
                }
                Button(action: addAccount) { Image(systemName: "plus").toolbarIcon() }
                    .foregroundStyle(AppTheme.accent)
                    .help("添加账户").accessibilityLabel("添加账户")
                    .keyboardShortcut("n", modifiers: .command)
                    .disabled(store.isBusy)
            }
            .buttonStyle(.borderless)
            .padding(.leading, 16).padding(.trailing, 12)
            .frame(height: MacLayout.toolbarHeight)

            searchBar.padding(.horizontal, 12).padding(.bottom, 4)
            ScrollViewReader { reader in
                List(selection: Binding(get: { current }, set: { if let key = $0 { selection = key } })) {
                    ForEach(entries, id: \.listID) { record in
                        let folder = record.parentPath.isEmpty ? "根目录" : record.parentPath
                        let subtitle = record.gopassPath == nil ? record.username : folder
                        HStack(spacing: 10) {
                            WebsiteIconView(icons: store.icons, record: record, size: 28)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(record.entryName)
                                    .font(MacLayout.rowTitle)
                                Group {
                                    if current == record.listID {
                                        Text(subtitle) // Use native selection contrast when focused.
                                    } else {
                                        Text(subtitle).foregroundStyle(AppTheme.secondary)
                                    }
                                }
                                .font(.callout)
                            }
                        }
                        .lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: .infinity, minHeight: MacLayout.rowHeight, alignment: .leading)
                        .contentShape(Rectangle())
                        .tag(record.listID)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 1, leading: 9, bottom: 1, trailing: 9))
                        .help(record.gopassPath ?? record.title)
                        .contextMenu {
                            if let path = record.gopassPath, store.backend == .gopass {
                                Button("复制条目路径") { copy(path, "条目路径") }
                                    .disabled(store.isBusy)
                            }
                            Button("编辑账户…") { editRequest = record }.disabled(store.isBusy)
                        }
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .focused($listFocused)
                .defaultFocus($listFocused, true)
                .onAppear {
                    if let current { reader.scrollTo(current) }
                }
                .onChange(of: current) { key in
                    if let key { reader.scrollTo(key) }
                }
                .onChange(of: entries.map(\.listID)) { _ in
                    if let current { reader.scrollTo(current) }
                }
            }
        }
    }

    @ViewBuilder private var folderTitle: some View {
        if deleted {
            Text("账户已删除")
        } else if isSearching {
            Text("搜索所有目录").lineLimit(1)
        } else if let selectedFolder, !selectedFolder.isEmpty {
            let names = selectedFolder.split(separator: "/")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(names.indices, id: \.self) { index in
                        if index != names.startIndex {
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(AppTheme.secondary)
                        }
                        Button(String(names[index])) {
                            selectFolder(names[...index].joined(separator: "/"))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            Text(selectedFolder == nil ? "全部账户" : "根目录").lineLimit(1)
        }
    }

    private var searchBar: some View {
        HStack(spacing: 4) {
            Button { searchFocused = true } label: { Image(systemName: "magnifyingglass").toolbarIcon() }
                .buttonStyle(.plain).foregroundStyle(AppTheme.secondary)
                .accessibilityLabel("搜索账户").keyboardShortcut("f", modifiers: .command)
            TextField(store.backend == .gopass ? "搜索条目路径" : "搜索名称、网站或用户名", text: $search)
                .textFieldStyle(.plain).font(.body)
                .focused($searchFocused)
                .onSubmit { listFocused = true }
                .onExitCommand { search = ""; searchFocused = false }
            if !search.isEmpty {
                Button { search = "" } label: { Image(systemName: "xmark.circle.fill").toolbarIcon() }
                    .buttonStyle(.plain).help("清除搜索").accessibilityLabel("清除搜索")
            } else {
                Text("⌘F").padding(.trailing, 8).font(.callout).foregroundStyle(AppTheme.secondary).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 2).frame(height: 32)
        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(searchFocused ? Color.accentColor : .clear, lineWidth: 2))
    }

    private var syncControl: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            Button {
                Task {
                    do { try await store.sync(); status = "" }
                    catch { errorMessage = error.localizedDescription }
                }
            } label: {
                Label(store.syncError == nil ? "同步 gopass" : "重试同步", systemImage: "arrow.triangle.2.circlepath")
                    .frame(maxWidth: .infinity, minHeight: MacLayout.iconTarget, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(store.syncError ?? "同步 gopass Git 远端，修改后自动同步")
            .disabled(store.isBusy)
            .padding(.vertical, 4)
            if !store.syncStatus.isEmpty {
                Text(store.syncStatus).font(.callout)
                    .foregroundStyle(store.syncError == nil ? AppTheme.secondary : Color.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(store.syncError ?? "")
            }
        }
        .padding(.horizontal, MacLayout.contentInset)
        .padding(.bottom, 12)
    }

    private var directorySidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                directoryShortcut("全部账户", icon: "tray.full", folder: nil, count: store.records.count)
                if store.backend == .gopass {
                    directoryShortcut("根目录", icon: "house", folder: "",
                                      count: store.records.filter { AccountDirectory.contains($0, in: "") }.count)
                    HStack(spacing: 4) {
                        Text("目录").font(.callout.weight(.medium))
                        Spacer()
                        Button { expandedFolders = directories.reduce(into: []) { $0.formUnion($1.allPaths) } } label: {
                            Image(systemName: "plus.square.on.square").toolbarIcon()
                        }
                        .help("展开全部目录").accessibilityLabel("展开全部目录")
                        Button { expandedFolders = [] } label: { Image(systemName: "minus.square").toolbarIcon() }
                            .help("折叠全部目录").accessibilityLabel("折叠全部目录")
                    }
                    .foregroundStyle(AppTheme.sidebarLabel)
                    .buttonStyle(.plain)
                    .padding(.leading, 10).padding(.trailing, 4).padding(.top, 12).padding(.bottom, 4)
                    ForEach(directories) { directory in
                        AccountDirectoryRow(directory: directory, selection: isSearching ? nil : selectedFolder,
                                            expanded: $expandedFolders, onSelect: selectFolder)
                    }
                }
            }
            .padding(.horizontal, 10).padding(.bottom, 12)
        }
    }

    private func directoryShortcut(_ title: String, icon: String, folder: String?, count: Int) -> some View {
        Button { selectFolder(folder) } label: {
            HStack(spacing: 8) {
                Image(systemName: icon).frame(width: 20).foregroundStyle(Color.accentColor)
                Text(title).lineLimit(1)
                Spacer(minLength: 4)
                Text("\(count)").font(.callout).monospacedDigit().foregroundStyle(AppTheme.sidebarLabel)
            }
            .padding(.horizontal, 10).frame(height: MacLayout.sidebarRowHeight)
            .background(!isSearching && selectedFolder == folder ? AppTheme.navigation : .clear,
                        in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(!isSearching && selectedFolder == folder ? .isSelected : [])
    }

    private func selectFolder(_ folder: String?) {
        selectedFolder = folder
        search = ""
    }

    private func reconcileDirectories() {
        let paths = directories.reduce(into: Set<String>()) { $0.formUnion($1.allPaths) }
        if let selectedFolder, !selectedFolder.isEmpty, !paths.contains(selectedFolder) { self.selectedFolder = nil }
        expandedFolders.formIntersection(paths)
        if !initializedFolders && !store.records.isEmpty {
            expandedFolders = Set(directories.map(\.path))
            initializedFolders = true
        }
    }

    private func addAccount() {
        editor = AccountEditorRequest(record: AccountRecord(), isNew: true)
    }

    private func copy(_ value: String, _ field: String) {
        NSPasteboard.general.clearContents()
        if NSPasteboard.general.setString(value, forType: .string) {
            status = "\(field)已复制"
        } else { errorMessage = "无法写入剪贴板，请重试。" }
    }
}

private struct AccountDirectoryRow: View {
    let directory: AccountDirectory
    let selection: String?
    @Binding var expanded: Set<String>
    let onSelect: (String?) -> Void

    var body: some View {
        if directory.children.isEmpty {
            folderButton.padding(.leading, 16)
        } else {
            DisclosureGroup(isExpanded: Binding(
                get: { expanded.contains(directory.path) },
                set: { if $0 { expanded.insert(directory.path) } else { expanded.remove(directory.path) } }
            )) {
                ForEach(directory.children) { child in
                    AccountDirectoryRow(directory: child, selection: selection, expanded: $expanded, onSelect: onSelect)
                        .padding(.leading, 6)
                }
            } label: { folderButton }
        }
    }

    private var folderButton: some View {
        Button {
            onSelect(directory.path)
            expanded.insert(directory.path)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: selection == directory.path ? "folder.fill" : "folder")
                    .foregroundStyle(Color.accentColor).frame(width: 20)
                Text(directory.name).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                Text("\(directory.count)").font(.callout).monospacedDigit().foregroundStyle(AppTheme.sidebarLabel)
            }
            .padding(.horizontal, 8).frame(height: MacLayout.directoryRowHeight)
            .background(selection == directory.path ? AppTheme.navigation : .clear,
                        in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(directory.path)
        .accessibilityLabel("目录 \(directory.path)，\(directory.count) 个账户")
        .accessibilityAddTraits(selection == directory.path ? .isSelected : [])
    }
}

private struct AccountEditorRequest: Identifiable {
    let record: AccountRecord
    let isNew: Bool
    var id: UUID { record.id }
}
