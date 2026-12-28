import AppKit
import SwiftUI

/// The pixel fonts and their grids. A font pixel is only sharp when it is a
/// whole half-point, so every size snaps to the nearest one that is.
enum PixelFace: String, CaseIterable {
    /// Sturdy and coarse: titles and medium figures.
    case jersey10 = "Jersey10-Regular"
    /// The same letters on a finer grid, for large figures.
    case jersey25 = "Jersey25-Regular"
    /// Thin and technical: the figures of Paper and Lines.
    case geist = "GeistPixel-Square"

    /// What stands for a missing reading, as on any thermometer. One long dash
    /// fills up at the size of the temperature and looks like a fault.
    static let missing = "--"

    /// The empty side before a figure, as a share of the size. It was measured in
    /// the font files.
    func bearing(of figure: Character) -> CGFloat {
        switch self {
        case .jersey10: 0
        case .jersey25: 60 / 1_230
        case .geist: "07-".contains(figure) ? 0.038 : 0.076
        }
    }

    /// Units of the em, and of one pixel, the ascent, the descent and the capitals.
    private var metrics: (em: CGFloat, pixel: CGFloat, ascent: CGFloat, descent: CGFloat, capitals: CGFloat) {
        switch self {
        case .jersey10: (1_400, 75, 1_125, 375, 750)
        case .jersey25: (1_230, 30, 988, 242, 750)
        case .geist: (1_000, 38, 1_005, 295, 722)
        }
    }

    /// The nearest size whose pixels are whole half-points.
    func snapped(_ size: CGFloat) -> CGFloat {
        let step = metrics.em / metrics.pixel / 2
        return max(1, (size / step).rounded()) * step
    }

    func font(_ size: CGFloat) -> Font { .custom(rawValue, fixedSize: snapped(size)) }

    func roomAbove(_ size: CGFloat) -> CGFloat { snapped(size) * (metrics.ascent - metrics.capitals) / metrics.em }
    func roomBelow(_ size: CGFloat) -> CGFloat { snapped(size) * metrics.descent / metrics.em }
}

extension View {
    /// Cuts the line box down to the capitals, so a figure sits where the layout
    /// puts it and not where the margins of its font do.
    func trimmedToCapitals(_ face: PixelFace, _ size: CGFloat) -> some View {
        padding(.top, -face.roomAbove(size)).padding(.bottom, -face.roomBelow(size))
    }
}

extension FanMode {
    var uiTitle: String {
        switch self {
        case .system: LocalizedCopy.text("Auto")
        case .smartBoost: LocalizedCopy.text("Smart")
        case .max: LocalizedCopy.text("Max")
        case .expert: LocalizedCopy.text("Manual")
        }
    }
}

extension ControlCapability {
    var pixelIcon: PixelIcon {
        switch self {
        case .ready: .check
        case .firmwareLimited: .info
        case .monitoring: .more
        case .externalController: .warning
        case .helperUnavailable: .lock
        }
    }
}

/// Subtle trackpad tick on press — the physical half of the press spring.
/// Force Touch trackpads render it; others simply ignore it.
enum MacFanHaptics {
    static func tick() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .drawCompleted)
    }

    /// Deeper thunk for a completed state change — a mode actually engaging,
    /// control passing preflight. The moment of arrival, not the request.
    static func success() {
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .drawCompleted)
    }
}
