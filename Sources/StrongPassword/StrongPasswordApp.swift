import Foundation
import Security
import SwiftUI

@main
struct StrongPasswordApp: App {
    @StateObject private var accounts = AccountStore(icons: WebsiteIcons(directory: WebsiteIcons.cacheDirectory))

    var body: some Scene {
        WindowGroup {
            WorkspaceView()
                .environmentObject(accounts)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 960, height: 700)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}

struct PasswordOptions: Equatable {
    var length = 24
    var count = 5
    var includeLowercase = true
    var includeUppercase = true
    var includeDigits = true
    var includeSymbols = true
    var excludeAmbiguous = true
    var requireEachEnabledSet = true

    var minimumLength: Int {
        requireEachEnabledSet ? max(1, selectedCharacterSets.count) : 1
    }

    var estimatedBits: Int {
        let sizes = selectedCharacterSets.map { Double($0.characters.count) }
        let pool = sizes.reduce(0, +)
        guard pool > 0, length >= minimumLength else { return 0 }
        // Count required draws from each smaller set. Ignore the final shuffle for a conservative estimate.
        let required = requireEachEnabledSet ? sizes : []
        let remaining = Double(length - required.count) * log2(pool)
        return Int(required.reduce(remaining) { $0 + log2($1) })
    }

    var selectedCharacterSets: [CharacterSetSpec] {
        var sets: [CharacterSetSpec] = []

        if includeLowercase {
            sets.append(CharacterSetSpec(
                characters: characters(from: "abcdefghijklmnopqrstuvwxyz")
            ))
        }

        if includeUppercase {
            sets.append(CharacterSetSpec(
                characters: characters(from: "ABCDEFGHIJKLMNOPQRSTUVWXYZ")
            ))
        }

        if includeDigits {
            sets.append(CharacterSetSpec(
                characters: characters(from: "0123456789")
            ))
        }

        if includeSymbols {
            sets.append(CharacterSetSpec(
                characters: characters(from: "!@#$%^&*()-_=+[]{};:,.?/|~")
            ))
        }

        return sets
    }

    private func characters(from source: String) -> [Character] {
        guard excludeAmbiguous else {
            return Array(source)
        }

        let ambiguous = Set<Character>("0O1Il".map { $0 })
        return source.filter { !ambiguous.contains($0) }
    }
}

struct CharacterSetSpec: Equatable {
    let characters: [Character]
}

enum PasswordGenerator {
    static func generate(options: PasswordOptions) throws -> String {
        let sets = options.selectedCharacterSets
        let pool = sets.flatMap(\.characters)
        var password: [Character] = []

        if options.requireEachEnabledSet {
            for set in sets {
                password.append(try randomElement(from: set.characters))
            }
        }

        while password.count < options.length {
            password.append(try randomElement(from: pool))
        }

        return String(try securelyShuffled(password))
    }

    private static func randomElement(from characters: [Character]) throws -> Character {
        guard !characters.isEmpty else {
            throw PasswordError.emptyCharacterSet
        }

        return characters[try secureRandomInt(upperBound: characters.count)]
    }

    private static func securelyShuffled(_ characters: [Character]) throws -> [Character] {
        guard characters.count > 1 else {
            return characters
        }

        var result = characters
        for index in stride(from: result.count - 1, through: 1, by: -1) {
            let swapIndex = try secureRandomInt(upperBound: index + 1)
            result.swapAt(index, swapIndex)
        }
        return result
    }

    private static func secureRandomInt(upperBound: Int) throws -> Int {
        guard upperBound > 0 else {
            throw PasswordError.emptyCharacterSet
        }

        let bound = UInt64(upperBound)
        let minimum = (0 &- bound) % bound

        while true {
            let value = try secureRandomUInt64()
            if value >= minimum {
                return Int(value % bound)
            }
        }
    }

    private static func secureRandomUInt64() throws -> UInt64 {
        var value: UInt64 = 0
        let status = withUnsafeMutableBytes(of: &value) { buffer in
            SecRandomCopyBytes(kSecRandomDefault, buffer.count, buffer.baseAddress!)
        }

        guard status == errSecSuccess else {
            throw PasswordError.randomSourceFailed(status)
        }

        return value
    }
}

private enum PasswordError: Error {
    case emptyCharacterSet
    case randomSourceFailed(OSStatus)
}
