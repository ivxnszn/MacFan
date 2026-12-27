import Foundation

/// The last ten minutes of load, in memory only. One column is fifteen seconds
/// and keeps the highest value it saw.
struct VitalsTrail: Equatable, Sendable {
    struct Vitals: Equatable, Sendable {
        var cpu: Double
        var gpu: Double?
        var memory: Double
        var watts: Double?
    }

    static let count = 40
    static let step: TimeInterval = 15

    private(set) var columns: [Vitals?] = []
    private var newest = 0

    mutating func record(_ vitals: Vitals, at date: Date) {
        let slot = Int(date.timeIntervalSince1970 / Self.step)
        guard let last = columns.last, slot >= newest else {
            columns = [vitals]
            newest = slot
            return
        }
        let missed = slot - newest
        if missed == 0 {
            columns[columns.count - 1] = last.map { $0.peak(with: vitals) } ?? vitals
        } else {
            // A reading that came a moment late is no hole. Sleep is one.
            let filler = missed == 2 ? last : nil
            columns += [Vitals?](repeating: filler, count: min(missed - 1, Self.count)) + [vitals]
            columns.removeFirst(max(0, columns.count - Self.count))
        }
        newest = slot
    }

    /// One value from the oldest column to the newest, always `count` long.
    func series(_ value: (Vitals) -> Double?) -> [Double?] {
        [Double?](repeating: nil, count: Self.count - columns.count) + columns.map { $0.flatMap(value) }
    }
}

private extension VitalsTrail.Vitals {
    func peak(with other: Self) -> Self {
        func higher(_ a: Double?, _ b: Double?) -> Double? { [a, b].compactMap(\.self).max() }
        return Self(
            cpu: max(cpu, other.cpu), gpu: higher(gpu, other.gpu),
            memory: max(memory, other.memory), watts: higher(watts, other.watts)
        )
    }
}
