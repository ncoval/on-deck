//
//  OnDeckApp.swift
//  On Deck
//
//  App entry point. On Deck has no Dock icon and no main window (LSUIElement); it lives
//  entirely in the menu bar as a bell icon. This file wires the two long-lived objects
//  together: `GoogleAuth` (who you are) and `ReminderEngine` (what to show and when),
//  and hands both to the menu bar window.
//

import AppKit
import SwiftUI

/// The SwiftUI app. Everything visible lives in a `MenuBarExtra`; reminder cards are
/// separate floating windows managed by `ReminderEngine`.
@main
struct OnDeckApp: App {
    @StateObject private var auth: GoogleAuth
    @StateObject private var engine: ReminderEngine

    init() {
        // Only one On Deck at a time: quit any older copy (e.g. after a reinstall) so two
        // alarms can't play at once.
        if let bundleID = Bundle.main.bundleIdentifier {
            let me = ProcessInfo.processInfo.processIdentifier
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            where app.processIdentifier != me {
                app.forceTerminate()
            }
        }
        // Factory defaults for every user setting. `register` never overwrites a value
        // the user has already changed.
        UserDefaults.standard.register(defaults: [
            PrefKeys.chimeVolume: 0.7,
            PrefKeys.onlyWithOthers: false,
            PrefKeys.raiseVolume: true,
            PrefKeys.raiseVolumeTarget: 0.75,
            PrefKeys.raiseVolumeSeconds: 10.0,
            PrefKeys.restoreVolume: true,
        ].merging(AlertHours.defaults) { a, _ in a })
        let auth = GoogleAuth()
        _auth = StateObject(wrappedValue: auth)
        _engine = StateObject(wrappedValue: ReminderEngine(auth: auth))
    }

    /// The bell icon gets a badge while any reminder card is on screen.
    var body: some Scene {
        MenuBarExtra {
            MenuContentView()
                .environmentObject(auth)
                .environmentObject(engine)
        } label: {
            Image(systemName: engine.activeReminderCount > 0 ? "bell.badge.fill" : "bell")
        }
        .menuBarExtraStyle(.window)
    }
}
