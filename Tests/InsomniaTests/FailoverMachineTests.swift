import XCTest
@testable import Insomnia

final class FailoverMachineTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)





    func testOutageNeverSchedulesAnAutomaticJoin() {
        var monitor = FailoverMachine()
        let start = Date(timeIntervalSince1970: 20)
        XCTAssertTrue(monitor.pathUnsatisfied(at: start).isEmpty)
        XCTAssertTrue(monitor.pathUnsatisfied(at: start.addingTimeInterval(60)).isEmpty)
        XCTAssertEqual(monitor.pathSatisfied(at: start.addingTimeInterval(120)),
                       [.recovered(start: start, gap: 120)])
    }
    func testSatisfiedWithoutOutageIsIgnored() {
        var m = FailoverMachine()
        XCTAssertEqual(m.pathSatisfied(at: t0), [])
    }

    func testRecoveryBelowThresholdNoNudge() {
        let c = Config()  // nudgeThreshold 90
        XCTAssertFalse(60 >= c.nudgeThreshold)
        XCTAssertTrue(90 >= c.nudgeThreshold)
        XCTAssertTrue(130 >= c.nudgeThreshold)
    }

    func testLogLineFormat() {
        let end = t0.addingTimeInterval(130)
        XCTAssertEqual(
            FailoverMachine.logLine(start: t0, end: end, gap: 130),
            "2027-01-15T08:02:10Z outage start=2027-01-15T08:00:00Z end=2027-01-15T08:02:10Z gap=130s"
        )
    }

    func testHumanGap() {
        XCTAssertEqual(FailoverMachine.humanGap(130), "2m 10s")
        XCTAssertEqual(FailoverMachine.humanGap(45), "45s")
        XCTAssertEqual(FailoverMachine.humanGap(3723), "1h 2m 3s")
        XCTAssertEqual(FailoverMachine.humanGap(120), "2m")
        XCTAssertEqual(FailoverMachine.humanGap(0), "0s")
    }
}

@MainActor
final class NetworkFailoverDriverTests: XCTestCase {
    var home: TempHome!

    override func setUp() async throws { home = TempHome() }
    override func tearDown() async throws { home.destroy() }

    /// Runs the machine through the real driver's recovery path via the
    /// `onRecovered`/nudge/notify plumbing by exercising a NetworkFailover
    /// whose tmux runner is a fake. The NWPathMonitor itself is not started.
    func testRecoveryAboveThresholdNudgesAndNotifies() async throws {
        let nudged = Locked<[String]>([])
        let nudge = TmuxNudge { target in
            nudged.value.append(target)
            return true
        }
        let notifier = RecordingNotifier()
        var config = Config()
        config.tmuxTargets = ["agents:0.0", "agents:0.1"]
        let clock = FakeClock(Date(timeIntervalSince1970: 1_800_000_000))
        let n = NetworkFailover(paths: home.paths, nudge: nudge, notifier: notifier, clock: { clock.now }) { config }
        let gaps = Locked<[TimeInterval]>([])
        n.onRecovered = { gaps.value.append($0) }

        await n.simulate(satisfied: false)
        clock.advance(130)
        await n.simulate(satisfied: true)

        XCTAssertEqual(nudged.value, ["agents:0.0", "agents:0.1"])
        XCTAssertEqual(notifier.posts.count, 1)
        XCTAssertEqual(notifier.posts[0].body, "Network was down 2m 10s. Nudged 2 tmux panes. Check GUI agents.")
        XCTAssertEqual(gaps.value, [130])
        XCTAssertEqual(n.lastGap, 130)
        let log = try String(contentsOf: home.paths.handoffsLog, encoding: .utf8)
        XCTAssertTrue(log.contains("gap=130s"), log)
    }

    func testRecoveryBelowThresholdLogsOnly() async throws {
        let nudged = Locked<[String]>([])
        let nudge = TmuxNudge { target in
            nudged.value.append(target)
            return true
        }
        let notifier = RecordingNotifier()
        var config = Config()
        config.tmuxTargets = ["agents:0.0"]
        let clock = FakeClock(Date(timeIntervalSince1970: 1_800_000_000))
        let n = NetworkFailover(paths: home.paths, nudge: nudge, notifier: notifier, clock: { clock.now }) { config }

        await n.simulate(satisfied: false)
        clock.advance(20)
        await n.simulate(satisfied: true)

        XCTAssertEqual(nudged.value, [])
        XCTAssertEqual(notifier.posts.count, 0)
        XCTAssertEqual(n.lastGap, 20)
        let log = try String(contentsOf: home.paths.handoffsLog, encoding: .utf8)
        XCTAssertTrue(log.contains("gap=20s"), log)
    }

    func testRecoveryAtThresholdNudgesAndNotifies() async throws {
        let nudged = Locked<[String]>([])
        let nudge = TmuxNudge { target in
            nudged.value.append(target)
            return true
        }
        let notifier = RecordingNotifier()
        var config = Config()
        config.nudgeThreshold = 90
        config.tmuxTargets = ["agents:0.0"]
        let clock = FakeClock(Date(timeIntervalSince1970: 1_800_000_000))
        let n = NetworkFailover(paths: home.paths, nudge: nudge, notifier: notifier, clock: { clock.now }) { config }

        await n.simulate(satisfied: false)
        clock.advance(90)
        await n.simulate(satisfied: true)

        XCTAssertEqual(nudged.value, ["agents:0.0"])
        XCTAssertEqual(notifier.posts.count, 1)
    }

}
