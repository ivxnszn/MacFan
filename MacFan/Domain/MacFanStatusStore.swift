import Foundation

enum MacFanStatusStore {
    static var url: URL {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return root.appendingPathComponent("MacFan/status.json")
    }

    static func save(_ report: MacFanCLIReport) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(report) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    /// Nil when the app is closed: an old temperature is not a status.
    static func loadFresh(now: Date = .now) -> MacFanCLIReport? {
        load().flatMap { $0.isFresh(now: now) ? $0 : nil }
    }

    static func load() -> MacFanCLIReport? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(MacFanCLIReport.self, from: data)
    }

    static var profileURL: URL {
        url.deletingLastPathComponent().appendingPathComponent("profile.json")
    }

    static func saveProfile(_ profile: MacHardwareProfile) {
        guard MacHardwareProfile.validate(profile) else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(profile), data != (try? Data(contentsOf: profileURL)) else { return }
        try? FileManager.default.createDirectory(at: profileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: profileURL, options: .atomic)
    }

    static func loadProfile() -> MacHardwareProfile? {
        guard let data = try? Data(contentsOf: profileURL) else { return nil }
        return try? JSONDecoder().decode(MacHardwareProfile.self, from: data)
    }
}
