import SwiftUI

struct SessionView: View {
    @ObservedObject var timerEngine: TimerEngine
    @EnvironmentObject private var appCoordinator: AppCoordinator
    @ObservedObject private var configStore = ConfigStore.shared
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var isLandscape: Bool {
        verticalSizeClass == .compact
    }

    // MARK: - Derived state

    private var phase: Phase { timerEngine.phase }
    private var configuration: TimerConfiguration? { timerEngine.session?.configuration }

    /// True in the last `clapperTime` seconds of a round.
    private var isClosing: Bool {
        guard case .work = phase, let configuration, configuration.clapperTime > 0 else { return false }
        return timerEngine.timeRemaining <= configuration.clapperTime
    }

    private var phaseColor: Color {
        Theme.color(for: phase, closing: isClosing)
    }

    private var progress: Double {
        guard let configuration else { return 0 }

        let total: TimeInterval
        switch phase {
        case .work: total = configuration.roundDuration
        case .rest: total = configuration.restDuration
        case .starting: total = configuration.startDelay
        case .done: return 1
        case .idle: return 0
        }
        return total > 0 ? 1 - timerEngine.timeRemaining / total : 0
    }

    private var timeText: String {
        switch phase {
        case .starting(let countdown):
            return "\(countdown)"
        case .done:
            return "0:00"
        default:
            return TimeFormat.clock(timerEngine.timeRemaining, tenths: configStore.settings.showTenths)
        }
    }

    private var statusText: String {
        timerEngine.isPaused ? "PAUSED" : phase.displayName
    }

    private var detailText: String {
        switch phase {
        case .starting:
            return "Round 1 starts on the bell"
        case .work(let round, let total):
            return "Round \(round) of \(total)"
        case .rest(let round, let total):
            return "Next: Round \(round + 1) of \(total)"
        case .done:
            let rounds = configuration?.rounds ?? 0
            return rounds == 1 ? "1 round complete" : "\(rounds) rounds complete"
        case .idle:
            return ""
        }
    }

    private var pipState: (current: Int, total: Int, complete: Bool) {
        let total = configuration?.rounds ?? 1
        switch phase {
        case .work(let round, _): return (round, total, false)
        case .rest(let round, _): return (round, total, true)
        case .done: return (total, total, true)
        default: return (0, total, false)
        }
    }

    // MARK: - Body

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if isLandscape {
                landscapeLayout
            } else {
                portraitLayout
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(isLandscape)
        .persistentSystemOverlays(.hidden)
    }

    // MARK: - Portrait

    private var portraitLayout: some View {
        VStack(spacing: 0) {
            pips
                .padding(.horizontal, 28)
                .padding(.top, 20)

            Spacer(minLength: 16)

            GeometryReader { geometry in
                let side = min(geometry.size.width, geometry.size.height)

                ZStack {
                    ProgressRing(progress: progress, color: phaseColor, lineWidth: 14)

                    VStack(spacing: 6) {
                        statusLabel(size: 20)

                        BigTimerDisplay(text: timeText, color: phaseColor)
                            .frame(width: side * 0.72, height: side * 0.3)

                        Text(detailText)
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                }
                .frame(width: side, height: side)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, 28)

            Spacer(minLength: 16)

            controls(primarySize: 84, stopSize: 64, spacing: 44)
                .padding(.bottom, 12)

            Text("Hold to end")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.45))
                .padding(.bottom, 20)
                .opacity(phase == .done ? 0 : 1)
        }
    }

    // MARK: - Landscape

    private var landscapeLayout: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 16) {
                statusLabel(size: 17)

                pips

                Text(detailText)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .fixedSize()
            }
            .padding(.top, 14)

            HStack(spacing: 20) {
                BigTimerDisplay(text: timeText, color: phaseColor)

                VStack(spacing: 18) {
                    controls(primarySize: 60, stopSize: 48, spacing: 18, vertical: true)
                }
            }
            .padding(.bottom, 8)
        }
        .padding(.horizontal, 24)
    }

    // MARK: - Pieces

    private var pips: some View {
        RoundPips(
            current: pipState.current,
            total: pipState.total,
            currentIsComplete: pipState.complete,
            color: phaseColor
        )
    }

    private func statusLabel(size: CGFloat) -> some View {
        Text(statusText)
            .font(.system(size: size, weight: .heavy, design: .rounded))
            .tracking(2.5)
            .foregroundStyle(timerEngine.isPaused ? Color.white.opacity(0.7) : phaseColor)
            .fixedSize()
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func controls(primarySize: CGFloat, stopSize: CGFloat, spacing: CGFloat, vertical: Bool = false) -> some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: spacing)) : AnyLayout(HStackLayout(spacing: spacing))

        layout {
            if phase.isActive {
                Button {
                    if timerEngine.isPaused {
                        appCoordinator.resumeSession()
                    } else {
                        appCoordinator.pauseSession()
                    }
                } label: {
                    Image(systemName: timerEngine.isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: primarySize * 0.36, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: primarySize, height: primarySize)
                        .background(Circle().fill(Color.white))
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(timerEngine.isPaused ? "Resume" : "Pause")

                HoldToStopButton(size: stopSize) {
                    appCoordinator.endSession()
                }
            } else {
                Button {
                    appCoordinator.endSession()
                } label: {
                    Text("Done")
                        .font(.system(.headline, design: .rounded))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 36)
                        .frame(height: stopSize)
                        .background(Capsule().fill(Color.white))
                }
                .buttonStyle(.plain)
            }
        }
    }
}
