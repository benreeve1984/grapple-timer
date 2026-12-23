import Foundation
import AVFoundation
import UIKit

/// Plays the bell, horn, clackers and countdown ticks.
///
/// The audio session mixes with other apps and ducks them, but it is only active while a
/// cue is sounding. Background music therefore dips for the cue and returns to full volume
/// straight afterwards, instead of staying quiet for as long as the app is open.
@MainActor
final class AudioCue {
    static let shared = AudioCue()

    private let audioSession = AVAudioSession.sharedInstance()

    private var bellPlayer: AVAudioPlayer?
    private var hornPlayer: AVAudioPlayer?
    private var clapperPlayer: AVAudioPlayer?
    private var tickPlayer: AVAudioPlayer?

    private var releaseDeadline = Date.distantPast
    private var releaseTask: Task<Void, Never>?
    private var bellFadeTask: Task<Void, Never>?

    private let heavyImpact = UIImpactFeedbackGenerator(style: .heavy)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private let lightImpact = UIImpactFeedbackGenerator(style: .rigid)

    private init() {
        configureSession()
        bellPlayer = loadPlayer(named: "Bell")
        hornPlayer = loadPlayer(named: "Horn")
        clapperPlayer = loadPlayer(named: "Clackers")
        tickPlayer = try? AVAudioPlayer(data: Self.makeTickWAV())
        tickPlayer?.prepareToPlay()
    }

    private func configureSession() {
        do {
            // Configure only. Activation happens per cue, see `play`.
            try audioSession.setCategory(.playback, mode: .default, options: [.mixWithOthers, .duckOthers])
        } catch {
            print("Failed to configure audio session: \(error)")
        }
    }

    private func loadPlayer(named name: String) -> AVAudioPlayer? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "wav") else {
            print("Missing sound resource: \(name).wav")
            return nil
        }
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.prepareToPlay()
            return player
        } catch {
            print("Failed to load \(name).wav: \(error)")
            return nil
        }
    }

    // MARK: - Cues

    /// Start of a round. The sample rings for four seconds, so it is faded after two to
    /// keep the music dip short.
    func playBell() {
        play(bellPlayer, volume: 0.9, hold: 2.5)
        heavyImpact.impactOccurred()

        bellFadeTask?.cancel()
        bellFadeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_900_000_000)
            guard !Task.isCancelled else { return }
            self?.bellPlayer?.setVolume(0, fadeDuration: 0.5)
        }
    }

    /// End of a round and end of the session.
    func playHorn() {
        play(hornPlayer, volume: 1.0, hold: 1.7)
        heavyImpact.impactOccurred()
    }

    /// Warning that the round is about to end.
    func playClapper() {
        play(clapperPlayer, volume: 0.9, hold: 1.1)
        mediumImpact.impactOccurred()
    }

    /// One tick of the get-ready countdown. The hold bridges to the next tick so music
    /// stays down through "3, 2, 1" and the bell rather than pumping.
    func playCountdownTick() {
        play(tickPlayer, volume: 0.8, hold: 1.2)
        lightImpact.impactOccurred()
    }

    func prepareForSession() {
        heavyImpact.prepare()
        mediumImpact.prepare()
        lightImpact.prepare()
    }

    /// Silences anything still sounding and hands audio focus back immediately.
    func stopAll() {
        releaseTask?.cancel()
        bellFadeTask?.cancel()
        release()
    }

    // MARK: - Session handling

    private func play(_ player: AVAudioPlayer?, volume: Float, hold: TimeInterval) {
        guard let player else { return }

        do {
            try audioSession.setActive(true)
        } catch {
            print("Failed to activate audio session: \(error)")
        }

        player.stop()
        player.currentTime = 0
        player.volume = volume
        player.play()

        scheduleRelease(after: hold)
    }

    private func scheduleRelease(after delay: TimeInterval) {
        let deadline = Date().addingTimeInterval(delay)
        guard deadline > releaseDeadline else { return }
        releaseDeadline = deadline

        releaseTask?.cancel()
        releaseTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.release()
        }
    }

    private func release() {
        releaseDeadline = .distantPast
        [bellPlayer, hornPlayer, clapperPlayer, tickPlayer].forEach { $0?.stop() }

        do {
            try audioSession.setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            print("Failed to deactivate audio session: \(error)")
        }
    }

    // MARK: - Tick synthesis

    /// A short 1 kHz blip with a fast attack and exponential decay, as 16-bit mono WAV data.
    private static func makeTickWAV() -> Data {
        let sampleRate = 44_100.0
        let duration = 0.11
        let frequency = 1_000.0
        let frameCount = Int(sampleRate * duration)

        var samples = [Int16]()
        samples.reserveCapacity(frameCount)
        for frame in 0..<frameCount {
            let t = Double(frame) / sampleRate
            let attack = min(1.0, t / 0.004)
            let decay = exp(-t * 28.0)
            let value = sin(2.0 * .pi * frequency * t) * attack * decay * 0.85
            samples.append(Int16(max(-1.0, min(1.0, value)) * Double(Int16.max)))
        }

        let dataSize = UInt32(samples.count * MemoryLayout<Int16>.size)
        var data = Data()

        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }

        data.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36) + dataSize)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        append(UInt32(16))                   // fmt chunk size
        append(UInt16(1))                    // PCM
        append(UInt16(1))                    // mono
        append(UInt32(sampleRate))
        append(UInt32(sampleRate) * 2)       // byte rate
        append(UInt16(2))                    // block align
        append(UInt16(16))                   // bits per sample
        data.append(contentsOf: Array("data".utf8))
        append(dataSize)
        samples.forEach { append($0) }

        return data
    }
}
