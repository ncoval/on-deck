//
//  ReminderEngine.swift
//  On Deck
//
//  The brain of the app. A one-second timer calls `tick()`, which looks at every known
//  meeting and decides three things from scratch each time:
//
//    • which reminder cards should be on screen (and in what stacking order),
//    • whether the alarm sound should be playing,
//    • whether the Mac should be kept from idle-sleeping.
//
//  Because the decision is recomputed every second instead of driven by scheduled
//  one-off timers, the app recovers on its own from sleep, clock changes, calendar
//  edits and relaunches. User actions (Dismiss, Snooze, Join, the alarm checkbox) only
//  change state and then call `tick()` again.
//
//  Google Calendar is re-read every `Config.syncInterval` seconds, on wake, and whenever
//  the calendar selection changes.
//
//  Life of one reminder:
//    remindAt ──► card drops in ──► start − 2 min: alarm loops ──► start: card turns red,
//    alarm stops ──► stays until Join / Dismiss (or is skipped if it was never shown and
//    the meeting is more than `Config.lateGraceSeconds` old).
//

import AppKit
import Combine
import Foundation
import os

/// Snooze targets, in minutes before the meeting starts.
enum SnoozeOption: Int, CaseIterable, Identifiable {
    case twoMinutes = 2
    case fiveMinutes = 5
    case tenMinutes = 10

    var id: Int { rawValue }
    var title: String { "\(rawValue) minutes before" }
}

/// Decides, once a second, which reminder cards should be on screen and whether the
/// chime should be playing. Re-reads Google Calendar every few minutes and on wake.
@MainActor
final class ReminderEngine: ObservableObject {
    @Published private(set) var meetings: [Meeting] = []
    @Published private(set) var lastSync: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var isSyncing = false
    /// Meeting ids whose "Play 2-minute alarm" box is unchecked.
    @Published private(set) var silenced: Set<String> = []
    /// Cards on screen; drives the badge on the menu bar bell.
    @Published private(set) var activeReminderCount = 0
    /// True while the alarm sound is playing.
    @Published private(set) var isRinging = false
    /// Events or whole repeating series you've turned alerts off for (from the menu).
    @Published private(set) var mutedKeys: Set<String> =
        Set(UserDefaults.standard.stringArray(forKey: PrefKeys.mutedAlerts) ?? [])
    /// Everything in your Google calendar list (own + shared with you).
    @Published private(set) var calendars: [CalendarInfo] = []
    @Published private(set) var calendarListError: String?
    /// Calendar ids to watch. "primary" stands for your main calendar.
    @Published private(set) var selectedCalendarIDs: Set<String>

    let auth: GoogleAuth
    private let chime = ChimePlayer(tone: ToneLibrary.shared.selectedTone)
    private let volumeRamp = VolumeRamp()
    /// One window per visible card, keyed by meeting id.
    private var panels: [String: ReminderPanelController] = [:]
    /// Top-to-bottom stacking order of the cards.
    private var panelOrder: [String] = []
    /// The card the user clicked to expand; otherwise the newest meeting is on top.
    private var focusedID: String?
    /// Meeting id → meeting end. Persisted so a relaunch doesn't bring cards back.
    private var dismissed: [String: Date] = [:]
    /// Meeting id → when the card may come back.
    private var snoozedUntil: [String: Date] = [:]
    /// Fake meetings from "Test reminder"; they go through the same logic as real ones.
    private var testMeetings: [Meeting] = []
    /// Set by the ▶︎ button next to the volume slider to play the alarm briefly.
    private var previewChimeUntil: Date?
    private var resyncRequested = false
    private var tickTimer: Timer?
    private var syncTimer: Timer?
    private var appNapActivity: NSObjectProtocol?
    private var stayAwakeActivity: NSObjectProtocol?
    private var observers: [NSObjectProtocol] = []
    private var cancellables = Set<AnyCancellable>()

    init(auth: GoogleAuth) {
        self.auth = auth
        let saved = UserDefaults.standard.stringArray(forKey: PrefKeys.selectedCalendars)
        selectedCalendarIDs = Set(saved ?? ["primary"])
        loadDismissed()

        // Self-test for stacking, no clicks needed: `open -a "On Deck" --args --test-stack`
        // shows two test cards, logs their frames, then dismisses both (before any alarm).
        if CommandLine.arguments.contains("--test-stack") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                self?.showTestReminder()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.showTestReminder() }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
                guard let self else { return }
                for id in self.panelOrder {
                    Logger(subsystem: "OnDeck", category: "stack").notice("OnDeck stack: \(id, privacy: .public) \(self.panels[id]?.debugDescription ?? "missing", privacy: .public)")
                }
                self.dismissAll()
            }
        }

        // Keep timers precise (no App Nap) without stopping the Mac from sleeping.
        appNapActivity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep,
            reason: "On Deck reminders need on-time timers")

        let tick = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        tick.tolerance = 0.2
        RunLoop.main.add(tick, forMode: .common)
        tickTimer = tick

        let sync = Timer(timeInterval: Config.syncInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.sync() }
        }
        sync.tolerance = 10
        RunLoop.main.add(sync, forMode: .common)
        syncTimer = sync

        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
                await self?.sync()
            }
        })
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
                self?.panels.values.forEach { $0.bringToFront() }
            }
        })

        auth.$isSignedIn
            .removeDuplicates()
            .sink { [weak self] signedIn in
                Task { @MainActor in
                    if signedIn {
                        await self?.sync()
                    } else {
                        self?.meetings = []
                        self?.tick()
                    }
                }
            }
            .store(in: &cancellables)
    }

    /// Meetings that haven't ended yet, for the menu.
    var upcoming: [Meeting] {
        let now = Date()
        return meetings.filter { $0.end > now }
    }

    // MARK: - Sync

    /// Re-reads the calendar list and the watched calendars, then re-evaluates.
    /// Errors keep the last good meeting list so reminders keep working offline.
    func sync() async {
        guard auth.isSignedIn else { return }
        // A change made mid-sync (e.g. ticking a calendar) triggers one more pass afterwards.
        guard !isSyncing else { resyncRequested = true; return }
        isSyncing = true
        defer {
            isSyncing = false
            if resyncRequested {
                resyncRequested = false
                Task { await self.sync() }
            }
        }
        do {
            await refreshCalendarList()
            var list = try await CalendarAPI.upcomingMeetings(auth: auth, calendars: watchedCalendars,
                                                              allCalendars: calendars)
            if UserDefaults.standard.bool(forKey: PrefKeys.onlyWithOthers) {
                list = list.filter { !$0.attendees.isEmpty || $0.joinURL != nil }
            }
            meetings = list
            lastSync = Date()
            lastError = nil
        } catch {
            if (error as? URLError)?.code == .notConnectedToInternet {
                lastError = "Offline. Using the last calendar I fetched."
            } else {
                lastError = error.localizedDescription
            }
        }
        tick()
    }

    // MARK: - Calendar choice

    /// Whether a calendar is ticked in the menu.
    func isSelected(_ calendar: CalendarInfo) -> Bool {
        selectedCalendarIDs.contains(calendar.id) || (calendar.isPrimary && selectedCalendarIDs.contains("primary"))
    }

    /// Ticks or unticks a calendar, saves the choice, and re-syncs.
    func setCalendar(_ calendar: CalendarInfo, watched: Bool) {
        if watched {
            selectedCalendarIDs.insert(calendar.id)
        } else {
            selectedCalendarIDs.remove(calendar.id)
            if calendar.isPrimary { selectedCalendarIDs.remove("primary") }
        }
        UserDefaults.standard.set(Array(selectedCalendarIDs), forKey: PrefKeys.selectedCalendars)
        Task { await sync() }
    }

    /// The calendars to read. Falls back to your main calendar if the list isn't available.
    private var watchedCalendars: [CalendarInfo] {
        if calendars.isEmpty {
            return selectedCalendarIDs.contains("primary")
                ? [CalendarInfo(id: "primary", name: "Main calendar", isPrimary: true, accessRole: "owner", colorHex: nil)]
                : []
        }
        return calendars.filter { isSelected($0) }
    }

    private func refreshCalendarList() async {
        do {
            calendars = try await CalendarAPI.listCalendars(auth: auth)
            calendarListError = nil
        } catch {
            calendarListError = error.localizedDescription
        }
    }

    // MARK: - The once-a-second decision

    /// Re-evaluates everything. Cheap enough to run every second, and safe to call
    /// any extra number of times (after every user action, on wake, on unlock).
    func tick() {
        let now = Date()
        let all = meetings + testMeetings
        let ids = Set(all.map(\.id))

        // Meetings that were deleted or moved: drop their cards.
        for id in Array(panels.keys) where !ids.contains(id) { closePanel(id) }

        var ring = false
        var holdAwake = false
        var needsRelayout = false

        for m in all {
            if dismissed[m.id] != nil || !alertsAllowed(m) { closePanel(m.id); continue }
            if let until = snoozedUntil[m.id], now < until { closePanel(m.id); continue }

            if panels[m.id] == nil {
                let due = now >= m.remindAt || snoozedUntil[m.id] != nil
                let tooLate = now > m.start.addingTimeInterval(Config.lateGraceSeconds)
                if due && !tooLate { showPanel(for: m) }
            } else if panels[m.id]?.update(meeting: m) == true {
                needsRelayout = true
            }

            guard panels[m.id] != nil, now < m.start else { continue }
            holdAwake = true
            if now >= m.start.addingTimeInterval(-Config.chimeLeadSeconds), !silenced.contains(m.id) {
                ring = true
            }
        }

        if let until = previewChimeUntil {
            if now < until { ring = true } else { previewChimeUntil = nil }
        }

        _ = needsRelayout
        relayout()   // cheap: cards already in place don't move

        chime.volume = Float(UserDefaults.standard.double(forKey: PrefKeys.chimeVolume))
        // Picks up a new choice in the tone picker (a no-op when it hasn't changed).
        let tone = ToneLibrary.shared.selectedTone
        if tone?.id != chime.toneID { chime.use(tone) }
        if ring { volumeRamp.begin() } else { volumeRamp.end() }
        if ring { chime.start() } else { chime.stop() }
        if isRinging != ring { isRinging = ring }
        setStayAwake(holdAwake || ring)

        if activeReminderCount != panels.count { activeReminderCount = panels.count }
    }

    // MARK: - Actions from the card

    /// With the "2-minute alarm" box checked and more than 2 minutes to go, Dismiss only
    /// hides the card: it drops back in at 2 minutes before, with the alarm.
    /// Otherwise (box unchecked, or the alarm is already due) Dismiss is final.
    func dismiss(_ m: Meeting) {
        let alarmAt = m.start.addingTimeInterval(-Config.chimeLeadSeconds)
        if !silenced.contains(m.id), Date() < alarmAt {
            snoozedUntil[m.id] = alarmAt
            closePanel(m.id)
            tick()
            return
        }
        dismissForGood(m)
    }

    /// Closes the card and makes sure it never comes back for this meeting.
    func dismissForGood(_ m: Meeting) {
        dismissed[m.id] = m.end
        saveDismissed()
        snoozedUntil[m.id] = nil
        silenced.remove(m.id)
        testMeetings.removeAll { $0.id == m.id }
        closePanel(m.id)
        tick()
    }

    /// Closes every open card for good and stops the alarm.
    func dismissAll() {
        let all = meetings + testMeetings
        for id in Array(panels.keys) {
            dismissed[id] = all.first { $0.id == id }?.end ?? Date().addingTimeInterval(3600)
            snoozedUntil[id] = nil
            silenced.remove(id)
            closePanel(id)
        }
        testMeetings.removeAll { dismissed[$0.id] != nil }
        saveDismissed()
        tick()
    }

    /// Opens the meeting link (in the Zoom/Teams app when possible) and closes the card.
    /// Opens the meeting and closes its card for good. Any other open cards get out of the
    /// way so you can join in peace, without being lost:
    /// - one whose 2-minute alarm is still ahead hides and comes back at that mark, with the bell;
    /// - one already inside its 2 minutes hides silently and comes back at its start time;
    /// - one that has already started is closed, since you chose to join this one instead.
    func join(_ m: Meeting) {
        if let url = m.joinURL { MeetingOpener.open(url, provider: m.provider) }
        let now = Date()
        let all = meetings + testMeetings
        for id in Array(panels.keys) where id != m.id {
            guard let other = all.first(where: { $0.id == id }) else { continue }
            let alarmAt = other.start.addingTimeInterval(-Config.chimeLeadSeconds)
            if now < alarmAt {
                snoozedUntil[id] = alarmAt
            } else if now < other.start {
                silenced.insert(id)
                snoozedUntil[id] = other.start
            } else {
                dismissed[id] = other.end
                snoozedUntil[id] = nil
                silenced.remove(id)
            }
            closePanel(id)
        }
        saveDismissed()
        dismissForGood(m)
    }

    /// Hides the card until the chosen number of minutes before the start.
    func snooze(_ m: Meeting, _ option: SnoozeOption) {
        let until = m.start.addingTimeInterval(-Double(option.rawValue) * 60)
        guard until > Date() else { return }
        snoozedUntil[m.id] = until
        closePanel(m.id)
        tick()
    }

    /// False when the user unticked this event (or its series) in the menu.
    func alertsOn(_ m: Meeting) -> Bool { !mutedKeys.contains(m.muteKey) }

    /// Inside your alert hours (test reminders always are).
    func inAlertHours(_ m: Meeting) -> Bool { m.id.hasPrefix("test-") || AlertHours.allows(m.start) }

    /// Both checks a meeting must pass to show a card or ring.
    func alertsAllowed(_ m: Meeting) -> Bool { alertsOn(m) && inAlertHours(m) }

    /// Alert hours changed in the menu.
    func alertHoursChanged() {
        objectWillChange.send()
        tick()
    }

    /// The checkbox in the menu's list: off = no card and no alarm for this event, or for
    /// every event in its series when it repeats.
    func setAlerts(_ on: Bool, for m: Meeting) {
        if on { mutedKeys.remove(m.muteKey) } else { mutedKeys.insert(m.muteKey) }
        UserDefaults.standard.set(Array(mutedKeys), forKey: PrefKeys.mutedAlerts)
        tick()
    }

    /// The "2-minute alarm" checkbox on the card. `silenced` holds the unchecked ones.
    func setAlarm(_ on: Bool, for m: Meeting) {
        if on { silenced.remove(m.id) } else { silenced.insert(m.id) }
        tick()
    }

    // MARK: - Menu actions

    /// Emergency off switch: silences every pending alarm (cards stay up).
    func stopAlarm() {
        for m in meetings + testMeetings where panels[m.id] != nil || snoozedUntil[m.id] != nil {
            silenced.insert(m.id)
        }
        previewChimeUntil = nil
        tick()
        chime.stop()
        volumeRamp.end()
    }

    /// A fake meeting starting in 2 min 15 s: the card drops in now, the chime starts
    /// 15 seconds later, and the card turns red at the start time.
    func showTestReminder() {
        testMeetings.append(.sample(startingIn: 135))
        tick()
    }

    /// Plays the alarm for a few seconds so the user can judge the volume.
    /// The play button next to Alarm volume: rings the real alarm (volume ramp included)
    /// for one full pass of the chosen tone, at least 6.5 s.
    func previewChime() {
        previewChimeUntil = Date().addingTimeInterval(max(6.5, chime.duration + 0.3))
        tick()
    }

    // MARK: - Cards

    /// A new card goes on top as the full card; any others shrink to one-line summaries
    /// below it.
    private func showPanel(for m: Meeting) {
        let controller = ReminderPanelController(meeting: m, engine: self)
        panels[m.id] = controller
        focusedID = m.id
        arrange()
        controller.present(atOffset: offsetOf(m.id))
        relayout(except: m.id)
        settleLayout()
    }

    /// SwiftUI can take a moment to redraw a card after it shrinks or grows, so
    /// re-stack once more shortly after any change.
    private func settleLayout() {
        for delay in [0.05, 0.3] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self else { return }
                for p in self.panels.values { p.remeasure() }
                self.relayout()
            }
        }
    }

    /// Lifts a card away and closes the gap it leaves in the stack.
    private func closePanel(_ id: String) {
        guard let controller = panels.removeValue(forKey: id) else { return }
        if focusedID == id { focusedID = nil }
        controller.dismissAnimated()
        arrange()
        relayout()
        settleLayout()
    }

    /// Clicking a summary card makes it the full card at the top.
    func expand(_ id: String) {
        guard panels[id] != nil, focusedID != id else { return }
        focusedID = id
        arrange()
        relayout()
        settleLayout()
        panels[id]?.bringToFront()
    }

    /// Order: the focused card (or else the latest meeting) first and full size, then the
    /// rest as summaries, newest first. One card alone is always full size.
    private func arrange() {
        let byNewest = panels.keys.sorted {
            (panels[$0]?.meetingStart ?? .distantPast) > (panels[$1]?.meetingStart ?? .distantPast)
        }
        let top = focusedID.flatMap { panels[$0] != nil ? $0 : nil } ?? byNewest.first
        panelOrder = (top.map { [$0] } ?? []) + byNewest.filter { $0 != top }
        for id in panelOrder { panels[id]?.setCompact(panelOrder.count > 1 && id != top) }
    }

    /// Distance from the top of the stack to this card's top edge.
    private func offsetOf(_ id: String) -> CGFloat {
        var y: CGFloat = 0
        for other in panelOrder {
            if other == id { return y }
            if let p = panels[other] { y += p.height + ReminderPanelController.spacing }
        }
        return y
    }

    /// Moves every card to its slot in `panelOrder`. `skip` is a card that's mid drop-in
    /// animation and already knows where it's going.
    private func relayout(except skip: String? = nil) {
        var y: CGFloat = 0
        for id in panelOrder {
            guard let p = panels[id] else { continue }
            if id != skip { p.move(toOffset: y) }
            y += p.height + ReminderPanelController.spacing
        }
    }

    // MARK: - Keeping the Mac awake while a reminder is pending

    /// Holds an idle-sleep assertion while a reminder is pending so the alarm can fire
    /// even if nobody touches the Mac. (A closed lid still sleeps; that's macOS.)
    private func setStayAwake(_ on: Bool) {
        if on, stayAwakeActivity == nil {
            stayAwakeActivity = ProcessInfo.processInfo.beginActivity(
                options: [.idleSystemSleepDisabled, .userInitiated],
                reason: "A meeting reminder is pending")
        } else if !on, let activity = stayAwakeActivity {
            ProcessInfo.processInfo.endActivity(activity)
            stayAwakeActivity = nil
        }
    }

    // MARK: - Persistence of dismissals (so a relaunch doesn't re-show them)

    private func loadDismissed() {
        let raw = UserDefaults.standard.dictionary(forKey: PrefKeys.dismissed) as? [String: Double] ?? [:]
        let cutoff = Date().addingTimeInterval(-86_400)
        dismissed = raw.mapValues { Date(timeIntervalSince1970: $0) }.filter { $0.value > cutoff }
    }

    private func saveDismissed() {
        let cutoff = Date().addingTimeInterval(-86_400)
        let raw = dismissed.filter { $0.value > cutoff }.mapValues { $0.timeIntervalSince1970 }
        UserDefaults.standard.set(raw, forKey: PrefKeys.dismissed)
    }
}
