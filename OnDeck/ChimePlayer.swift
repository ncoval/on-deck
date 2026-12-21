//
//  ChimePlayer.swift
//  On Deck
//
//  Plays the 2-minute alarm as a seamless loop through AVAudioEngine. `start()` and
//  `stop()` are idempotent because ReminderEngine calls one of them every second.
//

import AVFoundation
import Foundation

/// Loops the 2-minute warning sound.
///
/// Swap the sound without touching code: drop a file named `chime.wav` (or .m4a, .mp3,
/// .aiff, .caf) into  ~/Library/Application Support/OnDeck/  and restart On Deck.
/// Otherwise the `chime.mp3` bundled in the app (a soft bell) is used.
/// With no file, On Deck plays its own built-in ~5-second gentle phrase.
final class ChimePlayer {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var buffer: AVAudioPCMBuffer?
    private(set) var isPlaying = false
    private var configObserver: NSObjectProtocol?

    /// ~/Library/Application Support/OnDeck, where a user can drop their own chime file.
    static var customSoundFolder: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("OnDeck", isDirectory: true)
    }

    init() {
        buffer = Self.loadCustomSound() ?? Self.synthesizePhrase()
        engine.attach(player)
        if let buffer {
            engine.connect(player, to: engine.mainMixerNode, format: buffer.format)
        }
        // Headphones plugged in / AirPods connect stop the engine; restart if we were ringing.
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            self?.restartIfNeeded()
        }
        if let folder = Self.customSoundFolder {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    /// The alarm's own volume (0…1), separate from the Mac's output volume.
    var volume: Float {
        get { player.volume }
        set { player.volume = max(0, min(1, newValue)) }
    }

    /// Starts looping. Does nothing if already playing.
    func start() {
        guard !isPlaying, let buffer else { return }
        do {
            if !engine.isRunning { try engine.start() }
            player.scheduleBuffer(buffer, at: nil, options: .loops, completionHandler: nil)
            player.play()
            isPlaying = true
        } catch {
            NSLog("OnDeck: could not start audio: \(error)")
        }
    }

    func stop() {
        // Always stop the hardware, even if our flag got out of step.
        if isPlaying || player.isPlaying || engine.isRunning {
            player.stop()
            engine.stop()
        }
        isPlaying = false
    }

    /// Reconnects and resumes after an audio route change.
    private func restartIfNeeded() {
        guard isPlaying else { return }
        isPlaying = false
        player.stop()
        if let buffer {
            engine.connect(player, to: engine.mainMixerNode, format: buffer.format)
        }
        start()
    }

    // MARK: - Sound sources

    /// The user's file first, then the one bundled in the app. Decoded fully into memory
    /// so looping is gapless.
    private static func loadCustomSound() -> AVAudioPCMBuffer? {
        let exts = ["wav", "m4a", "mp3", "aiff", "aif", "caf"]
        var urls: [URL] = []
        if let folder = customSoundFolder {
            urls += exts.map { folder.appendingPathComponent("chime.\($0)") }
        }
        urls += exts.compactMap { Bundle.main.url(forResource: "chime", withExtension: $0) }
        for url in urls where FileManager.default.fileExists(atPath: url.path) {
            guard let file = try? AVAudioFile(forReading: url),
                  let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                             frameCapacity: AVAudioFrameCount(file.length)) else { continue }
            do {
                try file.read(into: buf)
                return buf
            } catch {
                continue
            }
        }
        return nil
    }

    /// An original, soft ~6 second phrase: a warm pad under a slow bell melody
    /// (G major), fading to near-silence so the loop seam is seamless.
    private static func synthesizePhrase() -> AVAudioPCMBuffer? {
        let sampleRate = 44_100.0
        let loopSeconds = 6.0
        let frameCount = Int(sampleRate * loopSeconds)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frameCount)),
              let data = buf.floatChannelData?[0] else { return nil }
        buf.frameLength = AVAudioFrameCount(frameCount)
        for i in 0..<frameCount { data[i] = 0 }

        func addBell(at t0: Double, freq: Double, gain: Double, decay: Double = 0.9) {
            let start = Int(t0 * sampleRate)
            let length = Int(3.0 * sampleRate)
            for n in 0..<length {
                let idx = start + n
                if idx >= frameCount { break }
                let t = Double(n) / sampleRate
                let attack = min(1.0, t / 0.008)
                let release = min(1.0, Double(length - n) / (0.25 * sampleRate))
                let fundamental = sin(2 * .pi * freq * t) * exp(-t / decay)
                let octave = 0.22 * sin(2 * .pi * freq * 2.0 * t) * exp(-t / (decay * 0.4))
                let shimmer = 0.08 * sin(2 * .pi * freq * 3.01 * t) * exp(-t / (decay * 0.18))
                data[idx] += Float(gain * attack * release * (fundamental + octave + shimmer))
            }
        }

        func addPad(from t0: Double, to t1: Double, freqs: [Double], gain: Double) {
            let start = Int(t0 * sampleRate)
            let end = min(frameCount, Int(t1 * sampleRate))
            let total = Double(end - start) / sampleRate
            for idx in start..<end {
                let t = Double(idx - start) / sampleRate
                // Slow swell in, slow fade out.
                let env = sin(.pi * min(1, t / total))
                var s = 0.0
                for f in freqs {
                    s += sin(2 * .pi * f * t) + 0.3 * sin(2 * .pi * f * 1.003 * t)
                }
                data[idx] += Float(gain * env * env * s / Double(freqs.count))
            }
        }

        // Notes (Hz): G4 392.00, B4 493.88, D5 587.33, G5 783.99, A5 880.00, B5 987.77, D6 1174.66
        addPad(from: 0.0, to: 5.4, freqs: [196.00, 293.66, 392.00], gain: 0.10)
        addBell(at: 0.00, freq: 783.99, gain: 0.55)
        addBell(at: 0.45, freq: 987.77, gain: 0.50)
        addBell(at: 0.90, freq: 1174.66, gain: 0.45)
        addBell(at: 1.60, freq: 987.77, gain: 0.40)
        addBell(at: 2.20, freq: 880.00, gain: 0.40)
        addBell(at: 2.65, freq: 783.99, gain: 0.45, decay: 1.2)
        addBell(at: 2.65, freq: 587.33, gain: 0.25, decay: 1.2)

        // Fade the last 0.3 s so the loop seam never clicks.
        let fadeFrames = Int(0.3 * sampleRate)
        for i in 0..<fadeFrames {
            data[frameCount - fadeFrames + i] *= Float(1.0 - Double(i) / Double(fadeFrames))
        }

        // Normalize to a moderate peak.
        var peak: Float = 0
        for i in 0..<frameCount { peak = max(peak, abs(data[i])) }
        if peak > 0 {
            let scale = 0.55 / peak
            for i in 0..<frameCount { data[i] *= scale }
        }
        return buf
    }
}
