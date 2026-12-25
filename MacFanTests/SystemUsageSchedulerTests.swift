import XCTest
@testable import MacFan

final class SystemUsageSchedulerTests: XCTestCase {
    func testVisibleSurfacesShareOneFreshSample() async {
        let sampler = CountingUsageSampler()
        let scheduler = SystemUsageScheduler(sampler: sampler, reuseInterval: 1.5)

        let first = await scheduler.primedSample()
        let second = await scheduler.sample()
        let third = await scheduler.primedSample()

        XCTAssertEqual(first.cpuTotalPercent, 12)
        XCTAssertEqual(second.cpuTotalPercent, 12)
        XCTAssertEqual(third.cpuTotalPercent, 12)
        let counts = await sampler.counts()
        XCTAssertEqual(counts.primes, 1)
        XCTAssertEqual(counts.samples, 0)
    }

    func testExpiredSampleIsReadAgain() async {
        let sampler = CountingUsageSampler()
        let scheduler = SystemUsageScheduler(sampler: sampler, reuseInterval: 0)

        _ = await scheduler.sample()
        _ = await scheduler.sample()

        let counts = await sampler.counts()
        XCTAssertEqual(counts.samples, 2)
    }

    func testPrimeDoesNotReuseALongGapSample() async throws {
        let sampler = CountingUsageSampler()
        let scheduler = SystemUsageScheduler(sampler: sampler, reuseInterval: 0.05, shortDeltaLimit: 0.05)

        _ = await scheduler.primedSample()
        try await Task.sleep(for: .milliseconds(80))
        _ = await scheduler.sample()
        _ = await scheduler.primedSample()

        let counts = await sampler.counts()
        XCTAssertEqual(counts.primes, 2)
        XCTAssertEqual(counts.samples, 1)
    }

    func testTwoSecondPollStaysReusableForANewSurface() async throws {
        let sampler = CountingUsageSampler()
        let scheduler = SystemUsageScheduler(sampler: sampler, reuseInterval: 1.5, shortDeltaLimit: 3)

        _ = await scheduler.primedSample()
        try await Task.sleep(for: .milliseconds(1_600))
        _ = await scheduler.sample()
        _ = await scheduler.primedSample()

        let counts = await sampler.counts()
        XCTAssertEqual(counts.primes, 1)
        XCTAssertEqual(counts.samples, 1)
    }

    func testCancelledPrimeStillLeavesAReusableSample() async {
        let sampler = CountingUsageSampler()
        let scheduler = SystemUsageScheduler(sampler: sampler, reuseInterval: 1.5, shortDeltaLimit: 3)
        let started = expectation(description: "prime started")
        await sampler.setPrimeDelay(.milliseconds(200), started: started)

        let prime = Task { await scheduler.primedSample() }
        await fulfillment(of: [started], timeout: 1)
        prime.cancel()
        _ = await prime.value
        _ = await scheduler.sample()

        let counts = await sampler.counts()
        XCTAssertEqual(counts.primes, 1)
        XCTAssertEqual(counts.samples, 0)
    }

    func testConcurrentReadsShareOneSample() async {
        let sampler = CountingUsageSampler()
        let scheduler = SystemUsageScheduler(sampler: sampler, reuseInterval: 1.5)

        async let first = scheduler.sample()
        async let second = scheduler.sample()
        let values = await (first, second)

        XCTAssertEqual(values.0.cpuTotalPercent, values.1.cpuTotalPercent)
        let counts = await sampler.counts()
        XCTAssertEqual(counts.samples, 1)
    }
}

private actor CountingUsageSampler: SystemUsageSampling {
    private var samples = 0
    private var primes = 0
    private var primeDelay: Duration?
    private var primeStarted: XCTestExpectation?

    func setPrimeDelay(_ delay: Duration, started: XCTestExpectation) {
        primeDelay = delay
        primeStarted = started
    }

    func sample() async -> SystemUsage {
        samples += 1
        return Self.usage(cpu: Double(10 + samples))
    }

    func primedSample() async -> SystemUsage {
        primes += 1
        primeStarted?.fulfill()
        if let primeDelay {
            try? await Task.sleep(for: primeDelay)
        }
        return Self.usage(cpu: 12)
    }

    func counts() -> (samples: Int, primes: Int) {
        (samples, primes)
    }

    private static func usage(cpu: Double) -> SystemUsage {
        SystemUsage(
            cpuTotalPercent: cpu,
            perCorePercent: [cpu],
            memoryUsedBytes: 1,
            memoryTotalBytes: 2,
            swapUsedBytes: 0,
            gpuPercent: nil,
            loadAverage: 0,
            uptime: 1
        )
    }
}
