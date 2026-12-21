//
//  Meeting.swift
//  On Deck
//
//  The app's core model (`Meeting`) plus the helpers that make a reminder actionable:
//  recognising the video platform behind a link, finding a join link or a dial-in number
//  buried in an invite, opening Zoom and Teams links straight in their apps, and
//  cleaning the HTML that calendar invites are full of.
//

import AppKit
import SwiftUI

/// The video platforms On Deck knows well enough to color and open natively.
enum MeetingProvider: String {
    case googleMeet, zoom, teams, other

    var displayName: String {
        switch self {
        case .googleMeet: return "Google Meet"
        case .zoom: return "Zoom"
        case .teams: return "Teams"
        case .other: return "Meeting"
        }
    }

    var symbol: String {
        switch self {
        case .googleMeet, .zoom, .teams, .other: return "video.fill"
        }
    }

    var tint: Color {
        switch self {
        case .googleMeet: return Color(red: 0.0, green: 0.6, blue: 0.4)
        case .zoom: return Color(red: 0.05, green: 0.45, blue: 0.95)
        case .teams: return Color(red: 0.36, green: 0.36, blue: 0.85)
        case .other: return .accentColor
        }
    }

    /// Classifies a join link by its host.
    static func from(url: URL) -> MeetingProvider {
        let host = url.host?.lowercased() ?? ""
        if host.hasSuffix("zoom.us") { return .zoom }
        if host.hasPrefix("teams.microsoft.com") || host.hasPrefix("teams.live.com") { return .teams }
        if host == "meet.google.com" { return .googleMeet }
        return .other
    }
}

extension Color {
    /// "#9fc6e7" -> Color. Google calendar colors come in this form.
    static func fromHex(_ value: String?) -> Color? {
        guard var hex = value else { return nil }
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 6, let v = Int(hex, radix: 16) else { return nil }
        return Color(red: Double((v >> 16) & 0xFF) / 255,
                     green: Double((v >> 8) & 0xFF) / 255,
                     blue: Double(v & 0xFF) / 255)
    }
}

/// A person shown on the card. Meeting rooms and you are already filtered out.
struct Attendee: Equatable, Hashable {
    let name: String
    let isOrganizer: Bool
}

/// One upcoming meeting, already filtered and enriched by `CalendarAPI`. Values are
/// immutable; a sync produces fresh ones and the engine diffs them by `id`.
struct Meeting: Identifiable, Equatable {
    /// Event id + start time, so a rescheduled meeting gets a fresh reminder.
    let id: String
    let title: String
    let start: Date
    let end: Date
    let reminderMinutes: Int
    /// Everyone except you (and meeting rooms), organizer first.
    let attendees: [Attendee]
    /// Head count including you.
    let peopleCount: Int
    let youAreOrganizer: Bool
    /// Short snippet for the card.
    let notes: String?
    /// The full invite body, for "Show details".
    let details: String?
    let joinURL: URL?
    let provider: MeetingProvider?
    /// Set when the meeting comes from a calendar other than your main one.
    let calendarName: String?
    let calendarColorHex: String?
    let calendarIsMine: Bool
    /// The event's page in Google Calendar.
    let calendarURL: URL?
    /// A number to call in, if the invite has one.
    let phone: PhoneDial?
    /// Same for every instance of a repeating event; nil for one-off events.
    let seriesKey: String?

    var isRecurring: Bool { seriesKey != nil }
    /// What "alerts off" applies to: the whole series, or just this event.
    var muteKey: String { seriesKey.map { "series:\($0)" } ?? "event:\(id)" }

    var calendarColor: Color? { Color.fromHex(calendarColorHex) }

    /// When the card should drop in.
    var remindAt: Date { start.addingTimeInterval(-Double(reminderMinutes) * 60) }

    /// Always names where you're joining: "Google Meet", "Zoom", "Microsoft Teams",
    /// "Webex", … or the link's website for anything unrecognised.
    var platformName: String? {
        guard let url = joinURL else { return nil }
        switch provider {
        case .googleMeet: return "Google Meet"
        case .zoom: return "Zoom"
        case .teams: return "Microsoft Teams"
        default:
            if url.host?.lowercased() == "app.slack.com", url.path.contains("/huddle") { return "Slack huddle" }
            return Self.hostPlatform(url.host ?? "")
        }
    }

    /// Button label: "Join Google Meet", "Join Zoom", or "Join on example.com".
    var joinTitle: String {
        guard let name = platformName else { return "Join" }
        return name.contains(".") ? "Join on \(name)" : "Join \(name)"
    }

    /// A friendly name for less common platforms, falling back to the bare host name.
    private static func hostPlatform(_ rawHost: String) -> String {
        let host = rawHost.lowercased()
        let known: [(String, String)] = [
            ("webex.com", "Webex"), ("gotomeeting.com", "GoTo Meeting"), ("goto.com", "GoTo Meeting"), ("gotomeet.me", "GoTo Meeting"),
            ("chime.aws", "Amazon Chime"), ("whereby.com", "Whereby"), ("slack.com", "Slack"),
            ("bluejeans.com", "BlueJeans"), ("around.co", "Around"), ("facetime.apple.com", "FaceTime"),
        ]
        for (suffix, name) in known where host == suffix || host.hasSuffix("." + suffix) { return name }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    var tint: Color { provider?.tint ?? .accentColor }

    /// "2:00 PM – 2:30 PM" in the user's locale.
    var timeRange: String {
        "\(Self.shortTime(start)) – \(Self.shortTime(end))"
    }

    /// "60 min", or "1 hr 30 min" style for long meetings.
    var durationText: String {
        let minutes = max(0, Int((end.timeIntervalSince(start) / 60).rounded()))
        if minutes < 120 { return "\(minutes) min" }
        let h = minutes / 60, r = minutes % 60
        return r == 0 ? "\(h) hr" : "\(h) hr \(r) min"
    }

    static func shortTime(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .none
        f.timeStyle = .short
        return f.string(from: date)
    }

    /// The fake meeting behind "Test reminder" (and the `--test-stack` self-test). It has
    /// enough attendees to scroll, a dial-in, and a shared-calendar label, so every part
    /// of the card can be checked without a real invite. IDs start with "test-".
    static func sample(startingIn seconds: TimeInterval) -> Meeting {
        let start = Date().addingTimeInterval(seconds)
        return Meeting(
            id: "test-\(UUID().uuidString)",
            title: "Test reminder: Weekly sync",
            start: start,
            end: start.addingTimeInterval(30 * 60),
            reminderMinutes: 15,
            attendees: [
                Attendee(name: "Alex Rivera", isOrganizer: true),
                Attendee(name: "Sam Lee", isOrganizer: false),
                Attendee(name: "Jordan Kim", isOrganizer: false),
                Attendee(name: "Taylor Brooks", isOrganizer: false),
                Attendee(name: "Morgan Patel", isOrganizer: false),
                Attendee(name: "Chris Ong", isOrganizer: false),
                Attendee(name: "Dana Wu", isOrganizer: false),
                Attendee(name: "Riley Chen", isOrganizer: false),
                Attendee(name: "Jamie Fox", isOrganizer: false),
                Attendee(name: "Pat Quinn", isOrganizer: false),
                Attendee(name: "Casey Moore", isOrganizer: false),
                Attendee(name: "Drew Park", isOrganizer: false),
            ],
            peopleCount: 13,
            youAreOrganizer: false,
            notes: "This is a preview. The alarm starts 2 minutes before the start time, and the card turns red when the meeting starts.",
            details: """
            This is a preview of the full invite body.

            Agenda
            1. Wins from last week
            2. Pipeline review
            3. Open questions

            Doc: https://docs.google.com/document/d/example
            Links in here are clickable, and this area scrolls when the invite is long.
            """,
            joinURL: URL(string: "https://meet.google.com/landing"),
            provider: .googleMeet,
            calendarName: "Team calendar (shared)",
            calendarColorHex: "#9fc6e7",
            calendarIsMine: false,
            calendarURL: URL(string: "https://calendar.google.com/calendar/r"),
            phone: PhoneDial(number: "+1 555-010-0199", pin: "123456", isDialIn: true),
            seriesKey: nil
        )
    }
}

// MARK: - Finding and opening meeting links

/// Finds a video-meeting link in free text (an event's location or description) when
/// the event has no structured conference data. The earliest match in the text wins.
enum MeetingLinkFinder {
    private static let patterns: [String] = [
        #"https://[A-Za-z0-9.-]*zoom\.us/(?:j|my|w|s)/[^\s"'<>)\]]+"#,
        #"https://teams\.(?:microsoft|live)\.com/(?:l/meetup-join|meet)/[^\s"'<>)\]]+"#,
        #"https://meet\.google\.com/[a-z]{3}-[a-z]{4}-[a-z]{3}[^\s"'<>)\]]*"#,
        #"https://[A-Za-z0-9.-]*webex\.com/[^\s"'<>)\]]+"#,
        #"https://chime\.aws/[0-9]+"#,
        #"https://app\.slack\.com/huddle/[^\s"'<>)\]]+"#,
        #"https://(?:meet\.goto\.com|global\.gotomeeting\.com/join|gotomeet\.me)/[^\s"'<>)\]]+"#,
        #"https://whereby\.com/[^\s"'<>)\]]+"#,
    ]

    /// The first recognised meeting link, or nil.
    static func firstLink(in rawText: String) -> URL? {
        let text = rawText.replacingOccurrences(of: "&amp;", with: "&")
        var best: (location: Int, url: URL)?
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let range = NSRange(text.startIndex..., in: text)
            if let match = regex.firstMatch(in: text, range: range),
               let r = Range(match.range, in: text),
               let url = URL(string: String(text[r])) {
                if best == nil || match.range.location < best!.location {
                    best = (match.range.location, url)
                }
            }
        }
        return best?.url
    }
}

// MARK: - Phone dial-in

/// A phone number to join by, with an optional PIN.
struct PhoneDial: Equatable {
    /// The number as written, e.g. "+1 646-558-8656".
    let number: String
    /// Meeting PIN or passcode, if any.
    let pin: String?
    /// True for the Meet/Zoom/Teams dial-in, false for a number found in the location or invite.
    var isDialIn: Bool = false

    var display: String { pin.map { "\(number) · PIN \($0)" } ?? number }
    var kind: String { isDialIn ? "Dial-in" : "Phone" }

    /// Copies number + PIN, then hands the number to the Phone app through a tel: link.
    func call() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(dialString, forType: .string)
        if let url = telURL { NSWorkspace.shared.open(url) }
    }

    /// Number plus PIN in the form phones understand: "+16465588656,,123456#".
    var dialString: String {
        let digits = number.filter { $0.isNumber || $0 == "+" }
        return pin.map { "\(digits),,\($0)#" } ?? digits
    }

    var telURL: URL? {
        URL(string: "tel:" + dialString.replacingOccurrences(of: "#", with: "%23"))
    }
}

/// Finds a dial-in number in an event's location or invite text.
enum PhoneFinder {
    /// A number in the location wins; in the invite text, only numbers that look like a
    /// dial-in (start with + or "(", or follow words like "dial", "phone" or "call"),
    /// so meeting IDs aren't mistaken for phone numbers.
    static func find(location: String?, notes: String?) -> PhoneDial? {
        if let location, let hit = matches(in: location).first { return hit.dial }
        guard let notes else { return nil }
        let lower = notes.lowercased() as NSString
        for hit in matches(in: notes) {
            let first = hit.dial.number.first
            if first == "+" || first == "(" { return hit.dial }
            let start = max(0, hit.range.location - 40)
            let before = lower.substring(with: NSRange(location: start, length: hit.range.location - start))
            if ["dial", "phone", "call", "tel"].contains(where: { before.contains($0) }) { return hit.dial }
        }
        return nil
    }

    /// Every phone number Apple's data detector finds, with any ",,PIN#" suffix kept.
    private static func matches(in text: String) -> [(dial: PhoneDial, range: NSRange)] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.phoneNumber.rawValue)
        else { return [] }
        let ns = text as NSString
        return detector.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            guard let number = m.phoneNumber?.trimmingCharacters(in: .whitespaces),
                  number.filter(\.isNumber).count >= 7 else { return nil }
            // Zoom style "+16465588656,,812345678#": keep the PIN after the commas.
            var pin: String?
            let after = ns.substring(from: m.range.location + m.range.length)
            if after.hasPrefix(",") {
                let tail = after.drop { $0 == "," }
                let digits = tail.prefix { $0.isNumber }
                if digits.count >= 3 { pin = String(digits) }
            }
            return (PhoneDial(number: number, pin: pin), m.range)
        }
    }
}

/// Opens a join link the most direct way available.
enum MeetingOpener {
    /// Opens Zoom and Teams links straight in their apps when installed; everything else
    /// (including Google Meet, which has no Mac app) opens in the default browser.
    static func open(_ url: URL, provider: MeetingProvider?) {
        var candidates: [URL] = []
        switch provider {
        case .zoom: if let u = zoomAppURL(url) { candidates.append(u) }
        case .teams: if let u = teamsAppURL(url) { candidates.append(u) }
        default: break
        }
        for candidate in candidates where NSWorkspace.shared.urlForApplication(toOpen: candidate) != nil {
            NSWorkspace.shared.open(candidate)
            return
        }
        NSWorkspace.shared.open(url)
    }

    /// https://us02web.zoom.us/j/123456?pwd=abc  ->  zoommtg://us02web.zoom.us/join?action=join&confno=123456&pwd=abc
    private static func zoomAppURL(_ url: URL) -> URL? {
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = comps.host else { return nil }
        let parts = comps.path.split(separator: "/").map(String.init)
        guard parts.count >= 2, parts[0] == "j" else { return nil }
        var out = URLComponents()
        out.scheme = "zoommtg"
        out.host = host
        out.path = "/join"
        var items = [URLQueryItem(name: "action", value: "join"),
                     URLQueryItem(name: "confno", value: parts[1])]
        if let pwd = comps.queryItems?.first(where: { $0.name == "pwd" })?.value {
            items.append(URLQueryItem(name: "pwd", value: pwd))
        }
        out.queryItems = items
        return out.url
    }

    /// https://teams.microsoft.com/l/meetup-join/...  ->  msteams:/l/meetup-join/...
    private static func teamsAppURL(_ url: URL) -> URL? {
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        var s = "msteams:" + comps.percentEncodedPath
        if let q = comps.percentEncodedQuery { s += "?" + q }
        return URL(string: s)
    }
}

/// Turns event descriptions (often HTML pasted in by Zoom, Teams or Meet) into text.
enum NotesCleaner {
    /// The whole description as plain text (HTML removed), for the "Show details" view.
    static func full(_ raw: String?) -> String? {
        guard var s = raw, !s.isEmpty else { return nil }
        s = s.replacingOccurrences(of: #"<a [^>]*href="([^"]+)"[^>]*>([^<]*)</a>"#, with: "$2 ($1)",
                                   options: [.regularExpression, .caseInsensitive])
        s = stripHTML(s)
        s = s.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : String(s.prefix(6000))
    }

    /// Converts block tags to line breaks, list items to bullets, drops all other tags,
    /// and decodes the handful of HTML entities invites actually use.
    static func stripHTML(_ input: String) -> String {
        var s = input
        s = s.replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: #"</(p|div|li|h[1-6])>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: #"<li[^>]*>"#, with: "• ", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        let entities = ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&nbsp;": " "]
        for (k, v) in entities { s = s.replacingOccurrences(of: k, with: v) }
        return s
    }

    /// Turns an HTML-ish event description into a short plain-text snippet and drops the
    /// boilerplate dial-in blocks that Zoom, Teams and Meet paste in.
    static func clean(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        var s = stripHTML(raw)

        let markers = ["Microsoft Teams meeting", "Microsoft Teams Need help", "Join Zoom Meeting",
                       "Join with Google Meet", "-::~:~::", "────", "________________", "Join on your computer"]
        var cut = s.endIndex
        for m in markers {
            if let r = s.range(of: m, options: .caseInsensitive), r.lowerBound < cut { cut = r.lowerBound }
        }
        s = String(s[..<cut])

        let lines = s.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let joined = lines.joined(separator: "\n")
        guard !joined.isEmpty else { return nil }
        return String(joined.prefix(400))
    }
}
