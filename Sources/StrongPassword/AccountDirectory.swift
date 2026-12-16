import Foundation

struct AccountDirectory: Identifiable, Equatable {
    let path: String
    let count: Int
    let children: [AccountDirectory]
    var id: String { path }
    var name: String { path.components(separatedBy: "/").last ?? path }

    static func build(from records: [AccountRecord]) -> [AccountDirectory] {
        var counts: [String: Int] = [:]
        for record in records {
            guard let path = record.gopassPath else { continue }
            let parts = path.split(separator: "/").dropLast()
            var prefix = ""
            for part in parts {
                prefix = prefix.isEmpty ? String(part) : prefix + "/" + part
                counts[prefix, default: 0] += 1
            }
        }
        let byParent = Dictionary(grouping: counts.keys) { path in
            path.split(separator: "/").dropLast().joined(separator: "/")
        }
        func children(of parent: String) -> [AccountDirectory] {
            (byParent[parent] ?? []).sorted {
                $0.localizedStandardCompare($1) == .orderedAscending
            }.map { path in
                AccountDirectory(path: path, count: counts[path] ?? 0, children: children(of: path))
            }
        }
        return children(of: "")
    }

    static func contains(_ record: AccountRecord, in folder: String?) -> Bool {
        guard let folder else { return true }
        guard let path = record.gopassPath else { return false }
        if folder.isEmpty { return !path.contains("/") }
        return path.hasPrefix(folder + "/")
    }

    var allPaths: Set<String> {
        children.reduce(into: Set([path])) { $0.formUnion($1.allPaths) }
    }
}

extension AccountRecord {
    // A fresh gopass listing assigns new UUIDs, but keeps each path stable.
    var listID: String { gopassPath ?? id.uuidString }

    var iconID: String {
        if let gopassPath { return "gopass/" + gopassPath }
        return "keychain/" + id.uuidString
    }

    var entryName: String {
        gopassPath?.components(separatedBy: "/").last ?? title
    }

    var parentPath: String {
        gopassPath?.split(separator: "/").dropLast().joined(separator: "/") ?? ""
    }
}
