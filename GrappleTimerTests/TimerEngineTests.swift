import XCTest
@testable import GrappleTimer

final class TimerEngineTests: XCTestCase {

    private func config(
        round: TimeInterval = 300,
        rest: TimeInterval = 60,
        rounds: Int = 5,
        clapper: TimeInterval = 10,
        delay: TimeInterval = 0
    ) -> TimerConfiguration {
        TimerConfiguration(roundDuration: round, restDuration: rest, rounds: rounds, clapperTime: clapper, startDelay: delay)
    }

    private func session(_ configuration: TimerConfiguration, start: Date = Date(timeIntervalSinceReferenceDate: 0)) -> TimerSession {
        TimerSession(configuration: configuration, startTime: start)
    }

    private func at(_ seconds: TimeInterval) -> Date {
        Date(timeIntervalSinceReferenceDate: seconds)
    }

    // MARK: - Engine

    @MainActor
    func testInitialState() {
        let engine = TimerEngine()
        XCTAssertEqual(engine.phase, .idle)
        XCTAssertNil(engine.session)
        XCTAssertEqual(engine.timeRemaining, 0)
        XCTAssertFalse(engine.isPaused)
    }

    @MainActor
    func testStartEntersFirstRoundAndReportsFullTime() {
        let engine = TimerEngine()
        var phases: [Phase] = []
        engine.onPhaseChange = { _, new in phases.append(new) }

        engine.start(configuration: config(round: 5, rest: 3, rounds: 2, clapper: 1))

        XCTAssertEqual(engine.phase, .work(round: 1, totalRounds: 2))
        XCTAssertEqual(phases, [.work(round: 1, totalRounds: 2)])
        XCTAssertEqual(engine.timeRemaining, 5, accuracy: 0.1)
        engine.stop()
    }

    @MainActor
    func testStartWithDelayEntersCountdown() {
        let engine = TimerEngine()
        engine.start(configuration: config(delay: 5))
        XCTAssertEqual(engine.phase, .starting(countdown: 5))
        engine.stop()
    }

    @MainActor
    func testPauseAndResume() {
        let engine = TimerEngine()
        engine.start(configuration: config(round: 10, rest: 5, rounds: 1, clapper: 2))

        engine.pause()
        XCTAssertTrue(engine.isPaused)
        XCTAssertNotNil(engine.session?.pausedAt)

        engine.resume()
        XCTAssertFalse(engine.isPaused)
        XCTAssertNil(engine.session?.pausedAt)
        engine.stop()
    }

    @MainActor
    func testInvalidConfigurationDoesNotStart() {
        let engine = TimerEngine()
        let invalid = config(round: 10, rest: 5, rounds: 1, clapper: 15)

        XCTAssertFalse(invalid.isValid)
        engine.start(configuration: invalid)
        XCTAssertNil(engine.session)
        XCTAssertEqual(engine.phase, .idle)
    }

    @MainActor
    func testStopReturnsToIdleAndNotifies() {
        let engine = TimerEngine()
        engine.start(configuration: config())

        var last: Phase?
        engine.onPhaseChange = { _, new in last = new }
        engine.stop()

        XCTAssertEqual(engine.phase, .idle)
        XCTAssertNil(engine.session)
        XCTAssertEqual(last, .idle)
    }

    // MARK: - Phase arithmetic

    func testPhaseBoundaries() {
        let s = session(config(round: 300, rest: 60, rounds: 3, delay: 5))

        XCTAssertEqual(s.currentPhase(at: at(0)), .starting(countdown: 5))
        XCTAssertEqual(s.currentPhase(at: at(4.5)), .starting(countdown: 1))
        XCTAssertEqual(s.currentPhase(at: at(5)), .work(round: 1, totalRounds: 3))
        XCTAssertEqual(s.currentPhase(at: at(304.9)), .work(round: 1, totalRounds: 3))
        XCTAssertEqual(s.currentPhase(at: at(305)), .rest(round: 1, totalRounds: 3))
        XCTAssertEqual(s.currentPhase(at: at(365)), .work(round: 2, totalRounds: 3))
        XCTAssertEqual(s.currentPhase(at: at(725)), .work(round: 3, totalRounds: 3))
        XCTAssertEqual(s.currentPhase(at: at(1024.9)), .work(round: 3, totalRounds: 3))
        XCTAssertEqual(s.currentPhase(at: at(1025)), .done)
        XCTAssertEqual(s.currentPhase(at: at(99_999)), .done)
    }

    func testTotalDurationHasNoRestAfterFinalRound() {
        let s = session(config(round: 300, rest: 60, rounds: 5, delay: 3))
        XCTAssertEqual(s.totalDuration, 3 + 300 * 5 + 60 * 4)
    }

    func testTimeRemaining() {
        let s = session(config(round: 300, rest: 60, rounds: 2, delay: 5))

        XCTAssertEqual(s.timeRemaining(in: .starting(countdown: 3), at: at(2.5)), 2.5, accuracy: 0.001)
        XCTAssertEqual(s.timeRemaining(in: .work(round: 1, totalRounds: 2), at: at(5)), 300, accuracy: 0.001)
        XCTAssertEqual(s.timeRemaining(in: .rest(round: 1, totalRounds: 2), at: at(335)), 30, accuracy: 0.001)
        XCTAssertEqual(s.timeRemaining(in: .work(round: 2, totalRounds: 2), at: at(600)), 65, accuracy: 0.001)
    }

    func testZeroRestGoesStraightToNextRound() {
        let s = session(config(round: 60, rest: 0, rounds: 3, clapper: 0))

        XCTAssertEqual(s.currentPhase(at: at(59.9)), .work(round: 1, totalRounds: 3))
        XCTAssertEqual(s.currentPhase(at: at(60)), .work(round: 2, totalRounds: 3))
        XCTAssertEqual(s.currentPhase(at: at(179.9)), .work(round: 3, totalRounds: 3))
        XCTAssertEqual(s.currentPhase(at: at(180)), .done)
    }

    func testPausedSessionDoesNotAdvance() {
        var s = session(config(round: 60, rest: 30, rounds: 2))
        s.pausedAt = at(20)

        XCTAssertEqual(s.elapsedTime(at: at(500)), 20, accuracy: 0.001)
        XCTAssertEqual(s.currentPhase(at: at(500)), .work(round: 1, totalRounds: 2))

        s.accumulatedPauseTime = 100
        s.pausedAt = nil
        XCTAssertEqual(s.elapsedTime(at: at(130)), 30, accuracy: 0.001)
    }

    func testTimeIntoPhase() {
        let s = session(config(round: 300, rest: 60, rounds: 2, delay: 5))

        XCTAssertEqual(s.timeIntoPhase(.work(round: 1, totalRounds: 2), at: at(5.1)), 0.1, accuracy: 0.001)
        XCTAssertEqual(s.timeIntoPhase(.rest(round: 1, totalRounds: 2), at: at(325)), 20, accuracy: 0.001)
        XCTAssertEqual(s.timeIntoPhase(.starting(countdown: 3), at: at(2.2)), 0.2, accuracy: 0.001)
        XCTAssertEqual(s.timeIntoPhase(.done, at: at(700)), 35, accuracy: 0.001)
    }

    // MARK: - Clapper

    func testClapperFiresInASingleOneSecondWindow() {
        let s = session(config(round: 30, rest: 10, rounds: 1, clapper: 10))

        XCTAssertFalse(s.shouldTriggerClapper(at: at(19.9)))
        XCTAssertTrue(s.shouldTriggerClapper(at: at(20)))
        XCTAssertTrue(s.shouldTriggerClapper(at: at(20.9)))
        XCTAssertFalse(s.shouldTriggerClapper(at: at(21)))
        XCTAssertFalse(s.shouldTriggerClapper(at: at(25)))
    }

    func testClapperOffNeverFires() {
        let s = session(config(round: 30, rest: 10, rounds: 1, clapper: 0))

        for second in stride(from: 0.0, through: 30.0, by: 0.1) {
            XCTAssertFalse(s.shouldTriggerClapper(at: at(second)), "fired at \(second)")
        }
    }

    func testClapperDoesNotFireDuringRest() {
        let s = session(config(round: 30, rest: 30, rounds: 2, clapper: 10))
        XCTAssertFalse(s.shouldTriggerClapper(at: at(50)))
    }

    // MARK: - Cue schedule

    func testCueSchedule() {
        let s = session(config(round: 300, rest: 60, rounds: 2, clapper: 10, delay: 5))

        XCTAssertEqual(s.cues, [
            ScheduledCue(offset: 5, kind: .roundStart(round: 1)),
            ScheduledCue(offset: 295, kind: .clapper(round: 1)),
            ScheduledCue(offset: 305, kind: .roundEnd(round: 1)),
            ScheduledCue(offset: 365, kind: .roundStart(round: 2)),
            ScheduledCue(offset: 655, kind: .clapper(round: 2)),
            ScheduledCue(offset: 665, kind: .sessionEnd)
        ])
    }

    func testCueScheduleWithoutRestOrClapper() {
        let s = session(config(round: 60, rest: 0, rounds: 2, clapper: 0))

        XCTAssertEqual(s.cues, [
            ScheduledCue(offset: 0, kind: .roundStart(round: 1)),
            ScheduledCue(offset: 60, kind: .roundStart(round: 2)),
            ScheduledCue(offset: 120, kind: .sessionEnd)
        ])
    }

    func testLargestSessionFitsNotificationBudget() {
        let s = session(config(round: 3600, rest: 900, rounds: 50, clapper: 60))
        XCTAssertEqual(s.cues.count, 50 * 3)
        XCTAssertEqual(s.cues.map(\.offset), s.cues.map(\.offset).sorted())
    }

    // MARK: - Validation

    func testSanitizedClampsHostileInput() {
        let hostile = TimerConfiguration(
            roundDuration: .infinity,
            restDuration: -50,
            rounds: 999_999_999,
            clapperTime: 1_000,
            startDelay: .nan
        ).sanitized()

        XCTAssertTrue(hostile.isValid)
        XCTAssertEqual(hostile.rounds, 50)
        XCTAssertEqual(hostile.restDuration, 0)
        XCTAssertEqual(hostile.startDelay, 0)
        XCTAssertLessThan(hostile.clapperTime, hostile.roundDuration)
    }

    func testSanitizedSwitchesOffClapperThatDoesNotFit() {
        let c = config(round: 10, rest: 5, rounds: 1, clapper: 15).sanitized()
        XCTAssertEqual(c.clapperTime, 0)
        XCTAssertTrue(c.isValid)
    }

    func testSanitizedLeavesValidConfigurationAlone() {
        let c = config(round: 300, rest: 60, rounds: 10, clapper: 10, delay: 5)
        XCTAssertEqual(c.sanitized(), c)
    }

    func testZeroRestIsValid() {
        XCTAssertTrue(config(rest: 0).isValid)
    }

    // MARK: - Formatting

    func testClockRoundsUpToWholeSeconds() {
        XCTAssertEqual(TimeFormat.clock(300), "5:00")
        XCTAssertEqual(TimeFormat.clock(299.9), "5:00")
        XCTAssertEqual(TimeFormat.clock(299.0), "4:59")
        XCTAssertEqual(TimeFormat.clock(125), "2:05")
        XCTAssertEqual(TimeFormat.clock(0.1), "0:01")
        XCTAssertEqual(TimeFormat.clock(0), "0:00")
        XCTAssertEqual(TimeFormat.clock(-3), "0:00")
    }

    func testClockWithTenths() {
        XCTAssertEqual(TimeFormat.clock(59.9, tenths: true), "0:59.9")
        XCTAssertEqual(TimeFormat.clock(0.1, tenths: true), "0:00.1")
        XCTAssertEqual(TimeFormat.clock(60, tenths: true), "1:00.0")
        XCTAssertEqual(TimeFormat.clock(125.5, tenths: true), "2:06")
    }

    func testPresetNames() {
        XCTAssertEqual(TimerPreset.name(for: config(round: 300, rest: 60, rounds: 10)), "10×5:00/1:00")
        XCTAssertEqual(TimerPreset.name(for: config(round: 90, rest: 0, rounds: 6)), "6×1:30")
    }

    // MARK: - Settings

    func testSettingsMigrateFromOldStartDelayToggle() throws {
        let on = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"keepScreenAwake":false,"showTenths":true,"enableStartDelay":true}"#.utf8))
        XCTAssertEqual(on.startDelaySeconds, 3)
        XCTAssertFalse(on.keepScreenAwake)
        XCTAssertTrue(on.showTenths)

        let off = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"enableStartDelay":false}"#.utf8))
        XCTAssertEqual(off.startDelaySeconds, 5)

        let roundTrip = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(on))
        XCTAssertEqual(roundTrip, on)
    }

    func testPlaylistLinkValidation() {
        var settings = AppSettings()
        XCTAssertNil(settings.customPlaylistURL)
        XCTAssertFalse(settings.hasInvalidPlaylistLink)

        settings.playlistLink = "  https://open.spotify.com/playlist/abc  "
        XCTAssertEqual(settings.customPlaylistURL?.host, "open.spotify.com")

        settings.playlistLink = "spotify:playlist:abc"
        XCTAssertNotNil(settings.customPlaylistURL)

        for bad in ["http://example.com", "javascript:alert(1)", "tel:999", "file:///etc/passwd", "not a link"] {
            settings.playlistLink = bad
            XCTAssertNil(settings.customPlaylistURL, bad)
            XCTAssertTrue(settings.hasInvalidPlaylistLink, bad)
        }
    }
}
