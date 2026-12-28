import Foundation

/// Finds a command by the beginning of its words, whatever their order, their
/// case and their accents.
enum CommandSearch {
    static func rank<Item>(_ items: [Item], for query: String, by text: (Item) -> String) -> [Item] {
        let wanted = words(query)
        guard !wanted.isEmpty else { return items }
        return items.enumerated()
            .compactMap { index, item in score(words(text(item)), wanted).map { (item, $0, index) } }
            .sorted { ($0.1, $0.2) < ($1.1, $1.2) }
            .map(\.0)
    }

    /// Nil when a word is missing. Lower is better: the first words of a title
    /// count more than the ones that explain it.
    private static func score(_ words: [String], _ wanted: [String]) -> Int? {
        var total = 0
        for word in wanted {
            if let place = words.firstIndex(where: { $0.hasPrefix(word) }) {
                total += place
            } else if words.contains(where: { $0.contains(word) }) {
                total += 100
            } else {
                return nil
            }
        }
        return total
    }

    private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en"))
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }
}
