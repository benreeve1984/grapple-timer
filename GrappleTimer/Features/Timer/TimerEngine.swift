import Foundation
import Combine

enum Phase: Equatable {
    case idle
    case starting(countdown: Int)
    case work(round: Int, totalRounds: Int)
    case rest(round: Int, totalRounds: Int)
    case done

    var displayName: String {
        switch self {
        case .idle: return "READY"
        case .starting: return "GET READY"
        case .work: return "WORK"
        case .rest: return "REST"
        case .done: return "DONE"
        }
    }

    var isActive: Bool {
        switch self {
        case .work, .rest, .starting:
            return true
        default:
            return false
        }
    }
}

struct TimerConfiguration: Codable, Equatable {
    var roundDuration: TimeInterval
    var restDuration: TimeInterval
    var rounds: Int
    var clapperTime: TimeInterval
    var startDelay: TimeInterval

    /// Hard limits. Anything arriving from outside the app (deep links, Shortcuts) is clamped to these.
    enum Limits {
        static let roundDuration: ClosedRange<TimeInterval> = 5...3600
        static let restDuration: ClosedRange<TimeInterval> = 0...900
        static let rounds: ClosedRange<Int> = 1...50
        static let clapperTime: ClosedRange<TimeInterval> = 0...60
        static let startDelay: ClosedRange<TimeInterval> = 0...30
    }

    static let `default` = TimerConfiguration(
        roundDuration: 300,
        restDuration: 60,
        rounds: 5,
        clapperTime: 10,
        startDelay: 0
    )

    var isValid: Bool {
        Limits.roundDuration.contains(roundDuration) &&
        Limits.restDuration.contains(restDuration) &&
        Limits.rounds.contains(rounds) &&
        Limits.clapperTime.contains(clapperTime) &&
        clapperTime < roundDuration &&
        Limits.startDelay.contains(startDelay)
    }

    /// Returns a copy forced inside `Limits`. A clapper that would not fit in the round is switched off.
    func sanitized() -> TimerConfiguration {
        func clamp<T: Comparable>(_ value: T, _ range: ClosedRange<T>) -> T {
            min(max(value, range.lowerBound), range.upperBound)
        }
        func finite(_ value: TimeInterval, or fallback: TimeInterval) -> TimeInterval {
            value.isFinite ? value.rounded() : fallback
        }

        let round = clamp(finite(roundDuration, or: 300), Limits.roundDuration)
        var clapper = clamp(finite(clapperTime, or: 0), Limits.clapperTime)
        if clapper >= round { clapper = 0 }

        return TimerConfiguration(
            roundDuration: round,
            restDuration: clamp(finite(restDuration, or: 60), Limits.restDuration),
            rounds: clamp(rounds, Limits.rounds),
            clapperTime: clapper,
            startDelay: clamp(finite(startDelay, or: 0), Limits.startDelay)
        )
    }

    /// Work plus rest, excluding the get-ready countdown.
    var trainingDuration: TimeInterval {
        roundDuration * Double(rounds) + restDuration * Double(max(rounds - 1, 0))
    }

    /// True when two configurations describe the same rounds, ignoring the get-ready countdown.
    func matchesRounds(of other: TimerConfiguration) -> Bool {
        roundDuration == other.roundDuration &&
        restDuration == other.restDuration &&
        rounds == other.rounds &&
        clapperTime == other.clapperTime
    }
}

/// A sound that should happen at a fixed offset from the start of a session.
struct ScheduledCue: Equatable {
    enum Kind: Equatable {
        case roundStart(round: Int)
        case clapper(round: Int)
        case roundEnd(round: Int)
        case sessionEnd
    }

    /// Seconds of session time (pauses excluded) at which the cue is due.
    let offset: TimeInterval
    let kind: Kind
}

struct TimerSession: Equatable {
    let configuration: TimerConfiguration
    let startTime: Date
    var pausedAt: Date?
    var accumulatedPauseTime: TimeInterval = 0

    var totalDuration: TimeInterval {
        configuration.startDelay + configuration.trainingDuration
    }

    private var cycleDuration: TimeInterval {
        configuration.roundDuration + configuration.restDuration
    }

    func elapsedTime(at date: Date = Date()) -> TimeInterval {
        let reference = pausedAt ?? date
        return startTime.distance(to: reference) - accumulatedPauseTime
    }

    func currentPhase(at date: Date = Date()) -> Phase {
        let elapsed = elapsedTime(at: date)

        if elapsed < 0 {
            return .idle
        }

        if elapsed < configuration.startDelay {
            let remaining = Int(ceil(configuration.startDelay - elapsed))
            return .starting(countdown: max(remaining, 1))
        }

        let training = elapsed - configuration.startDelay
        if training >= configuration.trainingDuration {
            return .done
        }

        let total = configuration.rounds
        let index = min(Int(training / cycleDuration), total - 1)
        let intoCycle = training - Double(index) * cycleDuration

        if intoCycle < configuration.roundDuration || index == total - 1 {
            return .work(round: index + 1, totalRounds: total)
        }
        return .rest(round: index + 1, totalRounds: total)
    }

    func timeRemaining(in phase: Phase, at date: Date = Date()) -> TimeInterval {
        let elapsed = elapsedTime(at: date)
        let training = elapsed - configuration.startDelay

        switch phase {
        case .starting:
            return max(0, configuration.startDelay - elapsed)

        case .work(let round, _):
            let workEnd = Double(round - 1) * cycleDuration + configuration.roundDuration
            return max(0, workEnd - training)

        case .rest(let round, _):
            let restEnd = Double(round) * cycleDuration
            return max(0, restEnd - training)

        default:
            return 0
        }
    }

    /// How long the given phase has been running. Used to avoid playing a cue for a phase
    /// that actually began while the app was suspended.
    func timeIntoPhase(_ phase: Phase, at date: Date = Date()) -> TimeInterval {
        let elapsed = elapsedTime(at: date)
        let training = elapsed - configuration.startDelay

        switch phase {
        case .starting(let countdown):
            return max(0, elapsed - (configuration.startDelay - Double(countdown)))
        case .work(let round, _):
            return training - Double(round - 1) * cycleDuration
        case .rest(let round, _):
            return training - (Double(round - 1) * cycleDuration + configuration.roundDuration)
        case .done:
            return training - configuration.trainingDuration
        case .idle:
            return 0
        }
    }

    /// True during the one-second window that starts when `clapperTime` seconds remain in a round.
    func shouldTriggerClapper(at date: Date = Date()) -> Bool {
        guard configuration.clapperTime > 0 else { return false }
        let phase = currentPhase(at: date)
        guard case .work = phase else { return false }
        let remaining = timeRemaining(in: phase, at: date)
        return remaining <= configuration.clapperTime && remaining > configuration.clapperTime - 1
    }

    /// Every audible cue in the session, in order. With zero rest the end-of-round horn is
    /// dropped in favour of the next round's bell, matching what the running timer plays.
    var cues: [ScheduledCue] {
        var result: [ScheduledCue] = []
        let total = configuration.rounds

        for round in 1...max(total, 1) {
            let roundStart = configuration.startDelay + Double(round - 1) * cycleDuration
            let roundEnd = roundStart + configuration.roundDuration

            result.append(ScheduledCue(offset: roundStart, kind: .roundStart(round: round)))

            if configuration.clapperTime > 0 {
                result.append(ScheduledCue(offset: roundEnd - configuration.clapperTime, kind: .clapper(round: round)))
            }

            if round == total {
                result.append(ScheduledCue(offset: roundEnd, kind: .sessionEnd))
            } else if configuration.restDuration > 0 {
                result.append(ScheduledCue(offset: roundEnd, kind: .roundEnd(round: round)))
            }
        }

        return result
    }

    func nextPhase(after phase: Phase) -> Phase? {
        switch phase {
        case .idle:
            return configuration.startDelay > 0 ? .starting(countdown: Int(configuration.startDelay)) : .work(round: 1, totalRounds: configuration.rounds)
        case .starting:
            return .work(round: 1, totalRounds: configuration.rounds)
        case .work(let round, let total):
            if round < total {
                return .rest(round: round, totalRounds: total)
            } else {
                return .done
            }
        case .rest(let round, let total):
            if round < total {
                return .work(round: round + 1, totalRounds: total)
            } else {
                return .done
            }
        case .done:
            return nil
        }
    }
}

@MainActor
final class TimerEngine: ObservableObject {
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var session: TimerSession?
    @Published private(set) var timeRemaining: TimeInterval = 0
    @Published private(set) var isPaused: Bool = false

    private var timer: Timer?
    private var clapperFiredRounds = Set<Int>()

    var onPhaseChange: ((Phase, Phase) -> Void)?
    var onClapper: (() -> Void)?

    func start(configuration: TimerConfiguration) {
        guard configuration.isValid else { return }

        stop()

        let newSession = TimerSession(configuration: configuration, startTime: Date())
        session = newSession
        clapperFiredRounds.removeAll()
        isPaused = false

        let now = Date()
        let newPhase = newSession.currentPhase(at: now)
        timeRemaining = newSession.timeRemaining(in: newPhase, at: now)
        if newPhase != phase {
            let oldPhase = phase
            phase = newPhase
            onPhaseChange?(oldPhase, newPhase)
        }

        startTimer()
    }

    func pause() {
        guard var currentSession = session, !isPaused, phase.isActive else { return }

        currentSession.pausedAt = Date()
        session = currentSession
        isPaused = true
        stopTimer()
    }

    func resume() {
        guard var currentSession = session, isPaused else { return }

        let pauseDuration = currentSession.pausedAt?.distance(to: Date()) ?? 0
        currentSession.accumulatedPauseTime += pauseDuration
        currentSession.pausedAt = nil
        session = currentSession
        isPaused = false

        startTimer()
    }

    func stop() {
        stopTimer()
        let oldPhase = phase
        phase = .idle
        session = nil
        timeRemaining = 0
        isPaused = false
        clapperFiredRounds.removeAll()

        if oldPhase != .idle {
            onPhaseChange?(oldPhase, .idle)
        }
    }

    /// Recomputes state from the wall clock straight away, e.g. after returning from the background.
    func refresh() {
        tick()
    }

    private func startTimer() {
        stopTimer()

        let newTimer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        guard let currentSession = session, !isPaused else { return }

        let now = Date()
        let newPhase = currentSession.currentPhase(at: now)
        timeRemaining = currentSession.timeRemaining(in: newPhase, at: now)

        if newPhase != phase {
            let oldPhase = phase
            phase = newPhase
            onPhaseChange?(oldPhase, newPhase)

            if newPhase == .done {
                // Stop ticking but stay on .done so the UI can show it.
                stopTimer()
                return
            }
        }

        if case .work(let round, _) = newPhase,
           !clapperFiredRounds.contains(round),
           currentSession.shouldTriggerClapper(at: now) {
            clapperFiredRounds.insert(round)
            onClapper?()
        }
    }
}

enum TimeFormat {
    /// Countdown clock. Whole seconds are rounded up so a 5:00 round starts on "5:00" and
    /// "0:00" only appears at the moment the round ends.
    static func clock(_ time: TimeInterval, tenths: Bool = false) -> String {
        let clamped = max(0, time)

        if tenths && clamped <= 60 {
            let totalTenths = Int((clamped * 10 + 0.001).rounded(.down))
            let seconds = totalTenths / 10
            return String(format: "%d:%02d.%d", seconds / 60, seconds % 60, totalTenths % 10)
        }

        let seconds = Int(ceil(clamped - 0.0001))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    /// A fixed length such as a round or rest setting: "5:00".
    static func duration(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    /// Rough total for a summary line: "29 min" or "45 sec".
    static func approximate(_ seconds: TimeInterval) -> String {
        if seconds < 60 {
            return "\(Int(seconds)) sec"
        }
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 {
            return "\(minutes) min"
        }
        let remainder = minutes % 60
        return remainder == 0 ? "\(minutes / 60) hr" : "\(minutes / 60) hr \(remainder) min"
    }
}
