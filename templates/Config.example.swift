//
//  Config.swift
//  On Deck
//
//  Your private settings. Copy this file to OnDeck/Config.swift (build.sh does it for you
//  the first time) and paste in the "Desktop app" OAuth client you create in Google Cloud
//  Console. See SETUP.md, step 2.
//
//  OnDeck/Config.swift is listed in .gitignore, so your client ID and secret never end up
//  in git. Never commit them.
//

import Foundation

/// Build-time configuration: your Google OAuth client and the app's behaviour knobs.
enum Config {
    /// Looks like "1234567890-abc123.apps.googleusercontent.com".
    static let googleClientID = "PASTE_YOUR_CLIENT_ID_HERE"
    /// Looks like "GOCSPX-…". For a desktop app this isn't truly secret (it only works
    /// together with your own Google login), but keep it out of public places anyway.
    static let googleClientSecret = "PASTE_YOUR_CLIENT_SECRET_HERE"

    /// False until a real client ID has been pasted in; the menu then shows setup help.
    static var isConfigured: Bool {
        !googleClientID.hasPrefix("PASTE") && !googleClientID.isEmpty
    }

    // Behaviour knobs (all guesses for v1; change freely).

    /// Used when an event has no Google Calendar reminder.
    static let defaultReminderMinutes = 15
    /// Caps very early reminders (e.g. "1 day before") so a banner doesn't sit on screen for hours.
    static let maxReminderMinutes = 60
    /// The chime plays from this many seconds before the start until the start.
    static let chimeLeadSeconds: TimeInterval = 120
    /// How often to re-read Google Calendar.
    static let syncInterval: TimeInterval = 300
    /// How far ahead to look for meetings.
    static let lookaheadHours: Double = 24
    /// A reminder that was never shown (e.g. app launched late) is skipped once the
    /// meeting has been running longer than this.
    static let lateGraceSeconds: TimeInterval = 600
}

/// UserDefaults keys for user settings. Other files add more keys in `extension PrefKeys`.
enum PrefKeys {
    static let onlyWithOthers = "onlyWithOthers"
    static let chimeVolume = "chimeVolume"
    static let googleEmail = "googleEmail"
    static let dismissed = "dismissedReminders"
    static let selectedCalendars = "selectedCalendarIDs"
}
