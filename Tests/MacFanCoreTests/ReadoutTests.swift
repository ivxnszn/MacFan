import XCTest
@testable import MacFanCore

final class ReadoutTests: XCTestCase {
    private let english = Locale(identifier: "en_US")
    private let french = Locale(identifier: "fr_FR")

    func testDecimalsFollowTheChosenLanguage() {
        XCTAssertEqual(Readout.decimal(4.56, locale: english), "4.6")
        XCTAssertEqual(Readout.decimal(4.56, locale: french), "4,6")
        XCTAssertEqual(Readout.watts(12.34, locale: french), "12,3 W")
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
        XCTAssertEqual(Readout.bytes(512 * 1_048_576, locale: english).text, "512 MB")
        XCTAssertEqual(Readout.bytes(18 * 1_073_741_824, locale: english).text, "18.0 GB")
        XCTAssertEqual(Readout.bytes(1_536 * 1_073_741_824, locale: english).text, "1.50 TB")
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
