import Foundation

/// Hidden island moments. They never replace a temperature, never fire from
/// an alert, and never keep the animation running in Low Power Mode.
enum IslandSecrets {
    static let keyboardCode = "volcano"

    static func isElevenEleven(_ date: Date, calendar: Calendar = .current) -> Bool {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return parts.hour == 11 && parts.minute == 11
    }

    static func matchesKeyboardCode(_ buffer: String) -> Bool {
        buffer.lowercased().hasSuffix(keyboardCode)
    }

    /// Clears the buffer after a match so one typed code records one encounter.
    static func consumeKeyboardCode(_ buffer: inout String) -> Bool {
        guard matchesKeyboardCode(buffer) else { return false }
        buffer = ""
        return true
    }

    static func nextMood(_ mood: Int) -> Int {
        (mood + 1) % 3
    }
}

struct IslandEncounter: Codable, Equatable, Identifiable {
    var id: Date { date }
    var date: Date
    var kind: String
}

enum IslandEncounterJournal {
    static var url: URL {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return root.appendingPathComponent("MacFan/island-encounters.json")
    }

    static func record(_ kind: String, at date: Date = .now) {
        var entries = load()
        entries.append(IslandEncounter(date: date, kind: kind))
        if entries.count > 40 { entries.removeFirst(entries.count - 40) }
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    static func load() -> [IslandEncounter] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([IslandEncounter].self, from: data)) ?? []
    }
}
