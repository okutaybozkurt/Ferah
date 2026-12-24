import Foundation
import Testing

/// Koddaki metinler İngilizcedir, Türkçeleri `App/Localizable.xcstrings` içindedir.
/// Katalogda hiç olmayan metni `scripts/metinler.sh` bulur.
@Suite("Çeviriler") struct LocalizationTests {
    private struct Catalog: Decodable {
        struct Entry: Decodable { let localizations: [String: Localization]? }
        struct Localization: Decodable { let stringUnit: Unit?, variations: Variations? }
        struct Variations: Decodable { let plural: [String: Form] }
        struct Form: Decodable { let stringUnit: Unit }
        struct Unit: Decodable { let state: String, value: String }
        let sourceLanguage: String
        let strings: [String: Entry]
    }

    private func catalog() throws -> Catalog {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: root.appending(path: "App/Localizable.xcstrings")))
    }

    /// Çeviride değerlerin sırası değişebilir ("%2$@"); sayısı ve türü değişemez.
    private func placeholders(_ text: String) -> [String] {
        text.matches(of: /%(?:\d+\$)?(@|lld)/).map { String($0.1) }.sorted()
    }

    @Test("Her metnin Türkçesi var ve aynı değerleri gösteriyor")
    func everyTextIsTranslated() throws {
        let catalog = try catalog()
        #expect(catalog.sourceLanguage == "en")
        #expect(catalog.strings.count > 150)
        let endings: Set<Character> = [".", "?", "…"]
        for (key, entry) in catalog.strings where !key.isEmpty {
            guard let unit = entry.localizations?["tr"]?.stringUnit else {
                Issue.record("Türkçesi yok: \(key)")
                continue
            }
            #expect(unit.state == "translated" && !unit.value.isEmpty, "\(key)")
            #expect(placeholders(unit.value) == placeholders(key), "\(key) → \(unit.value)")
            if placeholders(key).count > 1 { #expect(unit.value.contains("%1$"), "\(key) → \(unit.value)") }
            #expect(key.last.map(endings.contains) == unit.value.last.map(endings.contains), "\(key) → \(unit.value)")
        }
    }

    @Test("İngilizcede sayıyla değişen metinlerin tekili de yazılı")
    func englishHasSingularForms() throws {
        let strings = try catalog().strings
        for key in ["%lld files", "%lld days ago", "%lld weeks ago", "%lld months ago", "more than %lld years ago"] {
            #expect(strings[key]?.localizations?["en"]?.variations?.plural["one"] != nil, "\(key)")
        }
    }
}
