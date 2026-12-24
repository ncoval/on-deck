//
//  MenuContentView.swift
//  On Deck
//
//  The window that opens from the menu bar bell: sign-in, the "Coming up" list with
//  per-event alert checkboxes, the calendar picker (own and shared calendars), and all
//  settings (alarm volume, volume ramp, alert hours, open at login), plus Test reminder,
//  Refresh, Stop alarm and Quit.
//

import ServiceManagement
import SwiftUI

/// The window that opens from the bell in the menu bar.
struct MenuContentView: View {
    @EnvironmentObject private var auth: GoogleAuth
    @EnvironmentObject private var engine: ReminderEngine
    @AppStorage(PrefKeys.onlyWithOthers) private var onlyWithOthers = false
    @AppStorage(PrefKeys.chimeVolume) private var chimeVolume = 0.7
    @AppStorage(PrefKeys.raiseVolume) private var raiseVolume = true
    @AppStorage(PrefKeys.raiseVolumeTarget) private var raiseTarget = 0.75
    @AppStorage(PrefKeys.raiseVolumeSeconds) private var raiseSeconds = 10.0
    @AppStorage(PrefKeys.restoreVolume) private var restoreVolume = true
    // Plain ObservableObject instead of @State: the Command Line Tools can't expand the
    // @State macro in the newest SDKs.
    @StateObject private var ui = MenuState()
    @ObservedObject private var tones = ToneLibrary.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "bell.badge.fill").foregroundStyle(.tint)
                Text("On Deck").font(.headline)
                Spacer()
                if engine.isSyncing { ProgressView().controlSize(.small) }
            }

            Divider()

            if !Config.isConfigured {
                Text("Add your Google client ID and secret in Config.swift, then rebuild. See SETUP.md.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if !auth.isSignedIn {
                signIn
            } else {
                upcoming
                Divider()
                calendarsSection
            }

            if let error = ui.localError ?? engine.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            Toggle("Only meetings with other people or a link", isOn: $onlyWithOthers)
                .onChange(of: onlyWithOthers) { _, _ in
                    Task { await engine.sync() }
                }

            HStack(spacing: 8) {
                Text("Alarm volume").font(.callout)
                Slider(value: $chimeVolume, in: 0...1)
                Button {
                    engine.previewChime()
                } label: {
                    Image(systemName: "play.circle")
                }
                .buttonStyle(.borderless)
                .help("Play the alarm once through, as it will ring")
            }

            toneSection

            Toggle("Raise Mac volume when the alarm starts", isOn: $raiseVolume)
            if raiseVolume {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text("Up to").font(.callout)
                        Slider(value: $raiseTarget, in: 0.2...1, step: 0.05)
                        Text("\(Int((raiseTarget * 100).rounded()))%")
                            .font(.callout.monospacedDigit())
                            .frame(width: 40, alignment: .trailing)
                    }
                    HStack(spacing: 8) {
                        Text("Over").font(.callout)
                        Slider(value: $raiseSeconds, in: 10...120, step: 5)
                        Text(Self.rampLabel(raiseSeconds))
                            .font(.callout.monospacedDigit())
                            .lineLimit(1)
                            .fixedSize()
                            .frame(minWidth: 56, alignment: .trailing)
                    }
                    Toggle("Put my volume back afterwards", isOn: $restoreVolume)
                        .font(.callout)
                }
                .padding(.leading, 20)
            }

            AlertHoursSettings(onChange: { engine.alertHoursChanged() })

            Toggle("Open at login", isOn: $ui.launchAtLogin)
                .onChange(of: ui.launchAtLogin) { _, on in
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        ui.localError = nil
                    } catch {
                        ui.localError = "Open at login: \(error.localizedDescription)"
                    }
                    ui.launchAtLogin = SMAppService.mainApp.status == .enabled
                }

            Divider()

            if engine.isRinging {
                Button {
                    engine.stopAlarm()
                } label: {
                    Label("Stop alarm", systemImage: "speaker.slash.fill")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .tint(.red)
                .buttonStyle(.borderedProminent)
            }

            HStack {
                Button("Test reminder") { engine.showTestReminder() }
                    .help("Shows a fake meeting starting in 2 min 15 s")
                Button("Refresh") { Task { await engine.sync() } }
                    .disabled(!auth.isSignedIn)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }

            if auth.isSignedIn {
                Button("Sign out\(auth.email.map { " (\($0))" } ?? "")") { auth.signOut() }
                    .buttonStyle(.link)
                    .font(.caption)
            }
        }
        .padding(16)
        .frame(width: 360)
        // New files in the tones folder appear on their own (the folder is watched);
        // this also catches anything missed while the menu was closed.
        .onAppear { tones.reload() }
        .onDisappear { tones.stopPreview() }
    }

    /// The alarm tone picker: every tone has a play button to preview it before you
    /// choose it. Your own tones come from the tones folder, which is watched.
    private var toneSection: some View {
        let selected = tones.selectedTone
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                ui.showTones.toggle()
                if !ui.showTones { tones.stopPreview() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: ui.showTones ? "chevron.down" : "chevron.right")
                        .font(.caption.weight(.bold))
                        .frame(width: 12)
                    Text("Alarm sound").font(.callout.weight(.semibold))
                    Spacer()
                    Text(selected?.name ?? "Built-in phrase")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if ui.showTones {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(tones.tones) { tone in
                            toneRow(tone, isSelected: tone.id == selected?.id)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: min(5, CGFloat(tones.tones.count)) * 26 + 4)   // 5 rows; more scroll
                .scrollIndicators(tones.tones.count > 5 ? .visible : .hidden)

                if tones.tones.count > 5 {
                    Text("Scroll for \(tones.tones.count - 5) more")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 12) {
                    Button("Add tone…") {
                        if let added = tones.addTonesWithPanel() { tones.select(added) }
                    }
                    Button("Open tones folder") { tones.openFolder() }
                    Spacer()
                    Link("Get more free tones", destination: ToneLibrary.moreTonesURL)
                }
                .buttonStyle(.link)
                .font(.caption)

                Text("Drop audio files (MP3, M4A, WAV, AIFF) into the tones folder and they appear here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// One tone: a play/stop preview button, its name, and a checkmark if chosen.
    /// Clicking the name chooses it.
    private func toneRow(_ tone: Tone, isSelected: Bool) -> some View {
        let previewing = tones.previewingID == tone.id
        return HStack(spacing: 8) {
            Button {
                tones.togglePreview(tone, volume: Float(chimeVolume))
            } label: {
                Image(systemName: previewing ? "stop.circle.fill" : "play.circle")
                    .foregroundStyle(previewing ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.borderless)
            .help(previewing ? "Stop" : "Preview \(tone.name)")

            Button {
                tones.select(tone)
            } label: {
                HStack(spacing: 6) {
                    Text(tone.name).font(.callout).lineLimit(1)
                    if tone.isCustom {
                        Text("yours")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.secondary.opacity(0.15)))
                    }
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark").foregroundStyle(.tint)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(height: 24)
        .contextMenu {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([tone.url]) }
        }
    }

    /// Shown until a Google account is connected.
    private var signIn: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Connect your Google Calendar to get meeting reminders.")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack {
                Button {
                    Task {
                        ui.localError = nil
                        do {
                            try await auth.signIn()
                        } catch AuthError.cancelled {
                            // user cancelled; nothing to show
                        } catch {
                            ui.localError = error.localizedDescription
                        }
                    }
                } label: {
                    Label(auth.isSigningIn ? "Finish in your browser…" : "Sign in with Google",
                          systemImage: "person.crop.circle.badge.checkmark")
                }
                .buttonStyle(.borderedProminent)
                .disabled(auth.isSigningIn)

                if auth.isSigningIn {
                    Button("Cancel") { auth.cancelSignIn() }
                }
            }
        }
    }

    /// Pick which calendars On Deck watches: your own and the ones shared with you.
    private var calendarsSection: some View {
        let watchedCount = engine.calendars.filter { engine.isSelected($0) }.count
        let mine = engine.calendars.filter { $0.isMine }
        let shared = engine.calendars.filter { !$0.isMine }

        return VStack(alignment: .leading, spacing: 6) {
            Button {
                ui.showCalendars.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: ui.showCalendars ? "chevron.down" : "chevron.right")
                        .font(.caption.weight(.bold))
                        .frame(width: 12)
                    Text("Calendars").font(.callout.weight(.semibold))
                    Spacer()
                    if !engine.calendars.isEmpty {
                        Text("\(watchedCount) of \(engine.calendars.count) on")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if ui.showCalendars {
                if let error = engine.calendarListError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if engine.calendars.isEmpty && engine.calendarListError == nil {
                    Text("Loading your calendars…").font(.caption).foregroundStyle(.secondary)
                }
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 4) {
                        calendarGroup("My calendars", mine)
                        calendarGroup("Shared with me", shared)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: min(240, CGFloat(engine.calendars.count) * 24 + 48))
            }
        }
    }

    @ViewBuilder
    /// One labelled group of calendar checkboxes. Free/busy-only calendars are listed
    /// but disabled, since they carry no meeting details.
    private func calendarGroup(_ title: String, _ list: [CalendarInfo]) -> some View {
        if !list.isEmpty {
            Text(title.uppercased())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 4)
            ForEach(list) { calendar in
                Toggle(isOn: Binding(
                    get: { engine.isSelected(calendar) },
                    set: { engine.setCalendar(calendar, watched: $0) }
                )) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Color.fromHex(calendar.colorHex) ?? Color.secondary)
                            .frame(width: 9, height: 9)
                        Text(calendar.name).lineLimit(1).truncationMode(.middle)
                        if !calendar.canReadEvents {
                            Text("free/busy only").foregroundStyle(.secondary)
                        }
                    }
                    .font(.callout)
                }
                .toggleStyle(.checkbox)
                .disabled(!calendar.canReadEvents)
                .help(calendar.canReadEvents ? calendar.name
                      : "You can only see free/busy for this calendar, so there are no meeting details to remind you about.")
            }
        }
    }

    /// Short so it never truncates: "10s", "45s", "1m", "1m 30s", "2m".
    static func rampLabel(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        if s < 60 { return "\(s)s" }
        return s % 60 == 0 ? "\(s / 60)m" : "\(s / 60)m \(s % 60)s"
    }

    /// "Coming up": meetings in the chosen range, grouped by day.
    private var upcoming: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("COMING UP")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $ui.range) {
                    ForEach(UpcomingRange.allCases) { r in Text(r.title).tag(r) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .fixedSize()
            }
            let cutoff = Date().addingTimeInterval(ui.range.seconds)
            let list = engine.upcoming.filter { $0.start < cutoff }
            if list.isEmpty {
                Text("No meetings coming up.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                // Scrolls inside a fixed height, so a long week doesn't stretch the menu.
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 8) {
                        upcomingRows(list)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.trailing, 6)
                }
                .frame(height: min(280, CGFloat(list.count) * 42 + CGFloat(Self.dayCount(list)) * 22))
            }
            if let last = engine.lastSync {
                Text("Updated \(last.formatted(date: .omitted, time: .shortened))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    /// How many day headers the list will show (used to size the scroll area).
    private static func dayCount(_ list: [Meeting]) -> Int {
        Set(list.map { Calendar.current.startOfDay(for: $0.start) }).count
    }

    /// "TODAY", "TOMORROW", or "MONDAY, DEC 22".
    private static func dayTitle(_ day: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return "TODAY" }
        if cal.isDateInTomorrow(day) { return "TOMORROW" }
        return day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()).uppercased()
    }

    @ViewBuilder
    private func upcomingRows(_ list: [Meeting]) -> some View {
        ForEach(Array(list.enumerated()), id: \.element.id) { index, m in
            let day = Calendar.current.startOfDay(for: m.start)
            if index == 0 || Calendar.current.startOfDay(for: list[index - 1].start) != day {
                Text(Self.dayTitle(day))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.top, index == 0 ? 0 : 4)
            }
            upcomingRow(m)
        }
    }

    @ViewBuilder
    /// One meeting: time, calendar color, title, reminder status, and an alert checkbox.
    /// Muted or out-of-hours meetings are dimmed.
    private func upcomingRow(_ m: Meeting) -> some View {
                let on = engine.alertsOn(m)
                let inHours = engine.inAlertHours(m)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(m.start, style: .time)
                        .font(.callout.monospacedDigit())
                        .frame(width: 66, alignment: .leading)
                    Circle()
                        .fill(m.calendarColor ?? Color.secondary)
                        .frame(width: 9, height: 9)
                        .help(m.calendarName ?? "Your main calendar")
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(m.title).font(.callout).lineLimit(1)
                            if m.isRecurring {
                                Image(systemName: "repeat")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .help("Repeating event")
                            }
                        }
                        Text((!on ? (m.isRecurring ? "Alerts off for this series" : "Alert off")
                              : !inHours ? "Outside alert hours"
                              : "Reminder at \(m.remindAt.formatted(date: .omitted, time: .shortened))")
                             + (m.calendarName.map { " · \($0)" } ?? ""))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Toggle("", isOn: Binding(
                        get: { engine.alertsOn(m) },
                        set: { engine.setAlerts($0, for: m) }
                    ))
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                    .help(m.isRecurring ? "Untick to turn off reminders and alarms for every event in this series"
                                        : "Untick to turn off the reminder and alarm for this event")
                }
                .opacity(on && inHours ? 1 : 0.5)
    }
}

/// The 24 hours / 3 days / Week switch above the list.
enum UpcomingRange: String, CaseIterable, Identifiable {
    case day, threeDays, week
    var id: String { rawValue }
    var title: String {
        switch self {
        case .day: return "24 hours"
        case .threeDays: return "3 days"
        case .week: return "Week"
        }
    }
    var seconds: TimeInterval {
        switch self {
        case .day: return 86_400
        case .threeDays: return 3 * 86_400
        case .week: return 7 * 86_400
        }
    }
}

/// The menu's transient UI state (an ObservableObject because @State isn't available
/// with the Command Line Tools; see ReminderView.swift).
final class MenuState: ObservableObject {
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var localError: String?
    @Published var showCalendars = false
    @Published var showTones = false
    @Published var range: UpcomingRange = .day
}
