//
//  CalendarAPI.swift
//  On Deck
//
//  Talks to the Google Calendar REST API (v3) and turns raw events into `Meeting` values.
//  This is where the product rules for "what deserves a reminder" live: which events are
//  skipped, which reminder time is used, where the join link and dial-in come from, and
//  how the same meeting on several calendars is merged into one.
//

import Foundation

// MARK: - Google Calendar API response types

// These mirror only the fields On Deck reads. Everything is optional because Google
// omits fields freely depending on the event type and your access level.

private struct EventsResponse: Decodable {
    let items: [GEvent]?
    let defaultReminders: [GReminder]?
    let summary: String?
}

private struct GReminder: Decodable {
    let method: String?
    let minutes: Int
}

private struct GReminders: Decodable {
    let useDefault: Bool?
    let overrides: [GReminder]?
}

private struct GTime: Decodable {
    let dateTime: Date?
    let date: String?
}

private struct GAttendee: Decodable {
    let email: String?
    let displayName: String?
    let organizer: Bool?
    let isSelf: Bool?
    let resource: Bool?
    let responseStatus: String?

    enum CodingKeys: String, CodingKey {
        case email, displayName, organizer, resource, responseStatus
        case isSelf = "self"
    }
}

private struct GPerson: Decodable {
    let email: String?
    let displayName: String?
}

private struct GEntryPoint: Decodable {
    let entryPointType: String?
    let uri: String?
    let label: String?
    let pin: String?
}

private struct GConference: Decodable {
    let entryPoints: [GEntryPoint]?
}

private struct GEvent: Decodable {
    let id: String
    let iCalUID: String?
    let status: String?
    let summary: String?
    let description: String?
    let location: String?
    let hangoutLink: String?
    let htmlLink: String?
    let eventType: String?
    let start: GTime
    let end: GTime
    let attendees: [GAttendee]?
    let organizer: GPerson?
    let recurringEventId: String?
    let reminders: GReminders?
    let conferenceData: GConference?
}

private struct CalendarListResponse: Decodable {
    let items: [GCalendar]?
    let nextPageToken: String?
}

private struct GCalendar: Decodable {
    let id: String
    let summary: String?
    let summaryOverride: String?
    let primary: Bool?
    let accessRole: String?
    let backgroundColor: String?
    let hidden: Bool?
}

/// One calendar from the user's Google calendar list (their own or shared with them).
struct CalendarInfo: Identifiable, Equatable {
    let id: String
    let name: String
    let isPrimary: Bool
    /// "owner", "writer", "reader" or "freeBusyReader".
    let accessRole: String
    let colorHex: String?

    var isMine: Bool { isPrimary || accessRole == "owner" }
    /// Free/busy-only calendars have no titles or details, so they can't be used.
    var canReadEvents: Bool { accessRole != "freeBusyReader" }
}

/// Calendar API failures, worded for the menu.
enum CalendarError: LocalizedError {
    case unauthorized
    case needsNewPermission
    case http(Int, String)

    var errorDescription: String? {
        switch self {
        case .unauthorized: return "Google rejected the sign-in. Please sign in again."
        case .needsNewPermission:
            return "On Deck needs permission to see your calendar list. Sign out and sign in again from this menu."
        case .http(let code, let body):
            if let data = body.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let err = json["error"] as? [String: Any],
               let message = err["message"] as? String {
                return "Google Calendar error \(code): \(message.prefix(200))"
            }
            return "Google Calendar error \(code)."
        }
    }
}

// MARK: - Fetching

@MainActor
enum CalendarAPI {
    /// Every calendar in the user's list, own calendars first, then shared ones, A–Z.
    static func listCalendars(auth: GoogleAuth) async throws -> [CalendarInfo] {
        var all: [CalendarInfo] = []
        var pageToken: String?
        repeat {
            var comps = URLComponents(string: "https://www.googleapis.com/calendar/v3/users/me/calendarList")!
            var items = [URLQueryItem(name: "maxResults", value: "250"),
                         URLQueryItem(name: "showHidden", value: "true")]
            if let pageToken { items.append(URLQueryItem(name: "pageToken", value: pageToken)) }
            comps.queryItems = items
            let data = try await get(comps.url!, auth: auth, isCalendarList: true)
            let page = try JSONDecoder().decode(CalendarListResponse.self, from: data)
            all += (page.items ?? []).map { c in
                CalendarInfo(id: c.id,
                             name: c.summaryOverride ?? c.summary ?? c.id,
                             isPrimary: c.primary == true,
                             accessRole: c.accessRole ?? "reader",
                             colorHex: c.backgroundColor)
            }
            pageToken = page.nextPageToken
        } while pageToken != nil

        return all.sorted { a, b in
            if a.isPrimary != b.isPrimary { return a.isPrimary }
            if a.isMine != b.isMine { return a.isMine }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    /// Timed events from the chosen calendars, from 1 hour ago to `Config.lookaheadHours`
    /// ahead. The same meeting showing up on several calendars is listed once.
    ///
    /// `allCalendars` is your whole calendar list. An event that belongs to one of those
    /// calendars which you haven't ticked (its organizer, or a guest, is that calendar)
    /// is left out, even when it also shows up on a calendar you did tick, such as your
    /// main one. Such events are also labelled with their home calendar's name and color.
    static func upcomingMeetings(auth: GoogleAuth, calendars: [CalendarInfo],
                                 allCalendars: [CalendarInfo] = []) async throws -> [Meeting] {
        let watchedIDs = Set(calendars.map { $0.id.lowercased() })
        var byID: [String: CalendarInfo] = [:]
        for c in allCalendars { byID[c.id.lowercased()] = c }
        let context = CalendarContext(watchedIDs: watchedIDs, byID: byID)
        var merged: [String: Meeting] = [:]
        var firstError: Error?
        var anySucceeded = false

        for calendar in calendars where calendar.canReadEvents {
            do {
                let meetings = try await events(in: calendar, auth: auth, context: context)
                anySucceeded = true
                for m in meetings {
                    // Prefer the copy from your own calendar (it has your RSVP and reminders).
                    if let existing = merged[m.id], existing.calendarIsMine, !m.calendarIsMine { continue }
                    merged[m.id] = m
                }
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        if !anySucceeded, let firstError { throw firstError }
        return merged.values.sorted { $0.start < $1.start }
    }

    /// How far ahead to read, so the menu can show the next 24 hours, 3 days or week.
    /// Reminders still only fire for what's coming up.
    static let fetchDays: Double = 7

    /// Lookup tables shared by every calendar fetched in one sync.
    struct CalendarContext {
        let watchedIDs: Set<String>
        let byID: [String: CalendarInfo]
    }

    /// One calendar's events from an hour ago to `fetchDays` ahead, expanded so each
    /// instance of a repeating event is its own item (`singleEvents=true`).
    private static func events(in calendar: CalendarInfo, auth: GoogleAuth,
                               context: CalendarContext) async throws -> [Meeting] {
        let now = Date()
        let iso = ISO8601DateFormatter()
        var pathAllowed = CharacterSet.urlPathAllowed
        pathAllowed.remove(charactersIn: "/#?")
        let encodedID = calendar.id.addingPercentEncoding(withAllowedCharacters: pathAllowed) ?? calendar.id
        var comps = URLComponents(string: "https://www.googleapis.com/calendar/v3/calendars/\(encodedID)/events")!
        comps.queryItems = [
            URLQueryItem(name: "timeMin", value: iso.string(from: now.addingTimeInterval(-3600))),
            URLQueryItem(name: "timeMax", value: iso.string(from: now.addingTimeInterval(Self.fetchDays * 86_400))),
            URLQueryItem(name: "singleEvents", value: "true"),
            URLQueryItem(name: "orderBy", value: "startTime"),
            URLQueryItem(name: "maxResults", value: "250"),
        ]
        let data = try await get(comps.url!, auth: auth, isCalendarList: false)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            let plain = ISO8601DateFormatter()
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = plain.date(from: string) ?? fractional.date(from: string) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Bad date: \(string)")
        }
        let decoded = try decoder.decode(EventsResponse.self, from: data)
        let defaults = decoded.defaultReminders ?? []
        let myEmail = auth.email?.lowercased()
        return (decoded.items ?? []).compactMap {
            makeMeeting($0, calendar: calendar, defaultReminders: defaults, myEmail: myEmail, context: context)
        }
    }

    /// GET with one retry after refreshing the access token.
    private static func get(_ url: URL, auth: GoogleAuth, isCalendarList: Bool) async throws -> Data {
        for attempt in 0..<2 {
            let token = try await auth.validAccessToken()
            var req = URLRequest(url: url)
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.timeoutInterval = 30
            let (data, response) = try await URLSession.shared.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401, attempt == 0 {
                auth.invalidateAccessToken()
                continue
            }
            if status == 401 { throw CalendarError.unauthorized }
            if status == 403, isCalendarList,
               let body = String(data: data, encoding: .utf8),
               body.localizedCaseInsensitiveContains("insufficient") {
                throw CalendarError.needsNewPermission
            }
            guard (200..<300).contains(status) else {
                throw CalendarError.http(status, String(data: data, encoding: .utf8) ?? "")
            }
            return data
        }
        throw CalendarError.unauthorized
    }

    /// Turns one Google event into a `Meeting`, or nil when it shouldn't remind you:
    /// cancelled, all-day, declined by you, Focus time / Out of office / Working location /
    /// birthday blocks, or tied to a calendar you've unticked.
    private static func makeMeeting(_ e: GEvent, calendar: CalendarInfo,
                                    defaultReminders: [GReminder], myEmail: String?,
                                    context: CalendarContext) -> Meeting? {
        guard e.status != "cancelled",
              let start = e.start.dateTime,          // all-day events have only `date`; skip them
              let end = e.end.dateTime else { return nil }
        if let type = e.eventType, ["workingLocation", "outOfOffice", "focusTime", "birthday"].contains(type) {
            return nil
        }
        let attendees = e.attendees ?? []

        // Which of your calendars this event really belongs to: the organizer, or a guest,
        // that is one of your shared/secondary calendars (…@group.calendar.google.com, never
        // a person's own calendar). If that calendar is turned off, skip the event.
        let linkedIDs = ([e.organizer?.email] + attendees.map(\.email))
            .compactMap { $0?.lowercased() }
            .filter { id in
                id != calendar.id.lowercased() && id != myEmail
                    && id.hasSuffix("calendar.google.com") && context.byID[id] != nil
            }
        if linkedIDs.contains(where: { !context.watchedIDs.contains($0) }) { return nil }
        let home = linkedIDs.first.flatMap { context.byID[$0] } ?? calendar

        // "You" = your Google account; on your main calendar also the attendee Google marks as self.
        func isMe(_ a: GAttendee) -> Bool {
            if let myEmail, let email = a.email?.lowercased(), email == myEmail { return true }
            return calendar.isPrimary && a.isSelf == true
        }
        if attendees.contains(where: { isMe($0) && $0.responseStatus == "declined" }) { return nil }
        // On a shared calendar, skip events that calendar's owner declined.
        if !calendar.isPrimary, attendees.contains(where: { $0.isSelf == true && $0.responseStatus == "declined" }) {
            return nil
        }

        let people = attendees.filter { $0.resource != true }
        let others = people
            .filter { !isMe($0) }
            .sorted { ($0.organizer == true ? 0 : 1) < ($1.organizer == true ? 0 : 1) }
        let named = others.compactMap { a -> Attendee? in
            let name = (a.displayName?.isEmpty == false ? a.displayName : a.email) ?? ""
            return name.isEmpty ? nil : Attendee(name: name, isOrganizer: a.organizer == true)
        }
        let youOrganize = people.contains { isMe($0) && $0.organizer == true }

        var joinURL: URL?
        var provider: MeetingProvider?
        if let video = e.conferenceData?.entryPoints?.first(where: { $0.entryPointType == "video" }),
           let uri = video.uri, let url = URL(string: uri) {
            joinURL = url
        } else if let hangout = e.hangoutLink, let url = URL(string: hangout) {
            joinURL = url
        } else {
            for text in [e.location, e.description].compactMap({ $0 }) {
                if let url = MeetingLinkFinder.firstLink(in: text) { joinURL = url; break }
            }
        }
        if let joinURL { provider = MeetingProvider.from(url: joinURL) }

        // Phone: the conference dial-in first, then a number in the location or the invite.
        var phone: PhoneDial?
        if let dial = e.conferenceData?.entryPoints?.first(where: { $0.entryPointType == "phone" }),
           let uri = dial.uri {
            let number = uri.replacingOccurrences(of: "tel:", with: "")
            phone = PhoneDial(number: dial.label ?? number, pin: dial.pin, isDialIn: true)
        } else {
            phone = PhoneFinder.find(location: e.location, notes: NotesCleaner.full(e.description))
        }

        // iCalUID is shared by every copy of a meeting, so it merges duplicates across calendars.
        return Meeting(
            id: "\(e.iCalUID ?? e.id)@\(Int(start.timeIntervalSince1970))",
            title: (e.summary?.isEmpty == false ? e.summary! : "(No title)"),
            start: start,
            end: end,
            reminderMinutes: reminderMinutes(for: e, defaults: defaultReminders),
            attendees: named,
            peopleCount: people.count,
            youAreOrganizer: youOrganize,
            notes: NotesCleaner.clean(e.description),
            details: NotesCleaner.full(e.description),
            joinURL: joinURL,
            provider: provider,
            calendarName: home.isPrimary ? nil : home.name,
            calendarColorHex: home.colorHex,
            calendarIsMine: calendar.isMine,
            calendarURL: Self.eventPageURL(e.htmlLink, email: myEmail),
            phone: phone,
            seriesKey: e.recurringEventId == nil ? nil : (e.iCalUID ?? e.recurringEventId)
        )
    }

    /// The event's Google Calendar page. `authuser` makes it open in the right Google
    /// account when several are signed in to the browser.
    private static func eventPageURL(_ link: String?, email: String?) -> URL? {
        guard let link, var parts = URLComponents(string: link) else { return nil }
        if let email {
            var items = parts.queryItems ?? []
            items.append(URLQueryItem(name: "authuser", value: email))
            parts.queryItems = items
        }
        return parts.url
    }

    /// The event's own popup reminder (earliest one if several), else the calendar default,
    /// else 15 minutes. Capped at `Config.maxReminderMinutes`.
    private static func reminderMinutes(for e: GEvent, defaults: [GReminder]) -> Int {
        let list: [GReminder]
        if e.reminders?.useDefault ?? true {
            list = defaults
        } else {
            list = e.reminders?.overrides ?? []
        }
        let popups = list.filter { $0.method == "popup" }
        let chosen = (popups.isEmpty ? list : popups).map(\.minutes).max() ?? Config.defaultReminderMinutes
        return min(max(chosen, 0), Config.maxReminderMinutes)
    }
}
