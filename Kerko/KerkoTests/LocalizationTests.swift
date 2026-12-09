import Foundation
import Testing
@testable import Kerko

/// Guards the Albanian translation: nothing missing, placeholders intact, and the strings really load at runtime.
struct LocalizationTests {
    private struct Catalog: Decodable {
        struct Entry: Decodable {
            struct Localization: Decodable { struct Unit: Decodable { let value: String }; let stringUnit: Unit? }
            let shouldTranslate: Bool?
            let localizations: [String: Localization]?
        }
        let strings: [String: Entry]
    }

    private func loadCatalog() throws -> Catalog {
        // KerkoTests/LocalizationTests.swift -> ../Kerko/Localizable.xcstrings
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Kerko/Localizable.xcstrings")
        return try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url))
    }

    /// Format specifiers in order of appearance, ignoring positional numbering ("%1$@" -> "@").
    private func specifiers(_ s: String) -> [String] {
        var result: [String] = []
        let chars = Array(s)
        var i = 0
        while i < chars.count {
            if chars[i] == "%" {
                if i + 1 < chars.count, chars[i + 1] == "%" { i += 2; continue }
                var j = i + 1
                while j < chars.count, chars[j].isNumber || chars[j] == "$" { j += 1 }
                var spec = ""
                while j < chars.count, "lh".contains(chars[j]) { spec.append(chars[j]); j += 1 }
                if j < chars.count { spec.append(chars[j]); result.append(spec) }
                i = j + 1
            } else { i += 1 }
        }
        return result
    }

    @Test func everyStringHasAnAlbanianTranslationWithMatchingPlaceholders() throws {
        let catalog = try loadCatalog()
        #expect(catalog.strings.count > 300)
        for (key, entry) in catalog.strings where entry.shouldTranslate != false {
            guard let sq = entry.localizations?["sq"]?.stringUnit?.value, !sq.isEmpty else {
                Issue.record("Missing Albanian translation: \(key)")
                continue
            }
            #expect(specifiers(sq).sorted() == specifiers(key).sorted(), "Placeholders differ for: \(key)")
        }
    }

    @Test func albanianStringsLoadAtRuntime() throws {
        // The compiled app bundle must contain sq.lproj, and a known key must come back translated.
        let bundle = Bundle(for: LocalizationProbe.self)
        let hostBundle = Bundle.allBundles.first { $0.bundleIdentifier == "com.kerko.Kerko" } ?? bundle
        guard let path = hostBundle.path(forResource: "sq", ofType: "lproj"), let sq = Bundle(path: path) else {
            Issue.record("sq.lproj not found in the app bundle")
            return
        }
        #expect(sq.localizedString(forKey: "Create account", value: "?", table: nil) == "Krijo llogari")
        #expect(sq.localizedString(forKey: "Paid", value: "?", table: nil) == "E paguar")
    }

    @Test func groupEventsAreBuiltFromPartsSoTheyCanBeTranslated() {
        let event = GroupEvent(id: UUID(), groupID: UUID(), type: .settlementConfirmed, actorMemberID: nil,
                               detail: "English audit text", args: ["Arta", "€20,00", "Elira"], createdAt: .now)
        #expect(event.localizedText.contains("Arta") && event.localizedText.contains("€20,00") && event.localizedText.contains("Elira"))
        // Events saved before `args` existed fall back to the stored English text.
        let old = GroupEvent(id: UUID(), groupID: UUID(), type: .expenseAdded, actorMemberID: nil, detail: "Old text", args: nil, createdAt: .now)
        #expect(old.localizedText == "Old text")
    }
}

private final class LocalizationProbe {}

@MainActor
struct LanguageSwitchTests {
    @Test func switchingLanguageChangesNonViewText() throws {
        defer { AppLanguage.apply(.system) }
        let defaults = UserDefaults(suiteName: "kerko-test-\(UUID().uuidString)")!
        let store = LanguageStore(defaults: defaults)

        store.choice = .sq
        #expect(AppLanguage.choice == .sq)
        #expect(loc("Create account") == "Krijo llogari")
        #expect(PaymentStatus.succeeded.title == "E paguar")
        #expect(KerkoError.notAuthenticated.errorDescription == "Hyr për të vazhduar.")

        store.choice = .en
        #expect(loc("Create account") == "Create account")
        #expect(PaymentStatus.succeeded.title == "Paid")
        #expect(defaults.string(forKey: "kerko.language") == "en")

        // The choice is remembered by the next store (next app launch).
        #expect(LanguageStore(defaults: defaults).choice == .en)
    }
}
