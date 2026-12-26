import Foundation

enum HistoryRange: String, CaseIterable, Identifiable, Sendable {
    case hour
    case sixHours
    case day
    case week
    case month

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hour: LocalizedCopy.text("1H")
        case .sixHours: LocalizedCopy.text("6H")
        case .day: LocalizedCopy.text("24H")
        case .week: LocalizedCopy.text("7D")
        case .month: LocalizedCopy.text("30D")
        }
    }

    var interval: TimeInterval {
        switch self {
        case .hour: 60 * 60
        case .sixHours: 6 * 60 * 60
        case .day: 24 * 60 * 60
        case .week: 7 * 24 * 60 * 60
        case .month: 30 * 24 * 60 * 60
        }
    }

    /// Width of one chart bucket for this range. Also drives the gap threshold
    /// charts use to avoid drawing lines across missing periods (e.g. sleep).
    var displayBucketSeconds: Int {
        switch self {
        case .hour: 30
        case .sixHours: 120
        case .day: 300
        case .week: 3_600
        case .month: 7_200
        }
    }

    var gapThreshold: TimeInterval { TimeInterval(displayBucketSeconds * 3) }
}
