import SwiftUI

/// A labelled value with minus / plus buttons.
struct ControlRow: View {
    let label: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    let step: Int
    let display: (Int) -> String

    var body: some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.body)

            Spacer(minLength: 8)

            stepButton(systemName: "minus", enabled: value > range.lowerBound) {
                value = max(range.lowerBound, value - step)
            }
            .accessibilityLabel("Decrease \(label)")

            Text(display(value))
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .frame(minWidth: 64)
                .contentTransition(.numericText())
                .animation(.snappy(duration: 0.2), value: value)

            stepButton(systemName: "plus", enabled: value < range.upperBound) {
                value = min(range.upperBound, value + step)
            }
            .accessibilityLabel("Increase \(label)")
        }
        .accessibilityElement(children: .contain)
        .accessibilityValue(display(value))
    }

    private func stepButton(systemName: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 15, weight: .bold))
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color(.tertiarySystemFill)))
                .foregroundStyle(enabled ? Color.primary : Color.secondary.opacity(0.4))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .sensoryFeedback(.selection, trigger: value)
    }
}

/// Minutes and seconds wheels under a caption.
struct DurationPicker: View {
    let label: String
    @Binding var minutes: Int
    @Binding var seconds: Int
    let minuteRange: ClosedRange<Int>

    var body: some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.caption.weight(.semibold))
                .tracking(1.2)
                .foregroundStyle(.secondary)

            HStack(spacing: 0) {
                Picker("\(label) minutes", selection: $minutes) {
                    ForEach(Array(minuteRange), id: \.self) { minute in
                        Text("\(minute)").tag(minute)
                    }
                }
                .pickerStyle(.wheel)
                .frame(width: 58, height: 116)
                .clipped()

                Text(":")
                    .font(.system(.title2, design: .rounded).weight(.semibold))
                    .foregroundStyle(.secondary)

                Picker("\(label) seconds", selection: $seconds) {
                    ForEach(0...59, id: \.self) { second in
                        Text(String(format: "%02d", second)).tag(second)
                    }
                }
                .pickerStyle(.wheel)
                .frame(width: 58, height: 116)
                .clipped()
            }
            .font(.system(.title3, design: .rounded))
        }
        .frame(maxWidth: .infinity)
    }
}

struct PresetChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(
                    Capsule().fill(isSelected ? Color.accentColor : Color(.secondarySystemGroupedBackground))
                )
                .foregroundStyle(isSelected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A stop button that only fires after being held, so a stray touch cannot end a session.
struct HoldToStopButton: View {
    let size: CGFloat
    let action: () -> Void

    static let holdDuration: TimeInterval = 1.0

    @State private var isPressing = false
    @State private var completions = 0

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(isPressing ? 0.22 : 0.12))

            Circle()
                .trim(from: 0, to: isPressing ? 1 : 0)
                .stroke(Theme.coral, style: StrokeStyle(lineWidth: max(3, size * 0.06), lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(isPressing ? .linear(duration: Self.holdDuration) : .easeOut(duration: 0.2), value: isPressing)

            Image(systemName: "stop.fill")
                .font(.system(size: size * 0.3, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .onLongPressGesture(minimumDuration: Self.holdDuration, maximumDistance: 80) {
            completions += 1
            action()
        } onPressingChanged: { pressing in
            isPressing = pressing
        }
        .sensoryFeedback(.impact(weight: .heavy), trigger: completions)
        .accessibilityElement()
        .accessibilityLabel("End session")
        .accessibilityHint("Press and hold for one second")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }
}
