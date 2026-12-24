//
//  ChimePlayer.swift
//  On Deck
//
//  Plays the 2-minute alarm as a seamless loop through AVAudioEngine. `start()` and
//  `stop()` are idempotent because ReminderEngine calls one of them every second.
//  The same class plays the one-shot tone previews in the menu (see Tones.swift).
//

import AVFoundation
import Foundation

/// Loops the 2-minute warning sound.
///
/// The sound is the tone chosen in the menu (bundled, or a file in the tones folder; see
/// `ToneLibrary`). Each file is decoded into memory so looping is gapless, with leading
/// silence trimmed and its loudness evened out, so every tone rings at a similar level.
/// With no audio file at all, On Deck synthesizes its own ~6-second gentle phrase.
final class ChimePlayer {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var buffer: AVAudioPCMBuffer?
    private(set) var isPlaying = false
    /// The `Tone.id` of the loaded sound (nil = the synthesized phrase).
    private(set) var toneID: String?
    private var loops = true
    private var configObserver: NSObjectProtocol?

    /// ~/Library/Application Support/OnDeck, where a user can drop their own chime file.
    static var customSoundFolder: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("OnDeck", isDirectory: true)
    }

    init(tone: Tone?) {
        buffer = tone.flatMap { Self.decode($0.url) } ?? Self.synthesizePhrase()
        toneID = tone?.id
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

    /// Length of one pass of the loaded sound, in seconds.
    var duration: TimeInterval {
        guard let buffer, buffer.format.sampleRate > 0 else { return 0 }
        return Double(buffer.frameLength) / buffer.format.sampleRate
    }

    /// The alarm's own volume (0…1), separate from the Mac's output volume.
    var volume: Float {
        get { player.volume }
        set { player.volume = max(0, min(1, newValue)) }
    }

    /// Switches to another tone. If the alarm is ringing, it carries on with the new one.
    func use(_ tone: Tone?) {
        guard tone?.id != toneID || buffer == nil else { return }
        let wasPlaying = isPlaying
        stop()
        buffer = tone.flatMap { Self.decode($0.url) } ?? Self.synthesizePhrase()
        toneID = tone?.id
        if let buffer {
            engine.disconnectNodeOutput(player)
            engine.connect(player, to: engine.mainMixerNode, format: buffer.format)
        }
        if wasPlaying { start() }
    }

    /// Starts playing: looping for the alarm, or once for a preview (`finished` is then
    /// called on the main queue when the sound has played out). Does nothing if already
    /// playing.
    func start(loops: Bool = true, finished: (() -> Void)? = nil) {
        guard !isPlaying, let buffer else { return }
        self.loops = loops
        do {
            if !engine.isRunning { try engine.start() }
            if loops {
                player.scheduleBuffer(buffer, at: nil, options: .loops, completionHandler: nil)
            } else {
                player.scheduleBuffer(buffer, at: nil, options: [], completionCallbackType: .dataPlayedBack) { _ in
                    DispatchQueue.main.async { finished?() }
                }
            }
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
        start(loops: loops)
    }

    // MARK: - Sound sources

    /// Decodes an audio file fully into memory, trims silence at the start (so the bell
    /// rings the moment the alarm starts), and evens out its loudness so a quiet tone
    /// and a loud one ring at about the same level. nil if the file can't be read.
    static func decode(_ url: URL) -> AVAudioPCMBuffer? {
        guard let file = try? AVAudioFile(forReading: url),
              file.length > 0,
              let full = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                          frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: full)) != nil,
              let src = full.floatChannelData else { return nil }
        let channels = Int(full.format.channelCount)
        let frames = Int(full.frameLength)
        guard frames > 0 else { return nil }

        // First frame louder than about -50 dB, backed off 10 ms so the attack stays whole.
        let threshold: Float = 0.003
        var first = 0
        search: for i in 0..<frames {
            for c in 0..<channels where abs(src[c][i]) > threshold { first = i; break search }
        }
        first = max(0, first - Int(full.format.sampleRate * 0.01))
        let length = frames - first

        guard let out = AVAudioPCMBuffer(pcmFormat: full.format, frameCapacity: AVAudioFrameCount(length)),
              let dst = out.floatChannelData else { return full }
        out.frameLength = AVAudioFrameCount(length)

        // Loudness: scale the RMS to about -18 dBFS, but never past a 0.9 peak and never
        // more than 4x (so a near-silent file doesn't turn into hiss).
        var sumSquares: Double = 0
        var peak: Float = 0
        for c in 0..<channels {
            for i in first..<frames {
                let v = src[c][i]
                sumSquares += Double(v * v)
                peak = max(peak, abs(v))
            }
        }
        let rms = sqrt(sumSquares / Double(length * channels))
        var gain: Float = 1
        if rms > 0, peak > 0 {
            gain = min(Float(0.126 / rms), 0.9 / peak, 4)
        }
        for c in 0..<channels {
            for i in 0..<length { dst[c][i] = src[c][first + i] * gain }
        }
        return out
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
