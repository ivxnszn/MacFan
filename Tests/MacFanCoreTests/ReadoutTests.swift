import XCTest
@testable import MacFanCore

final class ReadoutTests: XCTestCase {
    private let english = Locale(identifier: "en_US")
    private let french = Locale(identifier: "fr_FR")

    func testDecimalsFollowTheChosenLanguage() {
        XCTAssertEqual(Readout.decimal(4.56, locale: english), "4.6")
        XCTAssertEqual(Readout.decimal(4.56, locale: french), "4,6")
        XCTAssertEqual(Readout.watts(12.34, locale: french), "12,3\u{00A0}W")
    }

    func testAChangeKeepsItsSignOnlyWhenItIsVisible() {
        XCTAssertEqual(Readout.signed(1.26, locale: english), "+1.3")
        XCTAssertEqual(Readout.signed(-1.26, locale: english), "−1.3")
        XCTAssertEqual(Readout.signed(-0.04, locale: english), "0.0")
    }

    func testRatesNeverMixKilobytesWithAMegabyteUnit() {
        XCTAssertEqual(Readout.rate(kilobytesPerSecond: 240, locale: english), .init(value: "240", unit: "KB/s"))
        XCTAssertEqual(Readout.rate(kilobytesPerSecond: 1_536, locale: english), .init(value: "1.5", unit: "MB/s"))
        XCTAssertEqual(Readout.rate(kilobytesPerSecond: -3, locale: english).value, "0")
    }

    func testBytesPickTheUnitThatStaysReadable() {
        XCTAssertEqual(Readout.bytes(512 * 1_048_576, locale: english).text, "512\u{00A0}MB")
        XCTAssertEqual(Readout.bytes(18 * 1_073_741_824, locale: english).text, "18.0\u{00A0}GB")
        XCTAssertEqual(Readout.bytes(1_536 * 1_073_741_824, locale: english).text, "1.50\u{00A0}TB")
    }

    /// The Finder counts in thousands. Two capacities for one disk look like a bug.
    func testStorageMatchesTheFinder() {
        XCTAssertEqual(Readout.storage(994_000_000_000, locale: english), .init(value: "994", unit: "GB"))
        XCTAssertEqual(Readout.storage(2_000_000_000_000, locale: french), .init(value: "2,00", unit: "TB"))
    }

    func testDurationsKeepTwoUnitsAtMost() {
        XCTAssertEqual(Readout.duration(45), "45 s")
        XCTAssertEqual(Readout.duration(600), "10 min")
        XCTAssertEqual(Readout.duration(160), "2 min")
        XCTAssertEqual(Readout.duration(160, showsSeconds: true), "2 min 40 s")
        XCTAssertEqual(Readout.duration(2 * 3_600 + 120), "2 h 2 min")
        XCTAssertEqual(Readout.duration(3 * 3_600), "3 h")
        XCTAssertEqual(Readout.duration(26 * 3_600), "1 d 2 h")
        XCTAssertEqual(Readout.duration(-5), "0 s")
        XCTAssertEqual(Readout.duration(.infinity), "0 s")
    }

    /// Every clock in the app goes through this one function, so an axis and the
    /// sentence next to it cannot disagree about "4:30" and "04:30".
    func testClockKeepsTwoDigitHoursInFrench() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 4, minute: 30)))
        XCTAssertEqual(Readout.time(date, locale: french), "04:30")
        XCTAssertTrue(Readout.time(date, locale: english).hasPrefix("4:30"))
        XCTAssertTrue(Readout.time(date, showsDay: true, locale: french).hasSuffix("04:30"))
        XCTAssertTrue(Readout.time(date, showsDay: true, locale: french).contains("9"))
    }

    func testRateAxisEndsOnARoundNumberAboveThePeak() {
        XCTAssertEqual(ChartScale.rateCeiling(peakKilobytesPerSecond: 0), 10)
        XCTAssertEqual(ChartScale.rateCeiling(peakKilobytesPerSecond: 278), 500)
        XCTAssertEqual(ChartScale.rateCeiling(peakKilobytesPerSecond: 900), 1_024)
        XCTAssertEqual(ChartScale.rateCeiling(peakKilobytesPerSecond: 1_300), 2 * 1_024)
        XCTAssertEqual(ChartScale.rateCeiling(peakKilobytesPerSecond: .nan), 10)
        for peak in stride(from: 11.0, through: 90_000, by: 37) {
            let ceiling = ChartScale.rateCeiling(peakKilobytesPerSecond: peak)
            XCTAssertGreaterThanOrEqual(ceiling, peak)
            XCTAssertLessThanOrEqual(ceiling, peak * 2.6)
        }
    }
}
