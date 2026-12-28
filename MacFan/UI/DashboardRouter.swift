import Foundation
import Observation

/// Where the window stands: its page, what is open above the dock, and the
/// moment the pointer is on. The pages only read it.
@MainActor
@Observable
final class DashboardRouter {
    var selectedTab: DashboardTab = .now {
        didSet {
            guard selectedTab != oldValue else { return }
            // A past day belongs to History. Elsewhere it would pass for now.
            panorama.closeDay()
            panel = nil
        }
    }
    /// The settings of a mode, above the dock.
    var panel: DockPanel?
    var isPaletteOpen = false
    /// A sensor chosen in the palette, for the page that shows it.
    var sensorKey: String?
    let panorama = PanoramaModel()
    /// The live counters outlive the page that shows them.
    let systemSession = SystemUsageViewModel()

    /// Closes what is on top, one layer for each press of Escape.
    func goBack() {
        if isPaletteOpen {
            isPaletteOpen = false
        } else if panel != nil {
            panel = nil
        } else if selectedTab == .history, panorama.day != nil {
            panorama.closeDay()
        } else if panorama.isPinned {
            panorama.release()
        } else if selectedTab != .now {
            selectedTab = .now
        }
    }
}

enum DockPanel: Equatable { case smart, manual }

enum DashboardTab: String, CaseIterable, Identifiable {
    case now = "Now"
    case history = "History"
    case projects = "Projects"
    case mac = "Mac"

    var id: String { rawValue }
    var title: String { self == .mac ? "Mac" : LocalizedCopy.text(rawValue) }
}

/// The moment under the pointer, and what History shows. Only the views that
/// print the moment read `cursor`, so moving the pointer redraws a few words
/// and never the picture.
@MainActor
@Observable
final class PanoramaModel {
    struct Cursor: Equatable {
        var date: Date
        /// The time its reading stands for: its column, or a whole bucket.
        var span: Range<Date>
        var celsius: Double
        /// Speed of the fans, from 0 to 1.
        var fans: Double?
    }

    private(set) var cursor: Cursor?
    /// Counts the moments that were asked for, so the same one can be asked twice.
    private(set) var asked = 0
    /// Clicked, so it stays when the pointer leaves.
    private(set) var isPinned = false
    /// Who worked then, once the store has answered.
    private(set) var moment: Moment?
    /// A build or a slowdown under the pointer. The picture veils the rest.
    var highlight: ClosedRange<Date>?
    /// A past day opened from the map of the month.
    private(set) var day: Date?
    private(set) var dayTrail: PanoramaTrail?

    func hover(_ column: Int?, in trail: PanoramaTrail) {
        guard !isPinned else { return }
        move(to: column, in: trail)
    }

    /// A click keeps the moment. Another one lets it go.
    func pin(_ column: Int?, in trail: PanoramaTrail) {
        if isPinned {
            isPinned = false
            move(to: column, in: trail)
        } else {
            move(to: column, in: trail)
            isPinned = cursor != nil
        }
    }

    /// Keeps a dated event. Its own reading says it better than its column, and
    /// a recent one may share the last column with now.
    func pin(_ date: Date, celsius: Double? = nil, in trail: PanoramaTrail) {
        guard let column = trail.column(at: date).flatMap({ trail.recorded(near: $0) }), let shown = celsius ?? trail.celsius[column] else { return }
        moment = nil
        cursor = Cursor(date: date, span: trail.span(of: column), celsius: shown, fans: trail.fan(at: column))
        asked += 1
        isPinned = true
    }

    func step(_ direction: Int, in trail: PanoramaTrail) {
        // Without a cursor one stands on now, which is the last column.
        let from = cursor.flatMap { trail.column(at: $0.date) } ?? (trail.isLive ? trail.count - 1 : trail.count)
        guard let next = trail.step(from: from, by: direction) else {
            if direction > 0, trail.isLive { release() }
            return
        }
        move(to: next, in: trail)
        isPinned = cursor != nil
    }

    func release() {
        isPinned = false
        cursor = nil
        moment = nil
    }

    func show(_ moment: Moment?) { if self.moment != moment { self.moment = moment } }

    /// Opens a day on its hottest moment, which is what one looks for.
    func open(_ day: Date, trail: PanoramaTrail) {
        release()
        self.day = day
        dayTrail = trail
        if let peak = trail.peak { pin(trail.date(at: peak.column), in: trail) }
    }

    func closeDay() {
        release()
        day = nil
        dayTrail = nil
    }

    private func move(to column: Int?, in trail: PanoramaTrail) {
        // The last column is now, and now has a page of its own.
        guard let column, let found = trail.recorded(near: column), !(trail.isLive && found >= trail.count - 1),
              let celsius = trail.celsius[found] else {
            if cursor != nil { (cursor, moment) = (nil, nil) }
            return
        }
        let next = Cursor(date: trail.date(at: found), span: trail.span(of: found), celsius: celsius, fans: trail.fan(at: found))
        guard next != cursor else { return }
        let was = cursor.map { PixelMood.current(cpuCelsius: $0.celsius, thermalPressure: false) }
        if let was, was != PixelMood.current(cpuCelsius: celsius, thermalPressure: false) { MacFanHaptics.tick() }
        cursor = next
        asked += 1
    }
}
