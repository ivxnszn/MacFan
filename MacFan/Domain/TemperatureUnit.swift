import Foundation

enum TemperatureUnit: String, CaseIterable, Identifiable, Sendable {
    case celsius
    case fahrenheit

    var id: String { rawValue }

    /// The unit chosen in Settings. Domain copy uses this so findings follow
    /// the same preference as the charts.
    static var current: TemperatureUnit {
        UserDefaults.standard.string(forKey: "macfan.temperatureUnit").flatMap(TemperatureUnit.init) ?? .celsius
    }

    var title: String {
        switch self {
        case .celsius: LocalizedCopy.text("Celsius (°C)")
        case .fahrenheit: LocalizedCopy.text("Fahrenheit (°F)")
        }
    }

    var suffix: String {
        switch self {
        case .celsius: "°C"
        case .fahrenheit: "°F"
        }
    }

    func convert(_ celsius: Double) -> Double {
        self == .celsius ? celsius : celsius * 9 / 5 + 32
    }

    /// Converts a temperature *difference*. A 10 °C swing is 18 °F, not 50 °F.
    func convertDelta(_ celsiusDelta: Double) -> Double {
        self == .celsius ? celsiusDelta : celsiusDelta * 9 / 5
    }

    /// "49°" — for compact chrome like the menu bar and gauges.
    func degrees(_ celsius: Double) -> String {
        "\(Int(convert(celsius).rounded()))°"
    }

    /// "49°C" — where the unit matters.
    func degreesWithUnit(_ celsius: Double) -> String {
        "\(Int(convert(celsius).rounded()))\(suffix)"
    }

    /// "10°C" / "18°F" for a swing, range, or other delta.
    func deltaWithUnit(_ celsiusDelta: Double) -> String {
        "\(Int(convertDelta(celsiusDelta).rounded()))\(suffix)"
    }
}
