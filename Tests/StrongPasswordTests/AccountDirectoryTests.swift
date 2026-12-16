import Testing
@testable import StrongPassword

private func entry(_ path: String) -> AccountRecord {
    AccountRecord(title: path, gopassPath: path)
}

@Test func directoryHierarchyAndCounts() {
    let records = ["demo/group/admin", "demo/group/developer", "demo/sample/token", "demo2/token", "root-entry"].map(entry)
    let tree = AccountDirectory.build(from: records)
    #expect(tree.map(\.path) == ["demo", "demo2"])
    #expect(tree[0].count == 3)
    #expect(tree[0].children.map(\.path) == ["demo/group", "demo/sample"])
    #expect(tree[0].children[0].count == 2)
    #expect(tree[0].allPaths == Set(["demo", "demo/group", "demo/sample"]))
    #expect(AccountDirectory.build(from: []).isEmpty)
}

@Test func folderScopeUsesPathBoundaries() {
    let records = ["demo", "demo/admin", "demo/group/user", "demo2/token", "root"].map(entry)
    #expect(records.filter { AccountDirectory.contains($0, in: "demo") }.map(\.title) == ["demo/admin", "demo/group/user"])
    #expect(records.filter { AccountDirectory.contains($0, in: "") }.map(\.title) == ["demo", "root"])
    #expect(records.filter { AccountDirectory.contains($0, in: nil) }.count == 5)
    #expect(records.filter { AccountDirectory.contains($0, in: "deleted-folder") }.isEmpty)
}

@Test func entryNamesDoNotSplitKeychainTitles() {
    #expect(entry("demo/group/admin").entryName == "admin")
    #expect(entry("demo/group/admin").parentPath == "demo/group")
    #expect(entry("root-entry").parentPath.isEmpty)
    let keychainRecord = AccountRecord(title: "https://example.com/account")
    #expect(keychainRecord.entryName == keychainRecord.title)
    #expect(AccountDirectory.build(from: [keychainRecord]).isEmpty)
}

@Test func listSelectionSurvivesReloadAndSeparatesMatchingNames() {
    #expect(entry("team/admin").listID == entry("team/admin").listID)
    #expect(entry("team/admin").listID != entry("personal/admin").listID)
    #expect(AccountRecord(title: "admin").listID != AccountRecord(title: "admin").listID)
}

@Test @MainActor func copyPathUsesTheFullEntryPathEvenWhenParentIsHidden() throws {
    var copied: String?
    func row(_ record: AccountRecord) -> AccountInspector {
        AccountInspector(record: record, status: "", onCopy: { value, field in
            copied = value
            #expect(field == "条目路径")
        }, onEdit: {}, onDelete: {})
    }

    for path in ["工作/网页/团队 账号", "root-entry"] {
        let action = try #require(row(entry(path)).copyPathAction)
        action()
        #expect(copied == path)
    }
    #expect(row(AccountRecord(title: "example.com/user")).copyPathAction == nil)
    #expect(row(entry("")).copyPathAction == nil)
}
