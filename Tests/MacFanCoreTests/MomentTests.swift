import XCTest
@testable import MacFanCore

final class MomentTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_040)

    private func group(_ name: String, _ watts: Double?) -> ProjectEnergyGroup {
        .init(project: name, topProcess: "\(name)-tool", watts: watts, processCount: 1, unmeasuredCount: 0)
    }

    func testAMinuteKeepsThePeakAndTheMeanLoad() throws {
        var recorder = MomentRecorder()
        for (offset, celsius, cpu) in [(0.0, 60.0, 20.0), (15, 84, 60), (30, 71, 40)] {
            XCTAssertNil(recorder.observe(
                celsius: celsius, fanRPM: 2_000, vitals: .init(cpu: cpu, gpu: nil, memory: 50, watts: 20),
                projects: [group("app", 9), group("idle", 0.01), group("db", nil)], at: start.addingTimeInterval(offset)
            ))
        }
        let moment = try XCTUnwrap(recorder.observe(celsius: 50, fanRPM: nil, vitals: nil, projects: [], at: start.addingTimeInterval(60)))
        XCTAssertEqual(moment.celsius, 84, "a column of a chart is a maximum, so its minute is too")
        XCTAssertEqual(moment.cpuPercent ?? 0, 40, accuracy: 0.001)
        XCTAssertNil(moment.gpuPercent, "what was not measured stays unknown")
        XCTAssertEqual(moment.projects, [.init(name: "app", process: "app-tool", watts: 9)])
        XCTAssertEqual(moment.at.timeIntervalSince1970.truncatingRemainder(dividingBy: 60), 0)
    }

    func testAProjectSeenOnceDoesNotCountForTheWholeMinute() throws {
        var recorder = MomentRecorder()
        _ = recorder.observe(celsius: 60, fanRPM: nil, vitals: nil, projects: [group("app", 10)], at: start)
        _ = recorder.observe(celsius: 60, fanRPM: nil, vitals: nil, projects: [], at: start.addingTimeInterval(20))
        let moment = try XCTUnwrap(recorder.observe(celsius: 60, fanRPM: nil, vitals: nil, projects: [], at: start.addingTimeInterval(120)))
        XCTAssertEqual(moment.projects.first?.watts ?? 0, 5, accuracy: 0.001)
    }

    func testTheMapHasOneRowPerDayAndKeepsHoles() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Paris"))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 15, minute: 12)))
        let map = HeatMap(readings: [
            .init(at: now, value: 70), .init(at: now.addingTimeInterval(-60), value: 88),
            .init(at: now.addingTimeInterval(-86_400), value: 55), .init(at: now.addingTimeInterval(-90 * 86_400), value: 99)
        ], now: now, calendar: calendar)
        XCTAssertEqual(map.days.count, 30)
        XCTAssertEqual(map.recordedDays, 2)
        XCTAssertEqual(map.days[29].peak, 88)
        XCTAssertEqual(map.days[29].celsius[15 * 12 + 2], 88, "two readings in five minutes keep the higher one")
        XCTAssertNil(map.days[29].celsius[0])
        XCTAssertEqual(map.date(row: 29, column: 15 * 12 + 2, calendar: calendar), calendar.date(bySettingHour: 15, minute: 10, second: 0, of: now))
    }

    func testTheStepsOfHeatDifferInBrightness() {
        for style in AppStyle.allCases {
            let ink = HeatInk.of(style, mood: .cool), ground = StyleTests.luminance(style.palette(.cool).ground)
            let steps = [ink.empty, ink.cool, ink.working].map { abs(StyleTests.luminance($0) - ground) }
            XCTAssertEqual(steps, steps.sorted(), "\(style): warmer must stand out more")
            XCTAssertEqual(Set([ink.empty, ink.cool, ink.working, ink.hot, ink.critical]).count, 5, "\(style)")
        }
    }

    func testHeatBuildsAndSlowdownsShareOneList() {
        func sample(_ minute: Double, _ celsius: Double) -> TelemetrySample {
            TelemetrySample(
                timestamp: start.addingTimeInterval(minute * 60), hottestCelsius: celsius, cpuCelsius: celsius, gpuCelsius: nil,
                averageActualRPM: nil, averageFirmwareTargetRPM: nil, averageMacFanTargetRPM: nil, mode: .system, capability: .ready
            )
        }
        func build(_ peak: Double) -> BuildReplay {
            BuildReplay(startedAt: start.addingTimeInterval(120), endedAt: start.addingTimeInterval(300), processNames: ["swiftc"], peakCelsius: peak, energyNanojoules: nil, slowedSeconds: 0)
        }
        let slow = ThrottleEpisode(startedAt: start.addingTimeInterval(240), endedAt: start.addingTimeInterval(270), peakStateRaw: 2)
        let samples = [sample(0, 60), sample(2, 84), sample(3, 91), sample(4, 80.5), sample(5, 86), sample(6, 70), sample(40, 85), sample(41, 60)]
        let events = ThermalEvents.make(
            samples: samples, builds: [build(70)], slowdowns: [slow], from: start, to: start.addingTimeInterval(3_600), longestGap: 300
        )
        let heat = events.filter { $0.kind == .heat }
        XCTAssertEqual(heat.map(\.peak), [85, 91], "a dip of a degree or two does not end a spell")
        XCTAssertEqual(heat.last?.peakAt, start.addingTimeInterval(180))
        XCTAssertEqual(events.count, 4)
        XCTAssertEqual(events.map(\.start), events.map(\.start).sorted(by: >))
        XCTAssertEqual(Set(events.map(\.id)).count, 4)

        let told = ThermalEvents.make(samples: samples, builds: [build(91)], slowdowns: [], from: start, to: start.addingTimeInterval(3_600), longestGap: 300)
        XCTAssertEqual(told.map(\.peak), [85, 91], "the heat of a build is told once, by the build")
        XCTAssertEqual(told.last?.kind, .build(build(91)))
    }

    func testBuildsFromAnEarlierSessionComeBackOnce() {
        var rules = BuildReplayRules()
        let kept = BuildReplay(startedAt: start, endedAt: start.addingTimeInterval(30), processNames: ["ld"], peakCelsius: nil, energyNanojoules: nil, slowedSeconds: 0)
        rules.restore([kept])
        rules.restore([kept])
        XCTAssertEqual(rules.visibleBuilds, [kept])
        for offset in stride(from: 100.0, through: 120, by: 5) {
            rules.observe(
                samples: [.init(pid: 1, name: "swiftc", energyNanojoules: 5, projectRoot: "/code/app", measured: true)],
                cpuCelsius: 80, slowedSeconds: 0, at: start.addingTimeInterval(offset)
            )
        }
        XCTAssertEqual(rules.visibleBuilds.last?.project, "app")
    }
}
