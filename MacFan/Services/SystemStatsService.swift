@preconcurrency import Darwin
import Foundation
import IOKit
import IOKit.ps

struct SystemUsage: Sendable, Equatable {
    var cpuTotalPercent: Double
    var perCorePercent: [Double]
    var memoryUsedBytes: UInt64
    var memoryTotalBytes: UInt64
    var swapUsedBytes: UInt64
    var gpuPercent: Double?
    var loadAverage: Double
    var uptime: TimeInterval
    /// ProcessInfo.ThermalState raw value: 0 nominal, 1 fair, 2 serious, 3 critical.
    var thermalStateRaw: Int = 0
    var batteryPercent: Double?
    var batteryCharging: Bool?
    /// Distinguishes charging, battery use, and an adapter connected while the
    /// battery is full/idle. `batteryCharging` alone cannot make that distinction.
    var batteryFlowState: BatteryFlowState = .unknown
    var batteryOnExternalPower: Bool?
    /// Timestamp of the underlying battery hardware read. Cached values retain
    /// this timestamp so UI history never records the same sample repeatedly.
    var batterySampledAt: Date?
    var batteryMinutesRemaining: Int?
    /// Power in watts (positive value). Computed as |current(mA)| × voltage(mV) / 1_000_000
    /// from IOPS ("Current") + AppleSmartBattery/SMC ("Voltage", "AppleRawBatteryVoltage", "Amperage").
    /// Especially accurate and prominent for charging power (W).
    var batteryWatts: Double?
    /// Signed cell-side flow: positive into the battery, negative out of it,
    /// approximately zero while connected and truly idle. This is not
    /// wall/adapter consumption; contradictory/stale readings stay nil.
    var batterySignedWatts: Double?
    /// Battery health as percentage of design capacity (if available).
    var batteryHealthPercent: Double?
    var batteryCycleCount: Int?
    /// Adapter reported watts when available (via IOPS external adapter details).
    var batteryAdapterWatts: Double?
    /// Battery temperature in °C from power source registry (if available).
    var batteryTempC: Double?
    /// Instant current in mA (signed; sign convention varies). Use abs(currentMA) for power.
    var batteryCurrentMA: Double?
    /// Voltage in mV from IOPS or SMC/AppleSmartBattery registry.
    var batteryVoltageMV: Double?
    var diskUsedBytes: UInt64 = 0
    var diskTotalBytes: UInt64 = 0
    /// nil until two samples exist (rates are deltas).
    var networkReceivedKBps: Double?
    var networkSentKBps: Double?

    var networkTotalKBps: Double? {
        guard let networkReceivedKBps, let networkSentKBps else { return nil }
        return networkReceivedKBps + networkSentKBps
    }

    var memoryPercent: Double {
        memoryTotalBytes == 0 ? 0 : Double(memoryUsedBytes) / Double(memoryTotalBytes) * 100
    }

    var diskPercent: Double {
        diskTotalBytes == 0 ? 0 : Double(diskUsedBytes) / Double(diskTotalBytes) * 100
    }

    var thermalStateTitle: String {
        switch thermalStateRaw {
        case 1: LocalizedCopy.text("Fair")
        case 2: LocalizedCopy.text("Serious")
        case 3: LocalizedCopy.text("Critical")
        default: LocalizedCopy.text("Nominal")
        }
    }
}

/// What this Mac is made of. It cannot change while MacFan runs.
struct MacSpecs: Equatable {
    static let current: MacSpecs = UITestScenario.isActive ? .sample : .read()

    /// The marketing name, such as "MacBook Pro 14\" M3 Pro 2023".
    let name: String
    let physicalCores: Int
    let logicalCores: Int
    /// Performance and efficiency cores. The second is zero on Intel.
    let cpuPCores: Int
    let cpuECores: Int
    let memoryGB: Int
    let gpuCores: Int?
    /// Only Intel Macs report one.
    let maxCPUMHz: Int?
    let l2CacheMB: Int?

    /// "8P + 4E" on Apple silicon, physical and logical cores otherwise.
    var coreLabel: String {
        cpuPCores > 0 && cpuECores > 0 ? "\(cpuPCores)P + \(cpuECores)E" : "\(physicalCores)P/\(logicalCores)L"
    }

    var summary: String {
        var parts = [coreLabel, "\(memoryGB)\u{00A0}\(LocalizedCopy.text("GB"))"]
        if let gpuCores, gpuCores > 0 { parts.append(LocalizedCopy.format("%d-core GPU", gpuCores)) }
        return parts.joined(separator: " · ")
    }

    private static func read() -> MacSpecs {
        func number(_ name: String) -> Int {
            // Some of these are 32 bits wide. The rest stays zero, and every Mac is little-endian.
            var value: Int64 = 0
            var size = MemoryLayout<Int64>.size
            return sysctlbyname(name, &value, &size, nil, 0) == 0 ? Int(value) : 0
        }
        func text(_ name: String) -> String {
            var size = 0
            guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "" }
            var buffer = [CChar](repeating: 0, count: size)
            guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return "" }
            return String(cString: buffer)
        }
        let physical = number("hw.physicalcpu")
        let performance = number("hw.perflevel0.physicalcpu")
        let sharedCache = number("hw.perflevel0.l2cachesize") + number("hw.perflevel1.l2cachesize")
        let cache = sharedCache > 0 ? sharedCache : number("hw.l2cachesize")
        let frequency = number("hw.cpufrequency_max")
        return MacSpecs(
            name: MacModelCatalog.friendlyName(model: MacHardwareProfile.currentModel, cpuBrand: text("machdep.cpu.brand_string")),
            physicalCores: physical,
            logicalCores: number("hw.logicalcpu"),
            cpuPCores: performance > 0 ? performance : physical,
            cpuECores: number("hw.perflevel1.physicalcpu"),
            memoryGB: Int(ProcessInfo.processInfo.physicalMemory / 1_073_741_824),
            gpuCores: (RegistryEntry.first(of: "IOAccelerator")?["gpu-core-count"] as? NSNumber)?.intValue,
            maxCPUMHz: frequency > 0 ? frequency / 1_000_000 : nil,
            l2CacheMB: cache > 0 ? cache / 1_048_576 : nil
        )
    }
}

/// One entry of the IOKit registry, released with its owner.
private final class RegistryEntry {
    private let entry: io_registry_entry_t

    private init(_ entry: io_registry_entry_t) { self.entry = entry }

    deinit { IOObjectRelease(entry) }

    static func first(of service: String) -> RegistryEntry? {
        let entry = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(service))
        return entry == 0 ? nil : RegistryEntry(entry)
    }

    subscript(key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}

/// The battery as macOS describes it, and when it was read.
private struct BatteryReading {
    var percent: Double
    var isCharging: Bool
    var flowState: BatteryFlowState
    var onExternalPower: Bool?
    var sampledAt: Date
    var minutesRemaining: Int?
    var watts: Double?
    var healthPercent: Double?
    var cycleCount: Int?
    var adapterWatts: Double?
    var temperatureCelsius: Double?
    var currentMilliamps: Double?
    var voltageMillivolts: Double?
}

/// Host-level usage counters. The delta counters live here, so one instance
/// serves every surface. Slow facts are kept between samples: the GPU for four
/// seconds, the battery for five, the disk for a minute.
actor SystemUsageSampler {
    private var previousTicks: [[UInt32]] = []
    private var previousNetworkTotals: (received: UInt64, sent: UInt64, at: Date)?
    private var cachedGPU: Double?
    private var lastGPURead = Date.distantPast
    private var cachedBattery: BatteryReading?
    private var lastBatteryRead = Date.distantPast
    private var cachedDisk: (used: UInt64, total: UInt64) = (0, 0)
    private var lastDiskRead = Date.distantPast
    /// Asking for the port takes a reference each time, and nothing returns it.
    private let host = mach_host_self()

    /// Delta counters cannot report honest CPU/network activity from a single
    /// read. Prime them over a short interval so the first visible card never
    /// flashes a misleading "0% / 0 cores" state.
    func primedSample() async -> SystemUsage {
        _ = sample()
        // Network rates need more than 200 ms between reads. 250 ms stays
        // short enough for the first visible frame. The wait is detached so a
        // cancelled view cannot collapse that window into a false reading.
        await Task.detached(priority: .utility) {
            try? await Task.sleep(for: .milliseconds(250))
        }.value
        return sample()
    }

    func sample() -> SystemUsage {
        var perCore: [Double] = []
        var totalBusy = 0.0
        var totalAll = 0.0

        if let current = readCPUTicks() {
            if previousTicks.count == current.count {
                for (previous, now) in zip(previousTicks, current) {
                    let user = Double(now[Int(CPU_STATE_USER)] &- previous[Int(CPU_STATE_USER)])
                    let system = Double(now[Int(CPU_STATE_SYSTEM)] &- previous[Int(CPU_STATE_SYSTEM)])
                    let nice = Double(now[Int(CPU_STATE_NICE)] &- previous[Int(CPU_STATE_NICE)])
                    let idle = Double(now[Int(CPU_STATE_IDLE)] &- previous[Int(CPU_STATE_IDLE)])
                    let busy = user + system + nice
                    let all = busy + idle
                    perCore.append(all > 0 ? busy / all * 100 : 0)
                    totalBusy += busy
                    totalAll += all
                }
            }
            previousTicks = current
        }

        let now = Date.now
        let memory = readMemory()
        if now.timeIntervalSince(lastGPURead) >= 4 {
            cachedGPU = readGPUUtilization()
            lastGPURead = now
        }
        if now.timeIntervalSince(lastBatteryRead) >= 5 {
            cachedBattery = readBattery()
            lastBatteryRead = now
        }
        if now.timeIntervalSince(lastDiskRead) >= 60 {
            cachedDisk = readDisk()
            lastDiskRead = now
        }
        let network = readNetworkRates()
        return SystemUsage(
            cpuTotalPercent: totalAll > 0 ? totalBusy / totalAll * 100 : 0,
            perCorePercent: perCore,
            memoryUsedBytes: memory.used,
            memoryTotalBytes: ProcessInfo.processInfo.physicalMemory,
            swapUsedBytes: readSwapUsed(),
            gpuPercent: cachedGPU,
            loadAverage: readLoadAverage(),
            uptime: ProcessInfo.processInfo.systemUptime,
            thermalStateRaw: ProcessInfo.processInfo.thermalState.rawValue,
            batteryPercent: cachedBattery?.percent,
            batteryCharging: cachedBattery?.isCharging,
            batteryFlowState: cachedBattery?.flowState ?? .unknown,
            batteryOnExternalPower: cachedBattery?.onExternalPower,
            batterySampledAt: cachedBattery?.sampledAt,
            batteryMinutesRemaining: cachedBattery?.minutesRemaining,
            batteryWatts: cachedBattery?.watts,
            batterySignedWatts: cachedBattery.flatMap { BatteryTelemetryRules.signedWatts($0.watts, state: $0.flowState) },
            batteryHealthPercent: cachedBattery?.healthPercent,
            batteryCycleCount: cachedBattery?.cycleCount,
            batteryAdapterWatts: cachedBattery?.adapterWatts,
            batteryTempC: cachedBattery?.temperatureCelsius,
            batteryCurrentMA: cachedBattery?.currentMilliamps,
            batteryVoltageMV: cachedBattery?.voltageMillivolts,
            diskUsedBytes: cachedDisk.used,
            diskTotalBytes: cachedDisk.total,
            networkReceivedKBps: network?.receivedKBps,
            networkSentKBps: network?.sentKBps
        )
    }

    /// Percentage, state and remaining time come from IOPowerSources; cycles,
    /// capacity and temperature from the battery's own registry entry. Nil on a
    /// Mac without a battery.
    private func readBattery() -> BatteryReading? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
              let description = sources.lazy
                  .compactMap({ IOPSGetPowerSourceDescription(blob, $0)?.takeUnretainedValue() as? [String: Any] })
                  .first(where: { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType }),
              let capacity = description[kIOPSCurrentCapacityKey] as? Int,
              let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { return nil }

        let isCharging = description[kIOPSIsChargingKey] as? Bool ?? false
        let onExternalPower: Bool? = switch description[kIOPSPowerSourceStateKey] as? String {
        case kIOPSACPowerValue: true
        case kIOPSBatteryPowerValue: false
        default: nil
        }
        let flowState = BatteryTelemetryRules.flowState(charging: isCharging, onExternalPower: onExternalPower)
        let battery = RegistryEntry.first(of: "AppleSmartBattery")

        func number(_ value: Any?) -> Double? { (value as? NSNumber)?.doubleValue }
        // Drawn current can arrive as an unsigned 64-bit pattern of a negative number.
        func signed(_ value: Any?) -> Double? { (value as? NSNumber).map { Double($0.int64Value) } }
        let current = number(description["Current"]) ?? signed(battery?["Amperage"]) ?? signed(battery?["InstantAmperage"])
        let voltage = number(battery?["Voltage"]) ?? number(battery?["AppleRawBatteryVoltage"]) ?? number(description["Voltage"])
        var watts: Double?
        if let current, let voltage, voltage > 0 { watts = abs(current) * voltage / 1_000_000 }
        let adapter = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any]

        return BatteryReading(
            percent: Double(capacity) / Double(maximum) * 100,
            isCharging: isCharging,
            flowState: flowState,
            onExternalPower: onExternalPower,
            sampledAt: .now,
            minutesRemaining: BatteryTelemetryRules.remainingMinutes(
                state: flowState,
                timeToFull: description[kIOPSTimeToFullChargeKey] as? Int,
                timeToEmpty: description[kIOPSTimeToEmptyKey] as? Int
            ),
            watts: watts,
            // Health needs a real capacity. The charge percentage never stands in for it.
            healthPercent: BatteryTelemetryRules.healthPercent(
                nominalCapacity: battery?["NominalChargeCapacity"] as? Int,
                designCapacity: BatteryTelemetryRules.designCapacity(
                    topLevel: battery?["DesignCapacity"] as? Int,
                    nestedBatteryData: (battery?["BatteryData"] as? [String: Any])?["DesignCapacity"] as? Int
                )
            ),
            cycleCount: BatteryTelemetryRules.measuredCycleCount(battery?["CycleCount"] as? Int),
            adapterWatts: number(adapter?["Watts"]),
            // Tenths of a kelvin: 3077 is 34.55 °C.
            temperatureCelsius: number(battery?["Temperature"]).map { $0 / 10 - 273.15 },
            currentMilliamps: current,
            voltageMillivolts: voltage
        )
    }

    /// Byte counters summed over non-loopback link-layer interfaces; rates are
    /// deltas against the previous sample. Counter resets simply yield nil.
    private func readNetworkRates() -> (receivedKBps: Double, sentKBps: Double)? {
        guard let totals = readNetworkTotals() else { return nil }
        let now = Date.now
        defer { previousNetworkTotals = (totals.received, totals.sent, now) }
        guard let previous = previousNetworkTotals,
              totals.received >= previous.received,
              totals.sent >= previous.sent else { return nil }
        let elapsed = now.timeIntervalSince(previous.at)
        guard elapsed > 0.2 else { return nil }
        return (
            Double(totals.received - previous.received) / elapsed / 1_024,
            Double(totals.sent - previous.sent) / elapsed / 1_024
        )
    }

    private func readNetworkTotals() -> (received: UInt64, sent: UInt64)? {
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0 else { return nil }
        defer { freeifaddrs(addresses) }
        var received: UInt64 = 0
        var sent: UInt64 = 0
        var seen = Set<String>()
        var cursor = addresses
        while let entry = cursor {
            let interface = entry.pointee
            if let name = String(validatingUTF8: interface.ifa_name),
               NetworkInterfaceFilter.isPhysical(name),
               seen.insert(name).inserted {
                if let counters = Self.interfaceCounters64(named: name) {
                    received &+= counters.received
                    sent &+= counters.sent
                }
            }
            cursor = interface.ifa_next
        }
        return (received, sent)
    }

    /// 64-bit interface counters. `if_data` from `getifaddrs` is 32-bit and
    /// wraps; IFMIB_IFDATA reports the wider `if_data64` values.
    private static func interfaceCounters64(named name: String) -> (received: UInt64, sent: UInt64)? {
        let index = if_nametoindex(name)
        guard index != 0 else { return nil }
        var mib: [Int32] = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, Int32(index), IFDATA_GENERAL]
        var data = ifmibdata()
        var length = MemoryLayout<ifmibdata>.stride
        let result = mib.withUnsafeMutableBufferPointer { pointer in
            sysctl(pointer.baseAddress, 6, &data, &length, nil, 0)
        }
        guard result == 0 else { return nil }
        return (data.ifmd_data.ifi_ibytes, data.ifmd_data.ifi_obytes)
    }

    private func readDisk() -> (used: UInt64, total: UInt64) {
        let url = URL(fileURLWithPath: "/")
        guard let values = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]),
              let total = values.volumeTotalCapacity,
              let available = values.volumeAvailableCapacityForImportantUsage,
              total > 0 else { return (0, 0) }
        let totalBytes = UInt64(total)
        let availableBytes = UInt64(max(available, 0))
        return (totalBytes > availableBytes ? totalBytes - availableBytes : 0, totalBytes)
    }

    private func readCPUTicks() -> [[UInt32]]? {
        var processorCount: natural_t = 0
        var infoArray: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(
            host,
            PROCESSOR_CPU_LOAD_INFO,
            &processorCount,
            &infoArray,
            &infoCount
        ) == KERN_SUCCESS, let infoArray else { return nil }
        defer {
            vm_deallocate(
                mach_task_self_,
                vm_address_t(UInt(bitPattern: infoArray)),
                vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride)
            )
        }

        let states = Int(CPU_STATE_MAX)
        return (0..<Int(processorCount)).map { cpu in
            (0..<states).map { state in UInt32(bitPattern: infoArray[cpu * states + state]) }
        }
    }

    private func readMemory() -> (used: UInt64, free: UInt64) {
        var statistics = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &statistics) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return (0, 0) }
        let pageSize = UInt64(vm_kernel_page_size)
        // Activity Monitor "Memory Used": app (internal − purgeable) + wired + compressed.
        let used = MemoryUsage.usedBytes(
            internalPages: UInt64(statistics.internal_page_count),
            purgeablePages: UInt64(statistics.purgeable_count),
            wiredPages: UInt64(statistics.wire_count),
            compressorPages: UInt64(statistics.compressor_page_count),
            pageSize: pageSize
        )
        let free = UInt64(statistics.free_count) * pageSize
        return (used, free)
    }

    private func readSwapUsed() -> UInt64 {
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.stride
        guard sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 else { return 0 }
        return swap.xsu_used
    }

    private func readLoadAverage() -> Double {
        var loads = [Double](repeating: 0, count: 3)
        return getloadavg(&loads, 3) >= 1 ? loads[0] : 0
    }

    /// Apple GPUs report utilization through the IOAccelerator registry entry.
    /// Absent or unreadable statistics simply yield nil ("—" in the UI).
    private func readGPUUtilization() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOAccelerator"),
            &iterator
        ) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }

        while true {
            let entry = IOIteratorNext(iterator)
            guard entry != 0 else { return nil }
            defer { IOObjectRelease(entry) }

            var propertiesRef: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(entry, &propertiesRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let properties = propertiesRef?.takeRetainedValue() as? [String: Any],
                  let statistics = properties["PerformanceStatistics"] as? [String: Any] else { continue }
            let value = (statistics["Device Utilization %"] as? NSNumber)
                ?? (statistics["GPU Activity(%)"] as? NSNumber)
            if let value { return min(max(value.doubleValue, 0), 100) }
        }
    }
}
