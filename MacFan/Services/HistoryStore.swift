import Foundation
import SQLite3

/// Multi-resolution telemetry retention:
///   - `samples`: raw ticks (3–10 s cadence), kept 24 hours;
///   - `agg60`:   1-minute min/avg/max/last buckets, kept 7 days;
///   - `agg300`:  5-minute min/avg/max/last buckets, kept 30 days;
///   - `moments`: load, power and projects of every minute, kept 30 days;
///   - `builds`:  finished builds, kept 30 days.
/// Raw rows older than 24 hours cascade into both tiers and are deleted, so the
/// database stays bounded while long ranges keep genuine peaks and troughs.
actor HistoryStore {
    private var database: SQLiteConnection?
    /// End of the last rollup. The next one has nothing to do before it moves.
    private var rolledUpTo: TimeInterval = 0

    init(fileURL: URL? = nil, inMemory: Bool = false) {
        let url = fileURL ?? Self.defaultDatabaseURL()
        if !inMemory {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        database = Self.open(path: inMemory ? ":memory:" : url.path)
    }

    private static func open(path: String) -> SQLiteConnection? {
        guard let database = SQLiteConnection(path: path) else { return nil }
        database.execute("PRAGMA journal_mode=WAL;")
        database.execute("PRAGMA synchronous=NORMAL;")
        createTable("samples", key: "timestamp", columns: sampleColumns, on: database)
        // The primary key already is this index. Earlier versions kept both.
        database.execute("DROP INDEX IF EXISTS samples_timestamp_idx;")
        for tier in tiers { createTable(tier.table, key: "bucket", columns: tierColumns, on: database) }
        createTable("moments", key: "minute", columns: momentColumns, on: database)
        createTable("builds", key: "started", columns: [.init(name: "build", definition: "TEXT")], on: database)
        migrateLegacyHourly(on: database)
        for tier in tiers {
            // Older aggregate tiers only carried CPU averages. They remain
            // readable after migration; unknown historical extrema fall back
            // to that average instead of being fabricated from hottest-die data.
            database.execute("UPDATE \(tier.table) SET cpu_min = cpu_avg WHERE cpu_min IS NULL AND cpu_avg IS NOT NULL;")
            database.execute("UPDATE \(tier.table) SET cpu_max = cpu_avg WHERE cpu_max IS NULL AND cpu_avg IS NOT NULL;")
            database.execute("UPDATE \(tier.table) SET cpu_sample_count = sample_count WHERE cpu_sample_count IS NULL AND cpu_avg IS NOT NULL;")
            // Pre-count schemas stored only averages. Preserve their best
            // available weighting by treating a present metric as observed
            // for the row's recorded sample count; a missing nullable
            // target contributes zero observations rather than diluting a
            // later non-null target average.
            for metric in ["rpm", "firmware_target", "macfan_target"] {
                database.execute("UPDATE \(tier.table) SET \(metric)_sample_count = CASE WHEN \(metric)_avg IS NULL THEN 0 ELSE COALESCE(sample_count, 1) END WHERE \(metric)_sample_count IS NULL;")
            }
        }
        // Recorded after the additive migrations. Existing rows stay readable;
        // the version only marks that this file has been opened.
        database.execute("PRAGMA user_version = 4;")
        return database
    }

    /// Creates the table, or adds what an earlier version of it lacks.
    private static func createTable(_ table: String, key: String, columns: [SchemaColumn], on database: SQLiteConnection) {
        let definitions = columns.map { "\($0.name) \($0.definition)" }.joined(separator: ", ")
        database.execute("CREATE TABLE IF NOT EXISTS \(table) (\(key) REAL PRIMARY KEY NOT NULL, \(definitions));")
        for column in columns { database.addColumnIfMissing(column.name, definition: column.definition, to: table) }
    }

    func record(_ sample: TelemetrySample) {
        let sql = """
            INSERT OR REPLACE INTO samples
            (timestamp, hottest, cpu, gpu, actual_rpm, requested_rpm, firmware_target_rpm, macfan_target_rpm, mode, capability)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """
        guard let statement = database?.statement(sql) else { return }

        sqlite3_bind_double(statement, 1, sample.timestamp.timeIntervalSince1970)
        bind(sample.hottestCelsius, statement, at: 2)
        bind(sample.cpuCelsius, statement, at: 3)
        bind(sample.gpuCelsius, statement, at: 4)
        bind(sample.averageActualRPM, statement, at: 5)
        // `requested_rpm` is retained only for compatibility with existing local databases.
        bind(sample.averageFirmwareTargetRPM, statement, at: 6)
        bind(sample.averageFirmwareTargetRPM, statement, at: 7)
        bind(sample.averageMacFanTargetRPM, statement, at: 8)
        sample.mode.rawValue.withCString { mode in
            sample.capability.rawValue.withCString { capability in
                sqlite3_bind_text(statement, 9, mode, -1, nil)
                sqlite3_bind_text(statement, 10, capability, -1, nil)
                _ = sqlite3_step(statement)
            }
        }

        let cutoff = Self.rawWindowStart(at: sample.timestamp)
        if cutoff != rolledUpTo, pruneAndRollup(cutoff: cutoff, now: sample.timestamp) { rolledUpTo = cutoff }
    }

    /// Raw rows older than this belong to the tiers. Only completed buckets are
    /// compacted: 300 is the least common multiple of both tier widths, so no
    /// bucket is ever rolled from part of its samples and later replaced by the
    /// remainder, which would silently lose history.
    private static func rawWindowStart(at now: Date) -> TimeInterval {
        floor(now.addingTimeInterval(-HistoryRange.day.interval).timeIntervalSince1970 / 300) * 300
    }

    func samples(for range: HistoryRange, now: Date = .now) -> [TelemetrySample] {
        let lowerBound = now.addingTimeInterval(-range.interval).timeIntervalSince1970
        let bucket = range.displayBucketSeconds
        let rawSQL = rawQuery(bucket: bucket)
        let tierTable: String? = switch range {
        case .hour, .sixHours, .day: nil
        case .week: "agg60"
        case .month: "agg300"
        }
        let sql: String
        if let tierTable {
            sql = """
                \(tierQuery(table: tierTable, displayBucket: bucket))
                UNION ALL
                \(rawSQL)
                ORDER BY timestamp ASC;
            """
        } else {
            sql = rawSQL + " ORDER BY timestamp ASC;"
        }

        guard let statement = database?.statement(sql) else { return [] }
        sqlite3_bind_double(statement, 1, lowerBound)
        if tierTable != nil {
            // The split follows the rollup, which can sit before now-24h.
            sqlite3_bind_double(statement, 2, Self.rawWindowStart(at: now))
            // Remaining raw rows are exactly the samples rollup has not deleted.
            // Starting the raw half at the query-time cutoff hides samples that
            // became older than 24 h before the next rollup ran.
            sqlite3_bind_double(statement, 3, lowerBound)
        }

        return mergeDuplicateBuckets(decodeSamples(from: statement))
    }

    /// UNION ALL can still emit the same display timestamp from a rolled tier
    /// and the raw 24 h window. Charts must see one bucket, with peaks kept.
    private func mergeDuplicateBuckets(_ samples: [TelemetrySample]) -> [TelemetrySample] {
        var merged: [TelemetrySample] = []
        for sample in samples {
            guard let last = merged.last, last.timestamp == sample.timestamp else {
                merged.append(sample)
                continue
            }
            merged[merged.count - 1] = TelemetrySample(
                timestamp: last.timestamp,
                hottestCelsius: weightedAverage(last.hottestCelsius, last.recordedCoverageSeconds, sample.hottestCelsius, sample.recordedCoverageSeconds),
                cpuCelsius: weightedAverage(last.cpuCelsius, last.recordedCoverageSeconds, sample.cpuCelsius, sample.recordedCoverageSeconds),
                gpuCelsius: weightedAverage(last.gpuCelsius, last.recordedCoverageSeconds, sample.gpuCelsius, sample.recordedCoverageSeconds),
                averageActualRPM: weightedAverage(last.averageActualRPM, last.recordedCoverageSeconds, sample.averageActualRPM, sample.recordedCoverageSeconds),
                averageFirmwareTargetRPM: weightedAverage(last.averageFirmwareTargetRPM, last.recordedCoverageSeconds, sample.averageFirmwareTargetRPM, sample.recordedCoverageSeconds),
                minCelsius: minOptional(last.minCelsius, sample.minCelsius),
                maxCelsius: maxOptional(last.maxCelsius, sample.maxCelsius),
                minCPUCelsius: minOptional(last.minCPUCelsius, sample.minCPUCelsius),
                maxCPUCelsius: maxOptional(last.maxCPUCelsius, sample.maxCPUCelsius),
                minRPM: minOptional(last.minRPM, sample.minRPM),
                maxRPM: maxOptional(last.maxRPM, sample.maxRPM),
                recordedCoverageSeconds: sumOptional(last.recordedCoverageSeconds, sample.recordedCoverageSeconds),
                modeDurations: mergeDurations(last.modeDurations, sample.modeDurations),
                thermalBandDurations: mergeDurations(last.thermalBandDurations, sample.thermalBandDurations),
                averageMacFanTargetRPM: weightedAverage(last.averageMacFanTargetRPM, last.recordedCoverageSeconds, sample.averageMacFanTargetRPM, sample.recordedCoverageSeconds),
                mode: (sample.recordedCoverageSeconds ?? 0) >= (last.recordedCoverageSeconds ?? 0) ? sample.mode : last.mode,
                capability: (sample.recordedCoverageSeconds ?? 0) >= (last.recordedCoverageSeconds ?? 0) ? sample.capability : last.capability
            )
        }
        return merged
    }

    private func weightedAverage(
        _ lhs: Double?,
        _ lhsWeight: Double?,
        _ rhs: Double?,
        _ rhsWeight: Double?
    ) -> Double? {
        switch (lhs, rhs) {
        case let (lhs?, rhs?):
            let left = max(lhsWeight ?? 1, 0)
            let right = max(rhsWeight ?? 1, 0)
            let total = left + right
            guard total > 0 else { return (lhs + rhs) / 2 }
            return (lhs * left + rhs * right) / total
        case let (lhs?, nil): return lhs
        case let (nil, rhs?): return rhs
        default: return nil
        }
    }

    private func minOptional(_ lhs: Double?, _ rhs: Double?) -> Double? {
        switch (lhs, rhs) {
        case let (lhs?, rhs?): return min(lhs, rhs)
        case let (lhs?, nil): return lhs
        case let (nil, rhs?): return rhs
        default: return nil
        }
    }

    private func maxOptional(_ lhs: Double?, _ rhs: Double?) -> Double? {
        switch (lhs, rhs) {
        case let (lhs?, rhs?): return max(lhs, rhs)
        case let (lhs?, nil): return lhs
        case let (nil, rhs?): return rhs
        default: return nil
        }
    }

    private func sumOptional(_ lhs: Double?, _ rhs: Double?) -> Double? {
        switch (lhs, rhs) {
        case let (lhs?, rhs?): return lhs + rhs
        case let (lhs?, nil): return lhs
        case let (nil, rhs?): return rhs
        default: return nil
        }
    }

    private func mergeDurations<Key: Hashable>(
        _ lhs: [Key: TimeInterval]?,
        _ rhs: [Key: TimeInterval]?
    ) -> [Key: TimeInterval]? {
        guard lhs != nil || rhs != nil else { return nil }
        var result = lhs ?? [:]
        for (key, value) in rhs ?? [:] {
            result[key, default: 0] += value
        }
        return result
    }

    /// Returns exactly the most recent 90 minutes, bucketed into approximately
    /// sixty timestamped bars for the compact popover.
    func thermalTrail(now: Date = .now) -> [TelemetrySample] {
        let lowerBound = now.addingTimeInterval(-90 * 60).timeIntervalSince1970
        let sql = rawQuery(bucket: 90) + " ORDER BY timestamp ASC;"
        guard let statement = database?.statement(sql) else { return [] }
        sqlite3_bind_double(statement, 1, lowerBound)
        return decodeSamples(from: statement)
    }

    // MARK: - What the Mac was doing

    func record(_ moment: Moment) {
        let sql = """
            INSERT OR REPLACE INTO moments (minute, celsius, fan_rpm, cpu, gpu, memory, watts, projects)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?);
        """
        guard let statement = database?.statement(sql) else { return }
        sqlite3_bind_double(statement, 1, moment.at.timeIntervalSince1970)
        bind(moment.celsius, statement, at: 2)
        bind(moment.fanRPM, statement, at: 3)
        bind(moment.cpuPercent, statement, at: 4)
        bind(moment.gpuPercent, statement, at: 5)
        bind(moment.memoryPercent, statement, at: 6)
        bind(moment.watts, statement, at: 7)
        bind(moment.projects.isEmpty ? nil : Self.json(moment.projects), statement, at: 8)
        _ = sqlite3_step(statement)
        sqlite3_reset(statement)
    }

    /// The hottest recorded minute of a stretch of time. A column of a chart
    /// shows its maximum, so this is the minute that explains it.
    func hottestMoment(from start: Date, to end: Date) -> Moment? {
        let sql = "SELECT * FROM (\(Self.momentsSQL)) ORDER BY celsius DESC, minute ASC LIMIT 1;"
        return moments(sql, from: start, to: end).first
    }

    private static let momentsSQL = "SELECT minute, celsius, fan_rpm, cpu, gpu, memory, watts, projects FROM moments WHERE minute >= ? AND minute < ?"

    private func moments(_ sql: String, from start: Date, to end: Date) -> [Moment] {
        guard let statement = database?.statement(sql) else { return [] }
        defer { sqlite3_reset(statement) }
        sqlite3_bind_double(statement, 1, start.timeIntervalSince1970)
        sqlite3_bind_double(statement, 2, end.timeIntervalSince1970)
        var result: [Moment] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            result.append(Moment(
                at: Date(timeIntervalSince1970: sqlite3_column_double(statement, 0)),
                celsius: value(statement, at: 1), fanRPM: value(statement, at: 2), cpuPercent: value(statement, at: 3),
                gpuPercent: value(statement, at: 4), memoryPercent: value(statement, at: 5), watts: value(statement, at: 6),
                projects: text(statement, at: 7).flatMap(Self.decoded) ?? []
            ))
        }
        return result
    }

    /// One row for each build: the same build again replaces itself.
    func record(_ build: BuildReplay) {
        guard let json = Self.json(build),
              let statement = database?.statement("INSERT OR REPLACE INTO builds (started, build) VALUES (?, ?);") else { return }
        sqlite3_bind_double(statement, 1, build.startedAt.timeIntervalSince1970)
        bind(json, statement, at: 2)
        _ = sqlite3_step(statement)
        sqlite3_reset(statement)
    }

    /// Oldest first, with the one that was already running at the start.
    func builds(from start: Date, to end: Date) -> [BuildReplay] {
        guard let statement = database?.statement("SELECT build FROM builds WHERE started >= ? AND started <= ? ORDER BY started ASC;") else { return [] }
        defer { sqlite3_reset(statement) }
        // Rows are found by their beginning. No build lasts half a day.
        sqlite3_bind_double(statement, 1, start.addingTimeInterval(-43_200).timeIntervalSince1970)
        sqlite3_bind_double(statement, 2, end.timeIntervalSince1970)
        var result: [BuildReplay] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            if let build: BuildReplay = text(statement, at: 0).flatMap(Self.decoded), (build.endedAt ?? build.startedAt) >= start { result.append(build) }
        }
        return result
    }

    private static func json(_ value: some Encodable) -> String? {
        (try? JSONEncoder().encode(value)).flatMap { String(data: $0, encoding: .utf8) }
    }

    private static func decoded<Value: Decodable>(_ json: String) -> Value? {
        try? JSONDecoder().decode(Value.self, from: Data(json.utf8))
    }

    // MARK: - Any day

    /// Samples between two dates, from the finest tier that still holds them.
    func samples(from start: Date, to end: Date, bucket: Int, now: Date = .now) -> [TelemetrySample] {
        let raw = Self.rawWindowStart(at: now), lower = start.timeIntervalSince1970
        let tier: Tier? = lower >= raw ? nil : Self.tiers.first { lower >= now.addingTimeInterval(-$0.retention).timeIntervalSince1970 } ?? Self.tiers.last
        // A tier cannot be cut finer than its own rows.
        let bucket = max(bucket, tier?.seconds ?? 1)
        let sql = [tier.map { tierQuery(table: $0.table, displayBucket: bucket) }, rawQuery(bucket: bucket)]
            .compactMap(\.self).joined(separator: " UNION ALL ") + " ORDER BY timestamp ASC;"
        guard let statement = database?.statement(sql) else { return [] }
        defer { sqlite3_reset(statement) }
        sqlite3_bind_double(statement, 1, lower)
        if tier != nil {
            sqlite3_bind_double(statement, 2, raw)
            sqlite3_bind_double(statement, 3, lower)
        }
        return mergeDuplicateBuckets(decodeSamples(from: statement)).filter { $0.timestamp < end }
    }

    /// The highest temperature of every five minutes, for the last thirty days.
    func heatMap(now: Date = .now) -> HeatMap {
        let sql = """
            SELECT bucket, COALESCE(cpu_max, temp_max) FROM agg300 WHERE bucket >= ?
            UNION ALL
            SELECT CAST(timestamp / 300 AS INTEGER) * 300, MAX(COALESCE(cpu, hottest)) FROM samples GROUP BY 1;
        """
        guard let statement = database?.statement(sql) else { return HeatMap(readings: [], now: now) }
        defer { sqlite3_reset(statement) }
        sqlite3_bind_double(statement, 1, now.addingTimeInterval(-HistoryRange.month.interval).timeIntervalSince1970)
        var readings: [TrailColumns.Point] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let celsius = value(statement, at: 1) else { continue }
            readings.append(.init(at: Date(timeIntervalSince1970: sqlite3_column_double(statement, 0)), value: celsius))
        }
        return HeatMap(readings: readings, now: now)
    }

    /// Fills the long tiers at once, for the fixtures. Nothing else writes there.
    func seed(minutes: [TelemetrySample], moments: [Moment], builds: [BuildReplay]) {
        let raw = Self.rawWindowStart(at: .now)
        database?.execute("BEGIN IMMEDIATE;")
        for tier in Self.tiers {
            let sql = """
                INSERT OR REPLACE INTO \(tier.table) (bucket, sample_count, temp_min, temp_avg, temp_max, cpu_min, cpu_avg, cpu_max, cpu_sample_count,
                                                      rpm_min, rpm_avg, rpm_max, rpm_sample_count, mode, capability, coverage_seconds)
                VALUES (?1, 1, ?2, ?2, ?2, ?2, ?2, ?2, 1, ?3, ?3, ?3, 1, 'system', 'ready', ?4);
            """
            guard let statement = database?.statement(sql) else { continue }
            for sample in minutes where sample.timestamp.timeIntervalSince1970 < raw {
                sqlite3_reset(statement)
                sqlite3_bind_double(statement, 1, (sample.timestamp.timeIntervalSince1970 / Double(tier.seconds)).rounded(.down) * Double(tier.seconds))
                bind(sample.cpuCelsius, statement, at: 2)
                bind(sample.averageActualRPM, statement, at: 3)
                sqlite3_bind_double(statement, 4, Double(tier.seconds))
                _ = sqlite3_step(statement)
            }
            sqlite3_reset(statement)
        }
        for moment in moments { record(moment) }
        for build in builds { record(build) }
        database?.execute("COMMIT;")
        // The last day is still raw, exactly as the app would have written it.
        for sample in minutes where sample.timestamp.timeIntervalSince1970 >= raw {
            for beat in 0..<10 {
                var next = sample
                next.timestamp += Double(beat) * 30
                if next.timestamp < .now { record(next) }
            }
        }
    }

    func purgeAll() {
        for table in ["samples", "moments", "builds"] { database?.execute("DELETE FROM \(table);") }
        for tier in Self.tiers { database?.execute("DELETE FROM \(tier.table);") }
        // Deleted rows otherwise stay readable in the file.
        database?.execute("VACUUM;")
        database?.execute("PRAGMA wal_checkpoint(TRUNCATE);")
    }

    func close() {
        database = nil
    }

    private static func defaultDatabaseURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("MacFan", isDirectory: true).appendingPathComponent("telemetry.sqlite")
    }

    private func bind(_ value: Double?, _ statement: OpaquePointer, at index: Int32) {
        if let value {
            sqlite3_bind_double(statement, index, value)
        } else {
            sqlite3_bind_null(statement, index)
        }
    }

    /// SQLite keeps its own copy of the text.
    private func bind(_ text: String?, _ statement: OpaquePointer, at index: Int32) {
        guard let text else {
            sqlite3_bind_null(statement, index)
            return
        }
        sqlite3_bind_text(statement, index, text, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
    }

    private func value(_ statement: OpaquePointer, at index: Int32) -> Double? {
        sqlite3_column_type(statement, index) == SQLITE_NULL ? nil : sqlite3_column_double(statement, index)
    }

    private struct Tier {
        let table: String
        let seconds: Int
        let retention: TimeInterval
    }

    private struct SchemaColumn {
        let name: String
        let definition: String
    }

    /// `requested_rpm` is firmware telemetry under its old name, never a command.
    private static let sampleColumns: [SchemaColumn] = [
        .init(name: "hottest", definition: "REAL"),
        .init(name: "cpu", definition: "REAL"),
        .init(name: "gpu", definition: "REAL"),
        .init(name: "actual_rpm", definition: "REAL"),
        .init(name: "requested_rpm", definition: "REAL"),
        .init(name: "firmware_target_rpm", definition: "REAL"),
        .init(name: "macfan_target_rpm", definition: "REAL"),
        .init(name: "mode", definition: "TEXT"),
        .init(name: "capability", definition: "TEXT")
    ]

    private static let tierColumns: [SchemaColumn] = [
        .init(name: "sample_count", definition: "INTEGER"),
        .init(name: "temp_min", definition: "REAL"),
        .init(name: "temp_avg", definition: "REAL"),
        .init(name: "temp_max", definition: "REAL"),
        .init(name: "temp_last", definition: "REAL"),
        .init(name: "cpu_min", definition: "REAL"),
        .init(name: "cpu_avg", definition: "REAL"),
        .init(name: "cpu_max", definition: "REAL"),
        .init(name: "cpu_sample_count", definition: "INTEGER"),
        .init(name: "gpu_avg", definition: "REAL"),
        .init(name: "rpm_min", definition: "REAL"),
        .init(name: "rpm_avg", definition: "REAL"),
        .init(name: "rpm_max", definition: "REAL"),
        .init(name: "rpm_last", definition: "REAL"),
        .init(name: "rpm_sample_count", definition: "INTEGER"),
        .init(name: "firmware_target_avg", definition: "REAL"),
        .init(name: "firmware_target_sample_count", definition: "INTEGER"),
        .init(name: "macfan_target_avg", definition: "REAL"),
        .init(name: "macfan_target_sample_count", definition: "INTEGER"),
        .init(name: "mode", definition: "TEXT"),
        .init(name: "capability", definition: "TEXT"),
        .init(name: "coverage_seconds", definition: "REAL"),
        .init(name: "mode_system_seconds", definition: "REAL"),
        .init(name: "mode_smart_boost_seconds", definition: "REAL"),
        .init(name: "mode_max_seconds", definition: "REAL"),
        .init(name: "mode_expert_seconds", definition: "REAL"),
        .init(name: "band_muted_seconds", definition: "REAL"),
        .init(name: "band_cool_seconds", definition: "REAL"),
        .init(name: "band_indigo_seconds", definition: "REAL"),
        .init(name: "band_violet_seconds", definition: "REAL"),
        .init(name: "band_amber_seconds", definition: "REAL"),
        .init(name: "band_hot_seconds", definition: "REAL")
    ]

    private static let momentColumns: [SchemaColumn] = [
        .init(name: "celsius", definition: "REAL"),
        .init(name: "fan_rpm", definition: "REAL"),
        .init(name: "cpu", definition: "REAL"),
        .init(name: "gpu", definition: "REAL"),
        .init(name: "memory", definition: "REAL"),
        .init(name: "watts", definition: "REAL"),
        .init(name: "projects", definition: "TEXT")
    ]

    /// A recorded sample is allowed to represent at most the app's forced
    /// history-write cadence. Longer intervals are telemetry gaps (usually
    /// sleep) and must not inflate duration insights.
    static let maximumCoveredInterval: TimeInterval = 30

    private static let tiers = [
        Tier(table: "agg60", seconds: 60, retention: HistoryRange.week.interval),
        Tier(table: "agg300", seconds: 300, retention: HistoryRange.month.interval)
    ]

    /// Compaction is all-or-nothing: raw observations are deleted only after
    /// every aggregate tier and retention prune has succeeded. This prevents a
    /// transient SQLite error from turning a recoverable rollup into lost
    /// history.
    private func pruneAndRollup(cutoff: TimeInterval, now: Date) -> Bool {
        guard let database, database.execute("BEGIN IMMEDIATE;") else { return false }
        let steps = Self.tiers.map { rollupSQL(tier: $0, cutoff: cutoff) }
            + ["DELETE FROM samples WHERE timestamp < \(cutoff);"]
            + Self.tiers.map { "DELETE FROM \($0.table) WHERE bucket < \(now.addingTimeInterval(-$0.retention).timeIntervalSince1970);" }
            + [("moments", "minute"), ("builds", "started")].map {
                "DELETE FROM \($0.0) WHERE \($0.1) < \(now.addingTimeInterval(-HistoryRange.month.interval).timeIntervalSince1970);"
            }
            + ["COMMIT;"]
        if steps.allSatisfy(database.execute) { return true }
        database.execute("ROLLBACK;")
        return false
    }

    private func rollupSQL(tier: Tier, cutoff: Double) -> String {
        let width = tier.seconds
        let bucketEnd = "(CAST(observed.timestamp / \(width) AS INTEGER) + 1) * \(width)"
        // The correlated subqueries pick the newest row of each bucket so the
        // aggregate keeps a true "latest" value alongside min/avg/max. They read
        // one row through the primary key, never the whole bucket.
        return """
            INSERT OR REPLACE INTO \(tier.table) (
                   bucket, sample_count,
                   temp_min, temp_avg, temp_max, temp_last,
                   cpu_min, cpu_avg, cpu_max, cpu_sample_count, gpu_avg,
                   rpm_min, rpm_avg, rpm_max, rpm_last, rpm_sample_count,
                   firmware_target_avg, firmware_target_sample_count,
                   macfan_target_avg, macfan_target_sample_count,
                   mode, capability,
                   coverage_seconds,
                   mode_system_seconds, mode_smart_boost_seconds, mode_max_seconds, mode_expert_seconds,
                   band_muted_seconds, band_cool_seconds, band_indigo_seconds,
                   band_violet_seconds, band_amber_seconds, band_hot_seconds
            )
            SELECT CAST(observed.timestamp / \(width) AS INTEGER) * \(width),
                   COUNT(*),
                   MIN(observed.hottest), AVG(observed.hottest), MAX(observed.hottest),
                   (SELECT s2.hottest FROM samples s2
                     WHERE s2.timestamp < \(bucketEnd)
                     ORDER BY s2.timestamp DESC LIMIT 1),
                   MIN(observed.cpu), AVG(observed.cpu), MAX(observed.cpu), COUNT(observed.cpu),
                   AVG(observed.gpu),
                   MIN(observed.actual_rpm), AVG(observed.actual_rpm), MAX(observed.actual_rpm),
                   (SELECT s3.actual_rpm FROM samples s3
                     WHERE s3.timestamp < \(bucketEnd)
                     ORDER BY s3.timestamp DESC LIMIT 1),
                   COUNT(observed.actual_rpm),
                   AVG(COALESCE(observed.firmware_target_rpm, observed.requested_rpm)),
                   COUNT(COALESCE(observed.firmware_target_rpm, observed.requested_rpm)),
                   AVG(observed.macfan_target_rpm),
                   COUNT(observed.macfan_target_rpm),
                   (SELECT latest.mode FROM samples latest
                     WHERE latest.timestamp < \(bucketEnd)
                     ORDER BY latest.timestamp DESC LIMIT 1),
                   (SELECT latest.capability FROM samples latest
                     WHERE latest.timestamp < \(bucketEnd)
                     ORDER BY latest.timestamp DESC LIMIT 1),
                   \(Self.durationAggregateSQL)
              FROM \(Self.observedSamplesSQL) AS observed
             WHERE observed.timestamp < \(cutoff)
             GROUP BY CAST(observed.timestamp / \(width) AS INTEGER);
        """
    }

    /// Adds a bounded observed duration to each raw row. The next timestamp is
    /// found through the indexed primary key, avoiding a window over the full
    /// raw table for every short-range query. A missing successor contributes
    /// zero; a distant successor contributes at most 30 seconds.
    private static var observedSamplesSQL: String {
        """
        (
            SELECT sequenced.*,
                   CASE WHEN sequenced.next_timestamp > sequenced.timestamp
                        THEN MIN(\(maximumCoveredInterval), sequenced.next_timestamp - sequenced.timestamp)
                        ELSE 0 END AS coverage_seconds
              FROM (
                    SELECT source.*,
                           (SELECT MIN(successor.timestamp)
                              FROM samples successor
                             WHERE successor.timestamp > source.timestamp) AS next_timestamp
                      FROM samples source
                   ) AS sequenced
        )
        """
    }

    /// Duration columns deliberately use CPU temperature first, matching the
    /// product's headline metric, and fall back to hottest-sensor telemetry only
    /// when CPU telemetry is absent. Thresholds come exclusively from
    /// `ThermalPalette`.
    private static var durationAggregateSQL: String {
        let temperature = "COALESCE(observed.cpu, observed.hottest)"
        return """
        SUM(observed.coverage_seconds),
        SUM(CASE WHEN COALESCE(observed.mode, 'system') = 'system' THEN observed.coverage_seconds ELSE 0 END),
        SUM(CASE WHEN observed.mode = 'smartBoost' THEN observed.coverage_seconds ELSE 0 END),
        SUM(CASE WHEN observed.mode = 'max' THEN observed.coverage_seconds ELSE 0 END),
        SUM(CASE WHEN observed.mode = 'expert' THEN observed.coverage_seconds ELSE 0 END),
        SUM(CASE WHEN \(temperature) IS NULL THEN observed.coverage_seconds ELSE 0 END),
        SUM(CASE WHEN \(temperature) < \(ThermalPalette.indigoMinimum) THEN observed.coverage_seconds ELSE 0 END),
        SUM(CASE WHEN \(temperature) >= \(ThermalPalette.indigoMinimum) AND \(temperature) < \(ThermalPalette.violetMinimum) THEN observed.coverage_seconds ELSE 0 END),
        SUM(CASE WHEN \(temperature) >= \(ThermalPalette.violetMinimum) AND \(temperature) < \(ThermalPalette.amberMinimum) THEN observed.coverage_seconds ELSE 0 END),
        SUM(CASE WHEN \(temperature) >= \(ThermalPalette.amberMinimum) AND \(temperature) < \(ThermalPalette.hotMinimum) THEN observed.coverage_seconds ELSE 0 END),
        SUM(CASE WHEN \(temperature) >= \(ThermalPalette.hotMinimum) THEN observed.coverage_seconds ELSE 0 END)
        """
    }

    /// All range queries produce the same 26-column layout consumed by
    /// `decodeSamples`: hottest and CPU extrema, averages, RPM extrema, latest
    /// state, then additive coverage/mode/thermal-band durations. The latest
    /// row is found below the end of the bucket through the primary key, which
    /// is never empty here and avoids reading the whole table once per bucket.
    private func rawQuery(bucket: Int) -> String {
        """
            SELECT CAST(observed.timestamp / \(bucket) AS INTEGER) * \(bucket) AS timestamp,
                   MIN(observed.hottest), AVG(observed.hottest), MAX(observed.hottest),
                   MIN(observed.cpu), AVG(observed.cpu), MAX(observed.cpu), AVG(observed.gpu),
                   MIN(observed.actual_rpm), AVG(observed.actual_rpm), MAX(observed.actual_rpm),
                   AVG(COALESCE(observed.firmware_target_rpm, observed.requested_rpm)),
                   AVG(observed.macfan_target_rpm),
                   (SELECT latest.mode FROM samples latest
                     WHERE latest.timestamp < (CAST(observed.timestamp / \(bucket) AS INTEGER) + 1) * \(bucket)
                     ORDER BY latest.timestamp DESC LIMIT 1),
                   (SELECT latest.capability FROM samples latest
                     WHERE latest.timestamp < (CAST(observed.timestamp / \(bucket) AS INTEGER) + 1) * \(bucket)
                     ORDER BY latest.timestamp DESC LIMIT 1),
                   \(Self.durationAggregateSQL)
              FROM \(Self.observedSamplesSQL) AS observed
             WHERE observed.timestamp >= ?
             GROUP BY CAST(observed.timestamp / \(bucket) AS INTEGER)
        """
    }

    private func tierQuery(table: String, displayBucket: Int) -> String {
        """
            SELECT CAST(bucket / \(displayBucket) AS INTEGER) * \(displayBucket) AS timestamp,
                   MIN(temp_min), AVG(temp_avg), MAX(temp_max),
                   MIN(COALESCE(cpu_min, cpu_avg)),
                   COALESCE(
                       SUM(cpu_avg * cpu_sample_count) / NULLIF(SUM(cpu_sample_count), 0),
                       AVG(cpu_avg)
                   ),
                   MAX(COALESCE(cpu_max, cpu_avg)), AVG(gpu_avg),
                   MIN(rpm_min),
                   COALESCE(
                       SUM(rpm_avg * rpm_sample_count) / NULLIF(SUM(rpm_sample_count), 0),
                       AVG(rpm_avg)
                   ),
                   MAX(rpm_max),
                   COALESCE(
                       SUM(firmware_target_avg * firmware_target_sample_count)
                           / NULLIF(SUM(firmware_target_sample_count), 0),
                       AVG(firmware_target_avg)
                   ),
                   COALESCE(
                       SUM(macfan_target_avg * macfan_target_sample_count)
                           / NULLIF(SUM(macfan_target_sample_count), 0),
                       AVG(macfan_target_avg)
                   ),
                   (SELECT latest.mode FROM \(table) latest
                     WHERE latest.bucket < (CAST(\(table).bucket / \(displayBucket) AS INTEGER) + 1) * \(displayBucket)
                     ORDER BY latest.bucket DESC LIMIT 1),
                   (SELECT latest.capability FROM \(table) latest
                     WHERE latest.bucket < (CAST(\(table).bucket / \(displayBucket) AS INTEGER) + 1) * \(displayBucket)
                     ORDER BY latest.bucket DESC LIMIT 1),
                   SUM(coverage_seconds),
                   SUM(mode_system_seconds), SUM(mode_smart_boost_seconds),
                   SUM(mode_max_seconds), SUM(mode_expert_seconds),
                   SUM(band_muted_seconds), SUM(band_cool_seconds), SUM(band_indigo_seconds),
                   SUM(band_violet_seconds), SUM(band_amber_seconds), SUM(band_hot_seconds)
              FROM \(table)
             WHERE bucket >= ? AND bucket < ?
             GROUP BY CAST(bucket / \(displayBucket) AS INTEGER)
        """
    }

    private func decodeSamples(from statement: OpaquePointer) -> [TelemetrySample] {
        var result: [TelemetrySample] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let timestamp = Date(timeIntervalSince1970: sqlite3_column_double(statement, 0))
            result.append(
                TelemetrySample(
                    timestamp: timestamp,
                    hottestCelsius: value(statement, at: 2),
                    cpuCelsius: value(statement, at: 5),
                    gpuCelsius: value(statement, at: 7),
                    averageActualRPM: value(statement, at: 9),
                    averageFirmwareTargetRPM: value(statement, at: 11),
                    minCelsius: value(statement, at: 1),
                    maxCelsius: value(statement, at: 3),
                    minCPUCelsius: value(statement, at: 4),
                    maxCPUCelsius: value(statement, at: 6),
                    minRPM: value(statement, at: 8),
                    maxRPM: value(statement, at: 10),
                    recordedCoverageSeconds: value(statement, at: 15),
                    modeDurations: durationMap(
                        statement,
                        keys: FanMode.allCases,
                        startingAt: 16
                    ),
                    thermalBandDurations: durationMap(
                        statement,
                        keys: ThermalBand.allCases,
                        startingAt: 20
                    ),
                    averageMacFanTargetRPM: value(statement, at: 12),
                    mode: FanMode(rawValue: text(statement, at: 13) ?? "") ?? .system,
                    capability: ControlCapability(rawValue: text(statement, at: 14) ?? "") ?? .monitoring
                )
            )
        }
        return result
    }

    private func durationMap<Key: Hashable>(
        _ statement: OpaquePointer,
        keys: [Key],
        startingAt firstColumn: Int32
    ) -> [Key: TimeInterval]? {
        var durations: [Key: TimeInterval] = [:]
        var observedAValue = false
        for (offset, key) in keys.enumerated() {
            let column = firstColumn + Int32(offset)
            if let duration = value(statement, at: column) {
                durations[key] = duration
                observedAValue = true
            }
        }
        return observedAValue ? durations : nil
    }

    private func text(_ statement: OpaquePointer, at index: Int32) -> String? {
        guard let raw = sqlite3_column_text(statement, index) else { return nil }
        return String(cString: raw)
    }

    /// Copies the pre-tier `hourly` rollup table into both aggregate tiers so
    /// existing 30-day history stays visible, then drops it. The legacy schema
    /// only stored averages and a peak, so min falls back to the average.
    private static func migrateLegacyHourly(on database: SQLiteConnection) {
        guard database.hasTable("hourly") else { return }
        for column in [
            ("average_cpu", "REAL"), ("average_gpu", "REAL"), ("peak_temp", "REAL"),
            ("average_requested_rpm", "REAL"), ("average_firmware_target_rpm", "REAL"),
            ("average_macfan_target_rpm", "REAL"), ("mode", "TEXT"), ("capability", "TEXT")
        ] {
            database.addColumnIfMissing(column.0, definition: column.1, to: "hourly")
        }
        var migrated = true
        for table in ["agg60", "agg300"] {
            let copied = database.execute("""
                INSERT OR IGNORE INTO \(table) (
                       bucket, sample_count,
                       temp_min, temp_avg, temp_max, temp_last,
                       cpu_min, cpu_avg, cpu_max, cpu_sample_count, gpu_avg,
                       rpm_min, rpm_avg, rpm_max, rpm_last, rpm_sample_count,
                       firmware_target_avg, firmware_target_sample_count,
                       macfan_target_avg, macfan_target_sample_count,
                       mode, capability,
                       coverage_seconds,
                       mode_system_seconds, mode_smart_boost_seconds, mode_max_seconds, mode_expert_seconds,
                       band_muted_seconds, band_cool_seconds, band_indigo_seconds,
                       band_violet_seconds, band_amber_seconds, band_hot_seconds
                )
                SELECT bucket, 1,
                       average_temp, average_temp, COALESCE(peak_temp, average_temp), average_temp,
                       COALESCE(average_cpu, average_temp), COALESCE(average_cpu, average_temp),
                       COALESCE(average_cpu, average_temp), 1, average_gpu,
                       average_actual_rpm, average_actual_rpm, average_actual_rpm, average_actual_rpm,
                       CASE WHEN average_actual_rpm IS NULL THEN 0 ELSE 1 END,
                       COALESCE(average_firmware_target_rpm, average_requested_rpm),
                       CASE WHEN COALESCE(average_firmware_target_rpm, average_requested_rpm) IS NULL THEN 0 ELSE 1 END,
                       average_macfan_target_rpm,
                       CASE WHEN average_macfan_target_rpm IS NULL THEN 0 ELSE 1 END,
                       mode, capability,
                       NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL
                  FROM hourly;
            """)
            migrated = migrated && copied
        }
        // Never drop the legacy data unless both copies definitely succeeded.
        if migrated {
            database.execute("DROP TABLE hourly;")
        }
    }
}

/// One open SQLite file and its prepared statements. It stays inside the store
/// that owns it, and closes with it.
private final class SQLiteConnection {
    private let handle: OpaquePointer
    private var statements: [String: OpaquePointer] = [:]

    init?(path: String) {
        var opened: OpaquePointer?
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(path, &opened, flags, nil) == SQLITE_OK, let opened else {
            sqlite3_close(opened)
            return nil
        }
        handle = opened
    }

    deinit {
        for statement in statements.values { sqlite3_finalize(statement) }
        sqlite3_close(handle)
    }

    @discardableResult
    func execute(_ sql: String) -> Bool {
        sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK
    }

    /// Compiled once per text, and ready for new values.
    func statement(_ sql: String) -> OpaquePointer? {
        if let known = statements[sql] {
            sqlite3_reset(known)
            return known
        }
        var prepared: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &prepared, nil) == SQLITE_OK, let prepared else { return nil }
        statements[sql] = prepared
        return prepared
    }

    func hasTable(_ table: String) -> Bool { !columns(of: table).isEmpty }

    /// `CREATE TABLE IF NOT EXISTS` does not change a table that exists.
    func addColumnIfMissing(_ column: String, definition: String, to table: String) {
        guard !columns(of: table).contains(column) else { return }
        execute("ALTER TABLE \(table) ADD COLUMN \(column) \(definition);")
    }

    private func columns(of table: String) -> Set<String> {
        var prepared: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "PRAGMA table_info(\(table));", -1, &prepared, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(prepared) }
        var names: Set<String> = []
        while sqlite3_step(prepared) == SQLITE_ROW {
            if let name = sqlite3_column_text(prepared, 1) { names.insert(String(cString: name)) }
        }
        return names
    }
}
