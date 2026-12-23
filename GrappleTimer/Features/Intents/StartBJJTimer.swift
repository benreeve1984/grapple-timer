import AppIntents
import SwiftUI

struct StartBJJTimer: AppIntent {
    static var title: LocalizedStringResource = "Start BJJ Timer"

    static var description = IntentDescription(
        "Start a Brazilian Jiu-Jitsu training timer with customizable rounds, rest periods, and clapper alerts"
    )

    static var openAppWhenRun: Bool = true

    @Parameter(
        title: "Round Duration",
        description: "Duration of each work round in seconds",
        default: 300,
        inclusiveRange: (5, 3600)
    )
    var roundSeconds: Int

    @Parameter(
        title: "Rest Duration",
        description: "Duration of rest between rounds in seconds",
        default: 60,
        inclusiveRange: (0, 900)
    )
    var restSeconds: Int

    @Parameter(
        title: "Number of Rounds",
        description: "Total number of rounds",
        default: 5,
        inclusiveRange: (1, 50)
    )
    var rounds: Int

    @Parameter(
        title: "Clapper Time",
        description: "Seconds before round end to play the clapper sound. Zero turns it off.",
        default: 10,
        inclusiveRange: (0, 60)
    )
    var clapperSeconds: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Start timer with \(\.$roundSeconds) second rounds, \(\.$restSeconds) second rest, \(\.$rounds) rounds, clapper at \(\.$clapperSeconds) seconds")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard clapperSeconds < roundSeconds else {
            throw IntentError.clapperTooLong
        }

        let configuration = TimerConfiguration(
            roundDuration: TimeInterval(roundSeconds),
            restDuration: TimeInterval(restSeconds),
            rounds: rounds,
            clapperTime: TimeInterval(clapperSeconds),
            startDelay: 0
        ).sanitized()

        AppCoordinator.shared.startSession(configuration)

        let roundDisplay = TimeFormat.duration(Int(configuration.roundDuration))
        let restDisplay = configuration.restDuration > 0
            ? "with \(TimeFormat.duration(Int(configuration.restDuration))) rest"
            : "with no rest"
        let roundWord = configuration.rounds == 1 ? "round" : "rounds"

        return .result(
            dialog: "Starting timer: \(configuration.rounds) \(roundWord) of \(roundDisplay) \(restDisplay)"
        )
    }
}

enum IntentError: LocalizedError {
    case clapperTooLong

    var errorDescription: String? {
        switch self {
        case .clapperTooLong:
            return "Clapper time must be shorter than the round."
        }
    }
}

struct GrappleTimerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartBJJTimer(),
            phrases: [
                "Start BJJ timer in \(.applicationName)",
                "Start grappling timer in \(.applicationName)",
                "Start Brazilian Jiu-Jitsu timer in \(.applicationName)",
                "Begin BJJ session in \(.applicationName)",
                "Start rolling timer in \(.applicationName)"
            ],
            shortTitle: "Start BJJ Timer",
            systemImageName: "timer"
        )
    }

    static var shortcutTileColor: ShortcutTileColor = .orange
}
