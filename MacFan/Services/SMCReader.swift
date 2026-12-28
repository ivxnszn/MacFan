@preconcurrency import Darwin
import Foundation
import IOKit

protocol ThermalTelemetryProviding: Sendable {
    func snapshot() async -> ThermalSnapshot
    /// Every temperature key that answers, for someone who can name them.
    func temperatureKeys() async -> [String]
    /// What the whole Mac draws, when a sensor says so.
    func systemWatts() async -> Double?
    func resetAfterWake() async
}

extension ThermalTelemetryProviding {
    func temperatureKeys() async -> [String] { [] }
    func systemWatts() async -> Double? { nil }
}

/// Read-only access to the Apple SMC user client. Fan writes intentionally do not exist in this type.
/// The wire layout follows the public MIT-licensed research cited in THIRD_PARTY_NOTICES.md.
final class SMCConnection {
    enum Error: Swift.Error, LocalizedError {
        case connectionFailed
        case ioKit(kern_return_t)
        case invalidKey
        case invalidPayloadSize(UInt32)
        case unsupportedWireLayout(Int)
        case firmware(UInt8)

        var errorDescription: String? {
            switch self {
            case .connectionFailed: LocalizedCopy.text("Could not open the Apple SMC read-only client.")
            case .ioKit(let code): LocalizedCopy.format("Apple SMC IOKit error 0x%@.", String(code, radix: 16))
            case .invalidKey: LocalizedCopy.text("The SMC key must contain exactly four ASCII characters.")
            case .invalidPayloadSize(let size): LocalizedCopy.format("Apple SMC returned an unsupported payload size (%d bytes).", size)
            case .unsupportedWireLayout(let size): LocalizedCopy.format("The Apple SMC parameter block has an unsupported layout (%d bytes).", size)
            case .firmware(let result): LocalizedCopy.format("Apple SMC rejected the read (0x%@).", String(result, radix: 16))
            }
        }
    }

    private enum Command: UInt8 {
        case kernelIndex = 2
        case readBytes = 5
        case readIndex = 8
        case readKeyInfo = 9
    }

    private typealias Bytes32 = (
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
    )

    private struct Version {
        var major: UInt8 = 0
        var minor: UInt8 = 0
        var build: UInt8 = 0
        var reserved: UInt8 = 0
        var release: UInt16 = 0
    }

    private struct PLimitData {
        var version: UInt16 = 0
        var length: UInt16 = 0
        var cpuPLimit: UInt32 = 0
        var gpuPLimit: UInt32 = 0
        var memPLimit: UInt32 = 0
    }

    private struct KeyInfoWire {
        var dataSize: UInt32 = 0
        var dataType: UInt32 = 0
        var attributes: UInt8 = 0
    }

    /// The AppleSMC client accepts an 80-byte parameter block.
    private struct Param {
        var key: UInt32 = 0
        var version = Version()
        var pLimit = PLimitData()
        var keyInfo = KeyInfoWire()
        var padding: UInt16 = 0
        var result: UInt8 = 0
        var status: UInt8 = 0
        var data8: UInt8 = 0
        var data32: UInt32 = 0
        var bytes: Bytes32 = (
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        )
    }

    struct KeyInfo: Sendable {
        let size: UInt32
        let type: String
    }

    private let connection: io_connect_t
    private var keyInfoCache: [String: KeyInfo] = [:]

    init() throws {
        let wireSize = MemoryLayout<Param>.stride
        guard wireSize == 80 else { throw Error.unsupportedWireLayout(wireSize) }
        var iterator: io_iterator_t = 0
        let matchingNames = ["AppleSMC", "AppleSMCKeysEndpoint"]
        var foundService: io_service_t = 0

        for matchingName in matchingNames {
            guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(matchingName), &iterator) == kIOReturnSuccess else {
                continue
            }
            let candidate = IOIteratorNext(iterator)
            IOObjectRelease(iterator)
            iterator = 0
            if candidate != 0 {
                foundService = candidate
                break
            }
        }

        guard foundService != 0 else { throw Error.connectionFailed }
        defer { IOObjectRelease(foundService) }

        var opened: io_connect_t = 0
        let result = IOServiceOpen(foundService, mach_task_self_, 0, &opened)
        guard result == kIOReturnSuccess else { throw Error.ioKit(result) }
        connection = opened
    }

    deinit { IOServiceClose(connection) }

    func keyInfo(for key: String) throws -> KeyInfo {
        if let cached = keyInfoCache[key] { return cached }
        var input = Param()
        input.key = try fourCharacterCode(key)
        input.data8 = Command.readKeyInfo.rawValue
        let output = try call(input)
        guard output.result == 0 else { throw Error.firmware(output.result) }
        var type = output.keyInfo.dataType.bigEndian
        let bytes = withUnsafeBytes(of: &type) { Array($0) }
        let info = KeyInfo(size: output.keyInfo.dataSize, type: String(bytes: bytes, encoding: .ascii) ?? "????")
        keyInfoCache[key] = info
        return info
    }

    func read(key: String) throws -> (bytes: [UInt8], info: KeyInfo) {
        let info = try keyInfo(for: key)
        guard info.size <= 32 else { throw Error.invalidPayloadSize(info.size) }
        var input = Param()
        input.key = try fourCharacterCode(key)
        input.keyInfo.dataSize = info.size
        input.data8 = Command.readBytes.rawValue
        let output = try call(input)
        guard output.result == 0 else { throw Error.firmware(output.result) }
        let bytes = withUnsafeBytes(of: output.bytes) { Array($0.prefix(Int(info.size))) }
        return (bytes, info)
    }

    func enumerateKeys(limit: Int = 4_096) -> [String] {
        guard let count = try? readUInt32(key: "#KEY") else { return [] }
        let boundedCount = min(Int(count), limit)
        var result: [String] = []
        result.reserveCapacity(boundedCount)

        for index in 0..<boundedCount {
            var input = Param()
            input.data8 = Command.readIndex.rawValue
            input.data32 = UInt32(index)
            guard let output = try? call(input), output.result == 0 else { continue }
            let key = string(from: output.key)
            if key.count == 4 { result.append(key) }
        }
        return result
    }

    func readFloat(key: String) throws -> Double {
        let value = try read(key: key)
        if value.info.size == 4, value.bytes.count >= 4 {
            let bits = value.bytes.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
            return Double(Float(bitPattern: bits))
        }
        guard value.bytes.count >= 2 else { throw Error.invalidPayloadSize(value.info.size) }
        let raw = value.bytes.withUnsafeBytes { UInt16(bigEndian: $0.loadUnaligned(as: UInt16.self)) }
        return Double(raw) / 4.0
    }

    func readTemperature(key: String) throws -> Double? {
        let value = try read(key: key)
        switch value.info.type {
        case "sp78":
            guard value.bytes.count >= 2 else { return nil }
            let raw = value.bytes.withUnsafeBytes { UInt16(bigEndian: $0.loadUnaligned(as: UInt16.self)) }
            return Double(Int16(bitPattern: raw)) / 256.0
        case "flt ", "flt":
            guard value.bytes.count >= 4 else { return nil }
            let bits = value.bytes.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
            return Double(Float(bitPattern: bits))
        default:
            return nil
        }
    }

    func readUInt8(key: String) throws -> UInt8 {
        let value = try read(key: key)
        guard let first = value.bytes.first else { throw Error.firmware(0x83) }
        return first
    }

    private func readUInt32(key: String) throws -> UInt32 {
        let value = try read(key: key)
        guard value.bytes.count >= 4 else { throw Error.firmware(0x83) }
        return value.bytes.withUnsafeBytes { UInt32(bigEndian: $0.loadUnaligned(as: UInt32.self)) }
    }

    private func call(_ source: Param) throws -> Param {
        var input = source
        var output = Param()
        var outputSize = MemoryLayout<Param>.stride
        let result = IOConnectCallStructMethod(
            connection,
            UInt32(Command.kernelIndex.rawValue),
            &input,
            MemoryLayout<Param>.stride,
            &output,
            &outputSize
        )
        guard result == kIOReturnSuccess else { throw Error.ioKit(result) }
        guard outputSize == MemoryLayout<Param>.stride else { throw Error.invalidPayloadSize(UInt32(outputSize)) }
        return output
    }

    private func fourCharacterCode(_ string: String) throws -> UInt32 {
        let bytes = Array(string.utf8)
        guard bytes.count == 4 else { throw Error.invalidKey }
        return bytes.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    private func string(from code: UInt32) -> String {
        let bytes: [UInt8] = [
            UInt8((code >> 24) & 0xff), UInt8((code >> 16) & 0xff),
            UInt8((code >> 8) & 0xff), UInt8(code & 0xff)
        ]
        return String(bytes: bytes, encoding: .ascii) ?? ""
    }
}

private struct SMCDiscovery: Sendable {
    struct FanDescriptor: Sendable {
        let index: Int
        let minimumRPM: Double
        let maximumRPM: Double
    }

    let fans: [FanDescriptor]
    /// The keys MacFan knows. Only these decide how hot the Mac is.
    let sensorKeys: [String]
    /// Keys that only the model's profile names. They are shown, and never
    /// drive an alert or a fan.
    let extraKeys: [String]

    static func make(using connection: SMCConnection, profile: MacHardwareProfile?) -> SMCDiscovery {
        let fanCount = min(Int((try? connection.readUInt8(key: "FNum")) ?? 0), 8)
        let fanIndices: [Int]
        if fanCount > 0 {
            fanIndices = Array(0..<fanCount)
        } else {
            fanIndices = (0..<8).filter { (try? connection.keyInfo(for: "F\($0)Ac")) != nil }
        }

        let preferred = [
            // Apple-silicon die hot spots first, followed by older/fallback
            // CPU and GPU zones. Missing keys are simply ignored at discovery.
            "TCMz", "TCMb", "TRDX",
            "Tp0P", "Tp0T", "Tp1T", "Tp2T", "Tp3T", "Tp4T",
            "Te04", "Te05", "Te06",
            "Tg0e", "Tg0f", "Tg0g", "Tg0h", "Tg0i", "Tg0j", "Tg0r",
            "TC0P", "TC0E", "TC0F", "TC0D", "TG0P", "TG0D", "TG0T", "TB0T"
        ]
        // Probe the small known set directly. Enumerating ~1,600 SMC keys made
        // first launch feel frozen on Apple silicon even though only a few
        // temperature keys are needed.
        var selected = preferred.filter { key in
            guard let info = try? connection.keyInfo(for: key) else { return false }
            return SensorKeySelection.temperatureTypes.contains(info.type)
        }

        if selected.count < 2 {
            let dynamic = SensorKeySelection.dynamicTemperatureKeys(
                enumerated: connection.enumerateKeys()
            ) { key in
                try? connection.keyInfo(for: key).type
            }
            selected = Array(Set(selected).union(dynamic)).sorted()
        }

        let fans = fanIndices.map { index in
            let minimum = (try? connection.readFloat(key: "F\(index)Mn"))
                .flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } ?? 0
            let maximum = (try? connection.readFloat(key: "F\(index)Mx"))
                .flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? max(minimum + 1, 1)
            return FanDescriptor(index: index, minimumRPM: minimum, maximumRPM: max(maximum, minimum + 1))
        }
        let extra = (profile?.sensors ?? []).prefix(MacHardwareProfile.sensorLimit).map(\.key).filter { key in
            !selected.contains(key)
                && (try? connection.keyInfo(for: key)).map { SensorKeySelection.temperatureTypes.contains($0.type) } == true
        }
        return SMCDiscovery(fans: fans, sensorKeys: selected, extraKeys: extra)
    }

    static func sensorName(for key: String) -> String {
        if key == "TRDX" || key.hasPrefix("TG") || key.hasPrefix("Tg") { return LocalizedCopy.text("GPU thermal") }
        if key.hasPrefix("TP") || key.hasPrefix("Tp") || key.hasPrefix("TC") || key.hasPrefix("Te") { return LocalizedCopy.text("CPU thermal") }
        if key.hasPrefix("TB") { return LocalizedCopy.text("Battery") }
        return LocalizedCopy.format("Thermal %@", key)
    }
}

actor AppleSMCTelemetryService: ThermalTelemetryProviding {
    private var connection: SMCConnection?
    /// Kept until the Mac wakes: probing every key on each tick would be slow.
    private var discovery: SMCDiscovery?
    private var unavailableReason: String?
    private let profile = MacHardwareProfile.ofThisMac

    init() {
        do {
            connection = try SMCConnection()
            unavailableReason = nil
        } catch {
            connection = nil
            unavailableReason = error.localizedDescription
        }
    }

    func snapshot() -> ThermalSnapshot {
        if connection == nil { reconnect() }
        guard let connection else {
            return ThermalSnapshot(
                timestamp: .now,
                hottest: nil,
                cpu: nil,
                gpu: nil,
                fans: [],
                sensors: [],
                sourceStatus: unavailableReason.map(LocalizedCopy.text) ?? LocalizedCopy.text("Apple SMC telemetry is unavailable.")
            )
        }

        let discovery: SMCDiscovery
        if let found = self.discovery {
            discovery = found
        } else {
            discovery = .make(using: connection, profile: profile)
            self.discovery = discovery
        }

        // The fastest sampling tick is 2 s, so a sub-second value cache never
        // hits; every read goes straight to the SMC connection.
        let known = readings(of: discovery.sensorKeys, using: connection)
        let sensors = known + readings(of: discovery.extraKeys, using: connection)

        let fans = discovery.fans.compactMap { descriptor -> FanReading? in
            guard let actual = try? connection.readFloat(key: "F\(descriptor.index)Ac"), actual.isFinite, actual >= 0 else { return nil }
            let target = (try? connection.readFloat(key: "F\(descriptor.index)Tg"))
                .flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
            return FanReading(
                id: descriptor.index,
                name: fanName(descriptor.index, of: discovery.fans.count),
                actualRPM: actual,
                minimumRPM: descriptor.minimumRPM,
                maximumRPM: descriptor.maximumRPM,
                firmwareTargetRPM: target
            )
        }

        let cpu = known.filter { Self.isCPUSensor($0.key) }.max { $0.celsius < $1.celsius }
        let gpu = known.filter { Self.isGPUSensor($0.key) }.max { $0.celsius < $1.celsius }
        let hottest = [cpu, gpu].compactMap { $0 }.max { $0.celsius < $1.celsius }
            ?? known.max { $0.celsius < $1.celsius }
        let status = sensors.isEmpty
            ? LocalizedCopy.text("Apple SMC opened, but no readable thermal sensors were found.")
            : LocalizedCopy.format("Live Apple SMC · %d sensors · %d fans", sensors.count, fans.count)

        return ThermalSnapshot(
            timestamp: .now,
            hottest: hottest,
            cpu: cpu,
            gpu: gpu,
            fans: fans,
            // Canonical ordering prevents two similarly warm sensors swapping
            // position from looking like a brand-new snapshot to the UI.
            // Screens that need a heat ranking sort their local presentation.
            sensors: sensors.sorted { $0.key < $1.key },
            sourceStatus: status
        )
    }

    func systemWatts() -> Double? {
        guard let connection else { return nil }
        for key in CoderDiagnostics.powerKeys {
            if let watts = CoderDiagnostics.liveWatts(try? connection.readFloat(key: key)) { return watts }
        }
        return nil
    }

    func resetAfterWake() {
        connection = nil
        discovery = nil
        reconnect()
    }

    func temperatureKeys() -> [String] {
        guard let connection else { return [] }
        return SensorKeySelection.dynamicTemperatureKeys(enumerated: connection.enumerateKeys(), limit: .max) { key in
            try? connection.keyInfo(for: key).type
        }.filter { key in
            // Unused keys answer zero or nonsense.
            (try? connection.readTemperature(key: key)).flatMap { $0 }.map((5...130).contains) == true
        }
    }

    private func readings(of keys: [String], using connection: SMCConnection) -> [SensorReading] {
        keys.compactMap { key in
            guard let temperature = try? connection.readTemperature(key: key),
                  (-10...130).contains(temperature) else { return nil }
            let name = profile?.sensorName(key).map(LocalizedCopy.text) ?? SMCDiscovery.sensorName(for: key)
            return SensorReading(key: key, name: name, celsius: temperature)
        }
    }

    private func fanName(_ index: Int, of count: Int) -> String {
        if let name = profile?.fanName(index) { return LocalizedCopy.text(name) }
        return count == 2
            ? LocalizedCopy.text(index == 0 ? "Left fan" : "Right fan")
            : LocalizedCopy.format("Fan %d", index + 1)
    }

    private static func isCPUSensor(_ key: String) -> Bool {
        key.hasPrefix("TP") || key.hasPrefix("Tp") || key.hasPrefix("TC") || key.hasPrefix("Te")
    }

    private static func isGPUSensor(_ key: String) -> Bool {
        key == "TRDX" || key.hasPrefix("TG") || key.hasPrefix("Tg")
    }

    private func reconnect() {
        do {
            connection = try SMCConnection()
            unavailableReason = nil
        } catch {
            connection = nil
            unavailableReason = error.localizedDescription
        }
    }
}

/// Deterministic, in-memory fixture used only by UI tests. It never opens Apple SMC
/// and keeps test runs from touching the user's telemetry database.
actor FixtureTelemetryService: ThermalTelemetryProviding {
    private let scenario: UITestScenario
    private var tick = 0

    init(scenario: UITestScenario) {
        self.scenario = scenario
    }

    func snapshot() -> ThermalSnapshot {
        tick += 1
        let wobble = sin(Double(tick % 24) / 24 * .pi * 2)
        var fans: [FanReading] = []
        if let rpm = scenario.fanRPM {
            fans = ["Left fan", "Right fan"].enumerated().map { index, name in
                let actual = rpm < 1 ? 0 : min(6_800, rpm + wobble * 40 + Double(index) * 60)
                return FanReading(id: index, name: LocalizedCopy.text(name), actualRPM: actual, minimumRPM: 2_317, maximumRPM: 6_800, firmwareTargetRPM: nil)
            }
        }
        guard let celsius = scenario.cpuCelsius else {
            return ThermalSnapshot(timestamp: .now, hottest: nil, cpu: nil, gpu: nil, fans: fans, sensors: [], sourceStatus: LocalizedCopy.text("Sample readings"))
        }
        let cpu = SensorReading(key: "TC0P", name: LocalizedCopy.text("CPU thermal"), celsius: celsius + wobble * 0.4)
        let gpu = SensorReading(key: "TG0P", name: LocalizedCopy.text("GPU thermal"), celsius: celsius - 4)
        let battery = SensorReading(key: "TB0T", name: LocalizedCopy.text("Battery"), celsius: 31)
        return ThermalSnapshot(
            timestamp: .now,
            hottest: cpu,
            cpu: cpu,
            gpu: gpu,
            fans: fans,
            sensors: [cpu, gpu, battery] + (0..<12).map { index in
                // Cores differ by a few degrees, and never pass the hottest one.
                let isFast = index >= 4, number = isFast ? index - 3 : index + 1
                return SensorReading(
                    key: isFast ? "Tp0\(number)" : "Te0\(number)",
                    name: "\(LocalizedCopy.text("CPU")) \(isFast ? "P" : "E")\(number)",
                    celsius: celsius - 1 - Double((index * 5) % 9) * (celsius - 30) / 60 - (isFast ? 0 : 6) + wobble * Double(index % 3) * 0.6
                )
            },
            sourceStatus: LocalizedCopy.text("Sample readings")
        )
    }

    func resetAfterWake() { }
}
