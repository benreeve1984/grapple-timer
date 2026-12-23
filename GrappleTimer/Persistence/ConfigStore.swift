import Foundation
import Combine

struct TimerPreset: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var configuration: TimerConfiguration
    var isDefault: Bool

    init(id: UUID = UUID(), name: String, configuration: TimerConfiguration, isDefault: Bool = false) {
        self.id = id
        self.name = name
        self.configuration = configuration
        self.isDefault = isDefault
    }

    /// "10×5:00/1:00", or "10×5:00" when there is no rest.
    static func name(for configuration: TimerConfiguration) -> String {
        let work = TimeFormat.duration(Int(configuration.roundDuration))
        guard configuration.restDuration > 0 else {
            return "\(configuration.rounds)×\(work)"
        }
        return "\(configuration.rounds)×\(work)/\(TimeFormat.duration(Int(configuration.restDuration)))"
    }

    static let defaultPresets: [TimerPreset] = [
        (10, 300.0, 60.0),
        (15, 180.0, 60.0),
        (5, 600.0, 120.0)
    ].enumerated().map { index, values in
        let configuration = TimerConfiguration(
            roundDuration: values.1,
            restDuration: values.2,
            rounds: values.0,
            clapperTime: 10,
            startDelay: 0
        )
        return TimerPreset(name: name(for: configuration), configuration: configuration, isDefault: index == 0)
    }
}

struct AppSettings: Codable, Equatable {
    static let startDelayOptions = [0, 3, 5, 10]

    /// The playlist the music button opens unless the user supplies their own.
    static let defaultPlaylistAppURL = "spotify:playlist:4f9dMrkjEdxAWD4amTEVhm"
    static let defaultPlaylistWebURL = "https://open.spotify.com/playlist/4f9dMrkjEdxAWD4amTEVhm"

    var keepScreenAwake: Bool = true
    var showTenths: Bool = false
    /// Length of the get-ready countdown in seconds. Zero means the bell rings immediately.
    var startDelaySeconds: Int = 5
    /// Optional user-supplied playlist link. Empty means use the built-in one.
    var playlistLink: String = ""

    init() {}

    private enum CodingKeys: String, CodingKey {
        case keepScreenAwake, showTenths, startDelaySeconds, playlistLink
        case enableStartDelay   // 1.0.x: a fixed three-second delay, on or off
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        keepScreenAwake = try container.decodeIfPresent(Bool.self, forKey: .keepScreenAwake) ?? true
        showTenths = try container.decodeIfPresent(Bool.self, forKey: .showTenths) ?? false
        playlistLink = try container.decodeIfPresent(String.self, forKey: .playlistLink) ?? ""

        if let seconds = try container.decodeIfPresent(Int.self, forKey: .startDelaySeconds) {
            startDelaySeconds = Self.startDelayOptions.contains(seconds) ? seconds : 5
        } else if try container.decodeIfPresent(Bool.self, forKey: .enableStartDelay) == true {
            startDelaySeconds = 3
        } else {
            startDelaySeconds = 5
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(keepScreenAwake, forKey: .keepScreenAwake)
        try container.encode(showTenths, forKey: .showTenths)
        try container.encode(startDelaySeconds, forKey: .startDelaySeconds)
        try container.encode(playlistLink, forKey: .playlistLink)
    }

    /// The user's link if it is something safe to open, otherwise nil.
    /// Only `https://` links and `spotify:` URIs are accepted.
    var customPlaylistURL: URL? {
        let trimmed = playlistLink.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed), let scheme = url.scheme?.lowercased() else {
            return nil
        }
        if scheme == "https", url.host?.isEmpty == false { return url }
        if scheme == "spotify" { return url }
        return nil
    }

    var hasInvalidPlaylistLink: Bool {
        !playlistLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && customPlaylistURL == nil
    }
}

@MainActor
final class ConfigStore: ObservableObject {
    static let shared = ConfigStore()

    @Published var currentConfiguration: TimerConfiguration {
        didSet {
            guard currentConfiguration != oldValue else { return }
            save(currentConfiguration, forKey: Keys.configuration)
        }
    }

    @Published var presets: [TimerPreset] {
        didSet {
            guard presets != oldValue else { return }
            save(presets, forKey: Keys.presets)
        }
    }

    @Published var settings: AppSettings {
        didSet {
            guard settings != oldValue else { return }
            save(settings, forKey: Keys.settings)
        }
    }

    private let userDefaults = UserDefaults.standard

    private struct Keys {
        static let configuration = "timer.configuration"
        static let presets = "timer.presets"
        static let settings = "app.settings"
    }

    private init() {
        currentConfiguration = Self.load(TimerConfiguration.self, forKey: Keys.configuration)?.sanitized() ?? .default
        settings = Self.load(AppSettings.self, forKey: Keys.settings) ?? AppSettings()
        presets = Self.load([TimerPreset].self, forKey: Keys.presets) ?? TimerPreset.defaultPresets
    }

    private static func load<T: Decodable>(_ type: T.Type, forKey key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func save<T: Encodable>(_ value: T, forKey key: String) {
        if let encoded = try? JSONEncoder().encode(value) {
            userDefaults.set(encoded, forKey: key)
        }
    }

    func preset(matching configuration: TimerConfiguration) -> TimerPreset? {
        presets.first { $0.configuration.matchesRounds(of: configuration) }
    }

    /// Saves the configuration as a new preset unless an identical one already exists.
    @discardableResult
    func addPreset(for configuration: TimerConfiguration) -> TimerPreset {
        if let existing = preset(matching: configuration) {
            return existing
        }
        var stored = configuration
        stored.startDelay = 0
        let preset = TimerPreset(name: TimerPreset.name(for: stored), configuration: stored)
        presets.append(preset)
        return preset
    }

    func deletePreset(_ preset: TimerPreset) {
        presets.removeAll { $0.id == preset.id }
    }

    func resetToDefaults() {
        currentConfiguration = .default
        presets = TimerPreset.defaultPresets
        settings = AppSettings()
    }
}
