import XCTest

/// Reads the sources, so it lives here: macOS asks before it lets the app's own
/// tests read a folder of the owner.
final class StringCatalogTests: XCTestCase {
    private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func catalog() throws -> [String: [String: String]] {
        let data = try Data(contentsOf: root.appendingPathComponent("MacFan/Resources/Localizable.xcstrings"))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try XCTUnwrap(json["strings"] as? [String: [String: Any]])
        return strings.mapValues { entry in
            (entry["localizations"] as? [String: [String: [String: String]]] ?? [:]).compactMapValues { $0["stringUnit"]?["value"] }
        }
    }

    func testEveryEntryIsWrittenInBothLanguagesWithTheSameBlanks() throws {
        let strings = try catalog()
        XCTAssertGreaterThan(strings.count, 200)
        func blanks(_ text: String) -> [String] {
            // "%2$@" fills the same blank as the second "%@".
            let found = text.replacingOccurrences(of: "%%", with: "").matches(of: /%(?:(\d)\$)?(\.\d)?([@df])/)
            return found.enumerated().map { "\($1.1.map(String.init) ?? String($0 + 1))\($1.3)" }.sorted()
        }
        for (key, values) in strings {
            XCTAssertFalse(values["en"]?.isEmpty ?? true, "\(key): no English")
            XCTAssertFalse(values["fr"]?.isEmpty ?? true, "\(key): no French")
            for (language, value) in values { XCTAssertEqual(blanks(value), blanks(key), "\(key): \(language) fills other blanks") }
        }
        XCTAssertEqual(strings["Now"]?["fr"], "Maintenant")
        XCTAssertEqual(strings["History"]?["fr"], "Historique")
    }

    /// A sentence without its French would show up in English in a French app.
    func testEverySentenceOfTheAppIsInTheCatalog() throws {
        let known = Set(try catalog().keys)
        let files = try XCTUnwrap(FileManager.default.enumerator(at: root.appendingPathComponent("MacFan"), includingPropertiesForKeys: nil))
        var used = 0
        for case let file as URL in files where file.pathExtension == "swift" {
            let source = try String(contentsOf: file, encoding: .utf8)
            for match in source.matches(of: /LocalizedCopy\.(?:text|format)\(\s*"((?:[^"\\]|\\.)*)"/) where !match.1.contains("\\(") {
                let key = match.1.replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\n", with: "\n")
                XCTAssertTrue(known.contains(key), "\(file.lastPathComponent): \"\(key)\" is not in the catalog")
                used += 1
            }
        }
        XCTAssertGreaterThan(used, 150)
    }
}
