import SwiftUI
import UIKit

/// Owns the single timer for the whole app. The home screen, Siri / Shortcuts and deep
/// links all start sessions through here, so they share one engine, one set of audio cues
/// and one way out.
@MainActor
final class AppCoordinator: ObservableObject {
    static let shared = AppCoordinator()

    let timerEngine = TimerEngine()

    @Published var showingSession = false

    private let configStore = ConfigStore.shared
    private let audioCue = AudioCue.shared
    private let notificationScheduler = NotificationScheduler.shared

    /// A cue is only played if its phase began this recently. Older means the phase really
    /// started while the app was suspended, and a notification already covered it.
    private static let cueFreshness: TimeInterval = 1.5

    private var isInForeground = true
    private var finishTask: Task<Void, Never>?

    private init() {
        timerEngine.onPhaseChange = { [weak self] _, newPhase in
            self?.handlePhaseChange(to: newPhase)
        }

        timerEngine.onClapper = { [weak self] in
            guard let self, self.isInForeground else { return }
            self.audioCue.playClapper()
        }
    }

    // MARK: - Session control

    func startSession(_ configuration: TimerConfiguration) {
        var configuration = configuration
        configuration.startDelay = TimeInterval(configStore.settings.startDelaySeconds)
        configuration = configuration.sanitized()

        finishTask?.cancel()
        configStore.currentConfiguration = configuration
        audioCue.prepareForSession()
        UIApplication.shared.isIdleTimerDisabled = configStore.settings.keepScreenAwake

        timerEngine.start(configuration: configuration)
        showingSession = true

        Task {
            await notificationScheduler.requestAuthorizationIfNeeded()
        }
    }

    func pauseSession() {
        timerEngine.pause()
    }

    func resumeSession() {
        timerEngine.resume()
    }

    func endSession() {
        finishTask?.cancel()
        finishTask = nil

        timerEngine.stop()
        audioCue.stopAll()
        notificationScheduler.clear()
        UIApplication.shared.isIdleTimerDisabled = false
        showingSession = false
    }

    // MARK: - App lifecycle

    func scenePhaseChanged(to scenePhase: ScenePhase) {
        switch scenePhase {
        case .active:
            isInForeground = true
            notificationScheduler.clear()
            timerEngine.refresh()

        case .background:
            isInForeground = false
            if let session = timerEngine.session, timerEngine.phase.isActive, !timerEngine.isPaused {
                Task {
                    await notificationScheduler.scheduleRemainingCues(for: session)
                }
            }

        default:
            break
        }
    }

    // MARK: - Deep links

    /// `grappletimer://start-timer?round=300&rest=60&rounds=5&clapper=10`
    /// Values are clamped to `TimerConfiguration.Limits`. Ignored while a session is running
    /// so that a stray link cannot wipe out a round in progress.
    func handleURL(_ url: URL) {
        guard url.scheme == "grappletimer", url.host == "start-timer" else { return }
        guard !timerEngine.phase.isActive, !showingSession else { return }

        var configuration = configStore.currentConfiguration
        let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []

        for item in queryItems {
            guard let raw = item.value, let value = Double(raw), value.isFinite else { continue }

            switch item.name {
            case "round":
                configuration.roundDuration = value
            case "rest":
                configuration.restDuration = value
            case "rounds":
                configuration.rounds = Int(max(-1_000, min(1_000, value)))
            case "clapper":
                configuration.clapperTime = value
            default:
                break
            }
        }

        startSession(configuration.sanitized())
    }

    // MARK: - Cues

    private func handlePhaseChange(to newPhase: Phase) {
        guard let session = timerEngine.session else { return }

        let isFresh = session.timeIntoPhase(newPhase) < Self.cueFreshness
        let shouldPlay = isInForeground && isFresh

        switch newPhase {
        case .starting(let countdown):
            if shouldPlay && countdown <= 3 {
                audioCue.playCountdownTick()
            }

        case .work:
            if shouldPlay { audioCue.playBell() }

        case .rest:
            if shouldPlay { audioCue.playHorn() }

        case .done:
            if shouldPlay { audioCue.playHorn() }
            finishTask?.cancel()
            finishTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                guard !Task.isCancelled else { return }
                self?.endSession()
            }

        case .idle:
            break
        }
    }
}
