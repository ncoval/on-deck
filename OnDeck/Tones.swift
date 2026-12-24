//
//  Tones.swift
//  On Deck
//
//  The alarm tones you can choose in the menu: the ones bundled with the app, plus any
//  audio file you drop into ~/Library/Application Support/OnDeck/Tones/. That folder is
//  watched, so a new file shows up in the picker right away, with no restart. This file
//  also plays the one-shot previews behind each tone's play button.
//

import AppKit
import AVFoundation
import Foundation
import UniformTypeIdentifiers

extension PrefKeys {
    /// The chosen tone's `Tone.id`. Unset means the default (or a legacy chime file).
    static let alarmTone = "alarmTone"
}

/// One choice in the tone picker.
struct Tone: Identifiable, Hashable {
    /// "bundled:Soft bell.mp3", "custom:my tone.mp3" or "legacy:chime.mp3".
    let id: String
    let name: String
    let url: URL
    /// True for files the user added (shown with a "yours" tag).
    let isCustom: Bool
}

/// Finds the tones, keeps the list fresh, and plays previews.
final class ToneLibrary: ObservableObject {
    static let shared = ToneLibrary()

    static let defaultToneID = "bundled:Soft bell.mp3"
    /// Where people can find more free tones. Linked from the menu.
    static let moreTonesURL = URL(string: "https://pixabay.com/sound-effects/search/chime/")!
    static let audioExtensions: Set<String> = ["mp3", "m4a", "wav", "aiff", "aif", "caf", "aac"]

    /// ~/Library/Application Support/OnDeck/Tones, where your own tones go.
    static var folder: URL? {
        ChimePlayer.customSoundFolder?.appendingPathComponent("Tones", isDirectory: true)
    }

    @Published private(set) var tones: [Tone] = []
    /// The tone whose preview is playing, if any (its button shows a stop icon).
    @Published private(set) var previewingID: String?

    private var watcher: DispatchSourceFileSystemObject?
    private var previewPlayer: ChimePlayer?
    private var previewTimer: Timer?

    private init() {
        if let folder = Self.folder {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        reload()
        startWatching()
    }

    // MARK: - The list

    /// Re-reads the bundled tones and the tones folder. Cheap; called on every change
    /// to the folder and whenever the menu opens.
    func reload() {
        let fm = FileManager.default
        var list: [Tone] = []

        // Bundled tones (OnDeck/Tones/ in the repo, copied into the app by build.sh).
        // File names are the display names. The default bell goes first.
        if let dir = Bundle.main.resourceURL?.appendingPathComponent("Tones"),
           let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            list += files.filter(Self.isAudio).map {
                Tone(id: "bundled:" + $0.lastPathComponent,
                     name: $0.deletingPathExtension().lastPathComponent, url: $0, isCustom: false)
            }
            .sorted { a, b in
                if a.id == Self.defaultToneID { return true }
                if b.id == Self.defaultToneID { return false }
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
        }

        // Your tones, alphabetically.
        if let folder = Self.folder,
           let files = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                   options: [.skipsHiddenFiles]) {
            list += files.filter(Self.isAudio).map {
                Tone(id: "custom:" + $0.lastPathComponent, name: Self.displayName(for: $0),
                     url: $0, isCustom: true)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }

        // Before version 1.2 a custom sound was a file named chime.* one folder up.
        if let url = Self.legacyChime {
            list.append(Tone(id: "legacy:" + url.lastPathComponent, name: "My chime", url: url, isCustom: true))
        }

        if list != tones { tones = list }
    }

    /// The tone to ring with: the saved choice, else the default, else anything we have.
    /// nil only if there are no audio files at all (then the alarm is synthesized).
    var selectedTone: Tone? {
        let saved = UserDefaults.standard.string(forKey: PrefKeys.alarmTone)
        let wanted = saved ?? Self.legacyChime.map { "legacy:" + $0.lastPathComponent } ?? Self.defaultToneID
        return tones.first { $0.id == wanted }
            ?? tones.first { $0.id == Self.defaultToneID }
            ?? tones.first
    }

    func select(_ tone: Tone) {
        UserDefaults.standard.set(tone.id, forKey: PrefKeys.alarmTone)
        objectWillChange.send()
    }

    // MARK: - Previews

    /// Plays a tone once, all the way through, at the alarm volume and through the same
    /// decoding as the real alarm, so it sounds exactly as it will. Tapping again stops it.
    /// (The backup timer only covers a lost completion callback.)
    func togglePreview(_ tone: Tone, volume: Float) {
        if previewingID == tone.id { stopPreview(); return }
        stopPreview()
        let player = ChimePlayer(tone: tone)
        player.volume = volume
        player.start(loops: false) { [weak self] in
            if self?.previewingID == tone.id { self?.stopPreview() }
        }
        previewPlayer = player
        previewingID = tone.id
        previewTimer = Timer.scheduledTimer(withTimeInterval: player.duration + 2, repeats: false) { [weak self] _ in
            self?.stopPreview()
        }
    }

    func stopPreview() {
        previewTimer?.invalidate()
        previewTimer = nil
        previewPlayer?.stop()
        previewPlayer = nil
        if previewingID != nil { previewingID = nil }
    }

    // MARK: - Adding tones

    /// "Add tone…": pick audio files and copy them into the tones folder. Returns the
    /// first one added, so the menu can select it.
    @discardableResult
    func addTonesWithPanel() -> Tone? {
        guard let folder = Self.folder else { return nil }
        let panel = NSOpenPanel()
        panel.title = "Add alarm tones"
        panel.prompt = "Add"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.audio]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return nil }

        var firstID: String?
        for src in panel.urls {
            var dest = folder.appendingPathComponent(src.lastPathComponent)
            var n = 2
            while FileManager.default.fileExists(atPath: dest.path) {
                let base = src.deletingPathExtension().lastPathComponent
                dest = folder.appendingPathComponent("\(base) \(n).\(src.pathExtension)")
                n += 1
            }
            if (try? FileManager.default.copyItem(at: src, to: dest)) != nil, firstID == nil {
                firstID = "custom:" + dest.lastPathComponent
            }
        }
        reload()
        return tones.first { $0.id == firstID }
    }

    func openFolder() {
        guard let folder = Self.folder else { return }
        NSWorkspace.shared.open(folder)
    }

    // MARK: - Helpers

    private static func isAudio(_ url: URL) -> Bool {
        audioExtensions.contains(url.pathExtension.lowercased())
    }

    private static var legacyChime: URL? {
        guard let root = ChimePlayer.customSoundFolder,
              let files = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        else { return nil }
        return files.first { isAudio($0) && $0.deletingPathExtension().lastPathComponent.lowercased() == "chime" }
    }

    /// Tidies a downloaded file name for the picker:
    /// "dragon-studio-minimalist-ringtone-450452.mp3" → "Dragon studio minimalist ringtone".
    static func displayName(for url: URL) -> String {
        let raw = url.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
        var words = raw.split(separator: " ").map(String.init)
        // Drop a trailing download id (Pixabay and others add one).
        if words.count > 1, let last = words.last, last.count >= 4, last.allSatisfy(\.isNumber) {
            words.removeLast()
        }
        let name = words.joined(separator: " ")
        return name.isEmpty ? raw : name.prefix(1).uppercased() + name.dropFirst()
    }

    /// Watches the tones folder so files dropped in Finder appear without a restart.
    private func startWatching() {
        guard let folder = Self.folder else { return }
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .rename, .delete, .extend], queue: .main)
        source.setEventHandler { [weak self] in
            self?.reload()
            // A large file can still be copying; look again once it has landed.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self?.reload() }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        watcher = source
    }
}
