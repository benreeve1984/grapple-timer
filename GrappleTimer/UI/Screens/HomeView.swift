import SwiftUI
import UIKit

struct HomeView: View {
    @EnvironmentObject private var appCoordinator: AppCoordinator
    @ObservedObject private var configStore = ConfigStore.shared

    @State private var showingSettings = false

    @State private var roundMinutes: Int = 5
    @State private var roundSeconds: Int = 0
    @State private var restMinutes: Int = 1
    @State private var restSeconds: Int = 0
    @State private var rounds: Int = 5
    @State private var clapperSeconds: Int = 10

    // MARK: - Derived state

    private var configuration: TimerConfiguration {
        TimerConfiguration(
            roundDuration: TimeInterval(roundMinutes * 60 + roundSeconds),
            restDuration: TimeInterval(restMinutes * 60 + restSeconds),
            rounds: rounds,
            clapperTime: TimeInterval(clapperSeconds),
            startDelay: 0
        )
    }

    /// Why the session cannot start, or nil if it can.
    private var validationMessage: String? {
        let configuration = configuration
        if configuration.roundDuration < TimerConfiguration.Limits.roundDuration.lowerBound {
            return "Rounds need to be at least 5 seconds."
        }
        if configuration.clapperTime >= configuration.roundDuration {
            return "The clapper has to be shorter than the round."
        }
        return configuration.isValid ? nil : "Check the round settings."
    }

    private var summary: String {
        let configuration = configuration
        let rest = configuration.restDuration > 0
            ? "\(TimeFormat.duration(Int(configuration.restDuration))) rest"
            : "no rest"
        return "\(rest)  ·  \(TimeFormat.approximate(configuration.trainingDuration)) total"
    }

    private var selectedPreset: TimerPreset? {
        configStore.preset(matching: configuration)
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    header
                    presetsRow
                    durationCard
                    countsCard
                    musicButton
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Grapple Timer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .safeAreaInset(edge: .bottom) {
                startBar
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView()
            }
        }
        .onAppear {
            load(configStore.currentConfiguration)
        }
        .onChange(of: configStore.currentConfiguration) { _, newValue in
            if !newValue.matchesRounds(of: configuration) {
                load(newValue)
            }
        }
    }

    // MARK: - Sections

    private var header: some View {
        VStack(spacing: 4) {
            Text("\(rounds) × \(TimeFormat.duration(Int(configuration.roundDuration)))")
                .font(.system(size: 56, weight: .bold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .contentTransition(.numericText())

            Text(summary)
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
        .padding(.bottom, 4)
        .animation(.snappy(duration: 0.25), value: configuration)
        .accessibilityElement(children: .combine)
    }

    private var presetsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                savePresetChip

                ForEach(configStore.presets) { preset in
                    PresetChip(
                        title: preset.name,
                        isSelected: selectedPreset?.id == preset.id
                    ) {
                        withAnimation(.snappy(duration: 0.25)) {
                            load(preset.configuration)
                        }
                    }
                    .contextMenu {
                        Button(role: .destructive) {
                            withAnimation { configStore.deletePreset(preset) }
                        } label: {
                            Label("Delete Preset", systemImage: "trash")
                        }
                    }
                    .accessibilityHint("Touch and hold to delete")
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.horizontal, -16)
    }

    /// Offered only while the dials show something that is not already a preset.
    @ViewBuilder
    private var savePresetChip: some View {
                if selectedPreset == nil && validationMessage == nil {
                    Button {
                        withAnimation { _ = configStore.addPreset(for: configuration) }
                    } label: {
                        Label("Save", systemImage: "plus")
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .overlay(
                                Capsule().strokeBorder(Color.accentColor.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                            )
                            .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Save current settings as a preset")
                    .transition(.scale.combined(with: .opacity))
                }
    }

    private var durationCard: some View {
        HStack(spacing: 0) {
            DurationPicker(label: "ROUND", minutes: $roundMinutes, seconds: $roundSeconds, minuteRange: 0...20)

            Divider()
                .frame(height: 96)

            DurationPicker(label: "REST", minutes: $restMinutes, seconds: $restSeconds, minuteRange: 0...10)
        }
        .card()
    }

    private var countsCard: some View {
        VStack(spacing: 14) {
            ControlRow(label: "Rounds", value: $rounds, range: 1...30, step: 1) { "\($0)" }

            Divider()

            ControlRow(label: "Clapper", value: $clapperSeconds, range: 0...30, step: 5) {
                $0 == 0 ? "Off" : "\($0)s"
            }

            Text(clapperSeconds == 0
                 ? "No warning before the end of a round."
                 : "Clackers sound \(clapperSeconds) seconds before the end of each round.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .card()
    }

    private var musicButton: some View {
        Button(action: openPlaylist) {
            HStack(spacing: 12) {
                Image(systemName: "music.note")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Color.green.opacity(0.18)))
                    .foregroundStyle(.green)

                VStack(alignment: .leading, spacing: 2) {
                    Text(configStore.settings.customPlaylistURL == nil ? "Open BJJ Playlist on Spotify" : "Open My Playlist")
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                    Text("Music dips for the bell, clackers and horn")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                Image(systemName: "arrow.up.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .card()
        }
        .buttonStyle(.plain)
    }

    private var startBar: some View {
        VStack(spacing: 8) {
            if let validationMessage {
                Text(validationMessage)
                    .font(.footnote)
                    .foregroundStyle(Theme.coral)
            }

            Button {
                appCoordinator.startSession(configuration)
            } label: {
                Label("Start", systemImage: "play.fill")
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 58)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(validationMessage == nil ? Color.accentColor : Color(.systemGray3))
                    )
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .disabled(validationMessage != nil)
            .accessibilityLabel("Start session")
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(.bar)
    }

    // MARK: - Actions

    private func load(_ configuration: TimerConfiguration) {
        let round = Int(configuration.roundDuration)
        let rest = Int(configuration.restDuration)
        roundMinutes = min(round / 60, 20)
        roundSeconds = round % 60
        restMinutes = min(rest / 60, 10)
        restSeconds = rest % 60
        rounds = min(max(configuration.rounds, 1), 30)
        clapperSeconds = min(Int(configuration.clapperTime) / 5 * 5, 30)
    }

    private func openPlaylist() {
        if let custom = configStore.settings.customPlaylistURL {
            UIApplication.shared.open(custom)
            return
        }

        if let appURL = URL(string: AppSettings.defaultPlaylistAppURL), UIApplication.shared.canOpenURL(appURL) {
            UIApplication.shared.open(appURL)
        } else if let webURL = URL(string: AppSettings.defaultPlaylistWebURL) {
            UIApplication.shared.open(webURL)
        }
    }
}

struct SettingsView: View {
    @ObservedObject private var configStore = ConfigStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var confirmingReset = false

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Get Ready Countdown", selection: $configStore.settings.startDelaySeconds) {
                        ForEach(AppSettings.startDelayOptions, id: \.self) { seconds in
                            Text(seconds == 0 ? "Off" : "\(seconds) seconds").tag(seconds)
                        }
                    }
                } header: {
                    Text("Timer")
                } footer: {
                    Text("Time to put the phone down before the first bell. The last three seconds tick.")
                }

                Section("Display") {
                    Toggle("Keep Screen Awake", isOn: $configStore.settings.keepScreenAwake)
                    Toggle("Show Tenths in Last Minute", isOn: $configStore.settings.showTenths)
                }

                Section {
                    TextField("Playlist link (optional)", text: $configStore.settings.playlistLink)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    if configStore.settings.hasInvalidPlaylistLink {
                        Label("Use an https:// link or a spotify: URI.", systemImage: "exclamationmark.circle")
                            .font(.footnote)
                            .foregroundStyle(Theme.coral)
                    }
                } header: {
                    Text("Music")
                } footer: {
                    Text("Paste a link to your own playlist from Spotify, Apple Music or anywhere else. Leave empty to use the built-in BJJ playlist. Music dips while a timer sound plays, then returns to full volume.")
                }

                Section {
                    Button("Reset to Defaults", role: .destructive) {
                        confirmingReset = true
                    }
                } footer: {
                    Text("With the app in the background or the phone locked, the bell, clackers and horn arrive as notifications. These follow the silent switch and Focus.\n\nVersion \(versionText)")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .confirmationDialog(
                "Reset all settings and presets?",
                isPresented: $confirmingReset,
                titleVisibility: .visible
            ) {
                Button("Reset", role: .destructive) {
                    configStore.resetToDefaults()
                }
            } message: {
                Text("Your saved presets and playlist link will be removed.")
            }
        }
    }
}
