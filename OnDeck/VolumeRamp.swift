//
//  VolumeRamp.swift
//  On Deck
//
//  Makes sure you actually hear the alarm, even if you left the Mac muted or quiet,
//  then tidies up after itself. All of it is optional and set from the bell menu.
//

import Foundation

// Settings keys used by the volume ramp (and the per-event mute list).
extension PrefKeys {
    static let raiseVolume = "raiseVolume"
    static let raiseVolumeTarget = "raiseVolumeTarget"
    static let raiseVolumeSeconds = "raiseVolumeSeconds"
    static let restoreVolume = "restoreVolume"
    static let mutedAlerts = "mutedAlerts"
}

/// When the 2-minute alarm starts, gently raises the Mac's output volume to a target
/// (default 75%) over a set time (default 10 s), unmuting if needed. It never lowers a
/// volume that's already higher. When the alarm stops it puts the old volume back, unless
/// you changed the volume yourself in the meantime.
///
/// All volume changes run on a background queue through /usr/bin/osascript, so they
/// never block or re-enter the main thread (in-process AppleScript did, which could
/// restart the alarm right after Dismiss). `end()` cancels a ramp at its next step.
final class VolumeRamp {
    private let queue = DispatchQueue(label: "OnDeck.VolumeRamp")
    private let lock = NSLock()
    private var generation = 0
    private var original: (volume: Int, muted: Bool)?
    private var lastSet: Int?
    private var active = false   // main thread only

    /// Starts a ramp if the setting is on. Safe to call every second; only the first
    /// call of a ringing period does anything.
    func begin() {
        let d = UserDefaults.standard
        guard d.bool(forKey: PrefKeys.raiseVolume), !active else { return }
        active = true
        let target = Int((d.double(forKey: PrefKeys.raiseVolumeTarget) * 100).rounded())
        let duration = max(0, d.double(forKey: PrefKeys.raiseVolumeSeconds))
        let gen = bumpGeneration()

        queue.async { [weak self] in
            guard let self, let current = Self.read() else { return }
            let from = current.muted ? 0 : current.volume
            guard from < target, self.isCurrent(gen) else { return }
            self.lock.lock(); self.original = current; self.lock.unlock()

            if current.muted {
                self.set(from)
                Self.run("set volume without output muted")
            }
            let steps = max(1, Int(duration / 0.5))
            for i in 1...steps {
                guard self.isCurrent(gen) else { return }
                self.set(from + (target - from) * i / steps)
                if i < steps { Thread.sleep(forTimeInterval: duration / Double(steps)) }
            }
        }
    }

    /// Cancels any ramp and restores the earlier volume if that setting is on.
    func end() {
        guard active else { return }
        active = false
        _ = bumpGeneration()   // stops a ramp in progress at its next step
        let restore = UserDefaults.standard.bool(forKey: PrefKeys.restoreVolume)

        queue.async { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let original = self.original, lastSet = self.lastSet
            self.original = nil; self.lastSet = nil
            self.lock.unlock()
            guard restore, let original, let lastSet, let now = Self.read() else { return }
            // You moved the volume yourself while it rang: leave it where you put it.
            if abs(now.volume - lastSet) > 3 || now.muted { return }
            Self.run("set volume output volume \(original.volume)")
            if original.muted { Self.run("set volume with output muted") }
        }
    }

    // MARK: - Helpers

    /// Each ramp gets a generation number; bumping it makes older ramps stop.
    private func bumpGeneration() -> Int {
        lock.lock(); defer { lock.unlock() }
        generation += 1
        return generation
    }

    private func isCurrent(_ gen: Int) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return gen == generation
    }

    /// Background queue only.
    private func set(_ level: Int) {
        let clamped = max(0, min(100, level))
        lock.lock(); let same = clamped == lastSet; lock.unlock()
        if same { return }
        Self.run("set volume output volume \(clamped)")
        lock.lock(); lastSet = clamped; lock.unlock()
    }

    /// The current output volume (0–100) and mute state.
    private static func read() -> (volume: Int, muted: Bool)? {
        guard let out = run("set s to get volume settings\nreturn (output volume of s as text) & \",\" & (output muted of s as text)")
        else { return nil }
        let parts = out.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard parts.count == 2, let volume = Int(parts[0]) else { return nil }
        return (volume, parts[1] == "true")
    }

    /// Runs an AppleScript with /usr/bin/osascript and returns its output. Blocks the
    /// calling (background) thread only.
    @discardableResult
    private static func run(_ source: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            NSLog("OnDeck: volume script failed: \(error)")
            return nil
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8)
    }
}
