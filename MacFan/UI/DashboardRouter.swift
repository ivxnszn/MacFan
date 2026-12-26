import Observation

@MainActor
@Observable
final class DashboardRouter {
    var selectedTab: DashboardTab = .now
    /// The live counters outlive the page that shows them.
    let systemSession = SystemUsageViewModel()
}

enum DashboardTab: String, CaseIterable, Identifiable {
    case now = "Now"
    case history = "History"
    case machine = "Machine"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .now: "square.grid.2x2"
        case .history: "chart.xyaxis.line"
        case .machine: "laptopcomputer"
        }
    }

    var title: String {
        switch self {
        case .now: LocalizedCopy.text("Now")
        case .history: LocalizedCopy.text("History")
        case .machine: LocalizedCopy.text("Machine")
        }
    }

    var subtitle: String {
        switch self {
        case .now: ""
        case .history: LocalizedCopy.text("Derived from your recorded history")
        case .machine: LocalizedCopy.text("Sensors, host usage, and battery")
        }
    }
}
