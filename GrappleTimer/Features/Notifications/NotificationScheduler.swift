import Foundation
import UserNotifications

/// Delivers the bell, clackers and horn as notifications while the app is in the background
/// or the phone is locked. In the foreground the app plays the sounds itself and nothing
/// is scheduled.
@MainActor
final class NotificationScheduler {
    static let shared = NotificationScheduler()

    /// iOS keeps at most 64 pending requests per app. Stay under it; anything beyond is
    /// rescheduled the next time the app is backgrounded.
    private static let maxPending = 60

    private let notificationCenter = UNUserNotificationCenter.current()

    private init() {}

    /// Asks once, the first time a session is started. Later calls are no-ops.
    func requestAuthorizationIfNeeded() async {
        let settings = await notificationCenter.notificationSettings()
        guard settings.authorizationStatus == .notDetermined else { return }

        do {
            _ = try await notificationCenter.requestAuthorization(options: [.alert, .sound])
        } catch {
            print("Failed to request notification authorization: \(error)")
        }
    }

    /// Schedules every cue that is still in the future for a running session.
    func scheduleRemainingCues(for session: TimerSession) async {
        clear()

        let settings = await notificationCenter.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            return
        }

        let elapsed = session.elapsedTime()
        let upcoming = session.cues
            .filter { $0.offset - elapsed >= 1 }
            .prefix(Self.maxPending)

        for cue in upcoming {
            let request = UNNotificationRequest(
                identifier: "cue-\(UUID().uuidString)",
                content: content(for: cue, in: session.configuration),
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: cue.offset - elapsed, repeats: false)
            )

            do {
                try await notificationCenter.add(request)
            } catch {
                print("Failed to schedule notification: \(error)")
            }
        }
    }

    func clear() {
        notificationCenter.removeAllPendingNotificationRequests()
        notificationCenter.removeAllDeliveredNotifications()
    }

    private func content(for cue: ScheduledCue, in configuration: TimerConfiguration) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.threadIdentifier = "session"
        content.interruptionLevel = .timeSensitive

        let total = configuration.rounds

        switch cue.kind {
        case .roundStart(let round):
            content.title = "Round \(round) of \(total)"
            content.body = "Go. \(TimeFormat.duration(Int(configuration.roundDuration))) on the clock."
            content.sound = sound("Bell.wav")

        case .clapper(let round):
            content.title = "\(Int(configuration.clapperTime)) seconds left"
            content.body = "Round \(round) of \(total)"
            content.sound = sound("Clackers.wav")

        case .roundEnd(let round):
            content.title = "Rest"
            content.body = "Round \(round + 1) of \(total) starts in \(TimeFormat.duration(Int(configuration.restDuration)))."
            content.sound = sound("Horn.wav")

        case .sessionEnd:
            content.title = "Session complete"
            content.body = total == 1 ? "1 round done." : "\(total) rounds done."
            content.sound = sound("Horn.wav")
        }

        return content
    }

    private func sound(_ fileName: String) -> UNNotificationSound {
        UNNotificationSound(named: UNNotificationSoundName(fileName))
    }
}
