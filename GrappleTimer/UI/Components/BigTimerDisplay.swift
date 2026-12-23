import SwiftUI

/// Shared colours and shapes. One accent (coral, from the app icon) plus one colour per phase.
enum Theme {
    static let coral = Color(red: 1.00, green: 0.37, blue: 0.24)
    static let work = Color(red: 0.24, green: 0.86, blue: 0.52)
    static let rest = Color(red: 0.33, green: 0.67, blue: 1.00)
    static let ready = Color(red: 1.00, green: 0.76, blue: 0.28)

    static let cardRadius: CGFloat = 22

    static func color(for phase: Phase, closing: Bool = false) -> Color {
        switch phase {
        case .work:
            return closing ? coral : work
        case .rest:
            return rest
        case .starting:
            return ready
        case .done, .idle:
            return .white
        }
    }
}

extension View {
    /// Rounded surface used for every group of controls on the home screen.
    func card() -> some View {
        self
            .padding(18)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )
    }
}

/// The countdown digits. Scales to fill whatever frame it is given.
struct BigTimerDisplay: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 400, weight: .bold, design: .rounded))
            .monospacedDigit()
            .minimumScaleFactor(0.02)
            .lineLimit(1)
            .foregroundStyle(color)
            .contentTransition(.numericText(countsDown: true))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityLabel("Time remaining")
            .accessibilityValue(text)
    }
}

struct ProgressRing: View {
    let progress: Double
    let color: Color
    let lineWidth: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.16), lineWidth: lineWidth)

            Circle()
                .trim(from: 0, to: CGFloat(min(max(progress, 0), 1)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.1), value: progress)
        }
        .animation(.easeInOut(duration: 0.3), value: color)
        .accessibilityHidden(true)
    }
}

/// One pip per round: filled when finished, highlighted when in progress.
struct RoundPips: View {
    let current: Int
    let total: Int
    /// True once the current round's work is over (resting, or the session is done).
    let currentIsComplete: Bool
    let color: Color

    var body: some View {
        HStack(spacing: total > 12 ? 3 : 5) {
            ForEach(1...max(total, 1), id: \.self) { round in
                Capsule()
                    .fill(fill(for: round))
                    .frame(maxWidth: 28)
                    .frame(height: 5)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: current)
        .animation(.easeInOut(duration: 0.3), value: currentIsComplete)
        .accessibilityHidden(true)
    }

    private func fill(for round: Int) -> Color {
        if round < current || (round == current && currentIsComplete) {
            return .white.opacity(0.85)
        }
        if round == current {
            return color
        }
        return .white.opacity(0.16)
    }
}
