//
//  ReminderView.swift
//  On Deck
//
//  Everything you see on a reminder card, in SwiftUI: the live countdown, platform and
//  title, invite notes and details, times and progress bar, attendee list, the alarm
//  checkbox, and the Join / Call / Snooze / Dismiss buttons. Also the compact one-line
//  version used when several cards are stacked.
//
//  Build note: this project compiles with only Apple's Command Line Tools, which lack the
//  SwiftUI macro plugin. So views use `ObservableObject` + `@Published` (see HoverModel)
//  instead of `@State`, `@Observable` or `#Preview`.
//

import AppKit
import SwiftUI

/// The reminder card: frosted and rounded like Spotlight, turns red once the meeting starts.
///
///  ┌──────────────────────────────────────────────────────────────┐
///  │ [ Starts in 12:34 ]                                   2:00 PM │
///  │ ▶ Google Meet                                      to 2:30 PM │
///  │ Weekly sync                                 ───────────────── │
///  │ notes…                                      12 people         │
///  │ Show details ▾                              (A) Alex  (S) Sam │
///  │ ☑ Play 2-minute alarm                                         │
///  │ [Join Google Meet] [ Snooze | 2 min ▾ ]           [Dismiss]   │
///  └──────────────────────────────────────────────────────────────┘
struct ReminderView: View {
    @ObservedObject var model: ReminderViewModel
    @EnvironmentObject private var engine: ReminderEngine

    private let corner: CGFloat = 28
    private let sideColumnWidth: CGFloat = 250
    private let nameRowHeight: CGFloat = 24
    private let maxNameListHeight: CGFloat = 148

    var body: some View {
        // Re-renders every second so the countdown is always live.
        TimelineView(.periodic(from: .now, by: 1)) { context in
            if model.compact {
                compactCard(now: context.date)
            } else {
                card(now: context.date)
            }
        }
    }

    // MARK: - Summary card (stacked under the top card)

    /// One line: status, time, title, Join and ✕. Click anywhere else to open it full size.
    private func compactCard(now: Date) -> some View {
        let m = model.meeting
        let started = now >= m.start
        return HStack(spacing: 10) {
            Text(started ? Self.startedAgo(now.timeIntervalSince(m.start))
                         : "In \(Self.clock(m.start.timeIntervalSince(now)))")
                .font(.system(size: 12, weight: .bold).monospacedDigit())
                .foregroundStyle(started ? Color.white : m.tint)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(Capsule().fill((started ? Color.white : m.tint).opacity(started ? 0.24 : 0.15)))
            Text(Meeting.shortTime(m.start))
                .font(.callout.monospacedDigit())
                .foregroundStyle(started ? Color.white.opacity(0.85) : Color.secondary)
            Text(m.title)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            if m.joinURL != nil {
                Button {
                    engine.join(m)
                } label: {
                    Label("Join", systemImage: "video.fill").font(.caption.weight(.semibold))
                }
                .buttonStyle(PillButtonStyle(fill: started ? Color.white : m.tint,
                                             text: started ? Color.red : Color.white))
                .scaleEffect(0.85)
            }
            Button {
                engine.dismiss(m)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill((started ? Color.white : Color.primary).opacity(0.12)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Dismiss")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(width: ReminderPanelController.width, alignment: .leading)
        .foregroundStyle(started ? Color.white : Color.primary)
        .background {
            ZStack {
                VisualEffectBackground()
                Color(red: 0.86, green: 0.15, blue: 0.15).opacity(started ? 0.92 : 0)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(started ? 0.35 : 0.18), lineWidth: 1)
        }
        .contentShape(Rectangle())
        .onTapGesture { engine.expand(m.id) }
        .help("Click to open")
    }

    // MARK: - Full card

    /// The full card. Frosted glass before the meeting, solid red once it has started.
    private func card(now: Date) -> some View {
        let m = model.meeting
        let started = now >= m.start
        let secondary: Color = started ? Color.white.opacity(0.85) : Color.secondary

        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 20) {
                mainColumn(m, now: now, started: started, secondary: secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                sideColumn(m, now: now, started: started, secondary: secondary)
                    .frame(width: sideColumnWidth, alignment: .leading)
            }
            actions(m, now: now, started: started)
        }
        .padding(22)
        .frame(width: ReminderPanelController.width, alignment: .leading)
        .foregroundStyle(started ? Color.white : Color.primary)
        .background {
            ZStack {
                VisualEffectBackground()
                Color(red: 0.86, green: 0.15, blue: 0.15).opacity(started ? 0.92 : 0)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(Color.white.opacity(started ? 0.35 : 0.18), lineWidth: 1)
        }
        .animation(.easeInOut(duration: 0.8), value: started)
    }

    // MARK: - Left column: countdown, platform, title, notes

    private func mainColumn(_ m: Meeting, now: Date, started: Bool, secondary: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            countdownPill(m, now: now, started: started)

            if let platform = m.platformName {
                Label(platform, systemImage: "video.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(started ? Color.white : m.tint)
            }

            if let phone = m.phone {
                PhoneDialButton(phone: phone, started: started)
            }

            HStack(alignment: .top, spacing: 10) {
                if let url = m.calendarURL {
                    CalendarLinkButton(url: url, day: m.start, started: started)
                }
                Text(m.title)
                    .font(.system(size: 20, weight: .semibold))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 3)
            }

            if model.showDetails, let details = m.details {
                ScrollView(.vertical) {
                    Text(Self.linkified(details))
                        .font(.callout)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .frame(height: min(180, Self.estimatedHeight(details)))
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill((started ? Color.white : Color.primary).opacity(0.07)))
                .tint(started ? Color.white : Color.accentColor)
            } else if let notes = m.notes {
                Text(notes)
                    .font(.callout)
                    .foregroundStyle(secondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if m.details != nil {
                Button {
                    model.showDetails.toggle()
                    // Resize the card right away instead of on the next tick.
                    DispatchQueue.main.async { engine.tick() }
                } label: {
                    Label(model.showDetails ? "Hide details" : "Show details",
                          systemImage: model.showDetails ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(started ? Color.white : Color.accentColor)
            }
        }
    }

    /// Big live pill: "Starts in 12:34", then a pulsing "Started 3 min ago".
    @ViewBuilder
    private func countdownPill(_ m: Meeting, now: Date, started: Bool) -> some View {
        if started {
            let pulseOn = Int(now.timeIntervalSinceReferenceDate) % 2 == 0
            HStack(spacing: 8) {
                Circle()
                    .fill(Color.white)
                    .frame(width: 10, height: 10)
                    .opacity(pulseOn ? 1 : 0.3)
                    .animation(.easeInOut(duration: 0.9), value: pulseOn)
                Text(Self.startedAgo(now.timeIntervalSince(m.start)))
                    .font(.system(size: 18, weight: .bold).monospacedDigit())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Capsule().fill(Color.white.opacity(0.24)))
        } else {
            HStack(spacing: 6) {
                Text("Starts in")
                    .font(.system(size: 15, weight: .medium))
                Text(Self.clock(m.start.timeIntervalSince(now)))
                    .font(.system(size: 22, weight: .bold).monospacedDigit())
            }
            .foregroundStyle(m.tint)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Capsule().fill(m.tint.opacity(0.15)))
        }
    }

    // MARK: - Right column: times and participants

    /// Thin bar above the times showing how far into the meeting you are.
    private func meetingProgress(_ m: Meeting, now: Date) -> some View {
        let total = max(1, m.end.timeIntervalSince(m.start))
        let fraction = min(1, max(0, now.timeIntervalSince(m.start) / total))
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.25))
                Capsule().fill(Color.white)
                    .frame(width: max(6, geo.size.width * fraction))
            }
        }
        .frame(height: 6)
        .animation(.linear(duration: 1), value: fraction)
        .help("\(Int(fraction * 100))% of the way through")
    }


    /// Start and end time, duration, head count, and who's coming.
    private func sideColumn(_ m: Meeting, now: Date, started: Bool, secondary: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if started {
                meetingProgress(m, now: now)
            }
            // Time range keeps its full size (no shrink-to-fit); duration sits on its own line.
            VStack(alignment: .trailing, spacing: 2) {
                Text(m.timeRange)
                    .font(.system(size: 17, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Text(m.durationText)
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                    .foregroundColor(secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)

            if let calendarName = m.calendarName {
                HStack(spacing: 5) {
                    Circle()
                        .fill(started ? Color.white : (m.calendarColor ?? Color.secondary))
                        .frame(width: 8, height: 8)
                    Text(calendarName)
                        .font(.caption)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .foregroundStyle(secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .help("From the calendar \"\(calendarName)\"")
            }

            if m.peopleCount > 0 {
                Rectangle()
                    .fill((started ? Color.white : Color.primary).opacity(0.15))
                    .frame(height: 1)

                Text(Self.peopleLabel(m))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(secondary)

                if !m.attendees.isEmpty {
                    participantGrid(m, started: started)
                }
            }
        }
    }

    /// One column for up to 5 names, two columns beyond that; scrolls when it gets tall.
    private func participantGrid(_ m: Meeting, started: Bool) -> some View {
        let columnCount = m.attendees.count > 5 ? 2 : 1
        let rows = Int(ceil(Double(m.attendees.count) / Double(columnCount)))
        let contentHeight = CGFloat(rows) * (nameRowHeight + 4)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .leading), count: columnCount)

        let overflows = contentHeight > maxNameListHeight
        let visibleRows = Int(maxNameListHeight / (nameRowHeight + 4))
        let hiddenCount = max(0, m.attendees.count - visibleRows * columnCount)

        return VStack(alignment: .leading, spacing: 4) {
            ScrollView(.vertical) {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 4) {
                    ForEach(Array(m.attendees.enumerated()), id: \.offset) { _, person in
                        HStack(spacing: 6) {
                            Text(Self.initials(person.name))
                                .font(.system(size: 9, weight: .bold))
                                .frame(width: 20, height: 20)
                                .background(Circle().fill(
                                    started ? Color.white.opacity(0.25) : Self.avatarColor(person.name).opacity(0.22)))
                            Text(person.name)
                                .font(.system(size: 12, weight: person.isOrganizer ? .bold : .regular))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .frame(height: nameRowHeight)
                        .help(person.isOrganizer ? "\(person.name) (organizer)" : person.name)
                    }
                }
            }
            .scrollIndicators(overflows ? .visible : .hidden)
            .frame(height: min(contentHeight, maxNameListHeight))
            // Soft fade at the bottom edge so it's obvious more names are below.
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    if overflows {
                        LinearGradient(colors: [.black, .black.opacity(0.15)], startPoint: .top, endPoint: .bottom)
                            .frame(height: 28)
                    }
                }
            }

            if overflows {
                Label("Scroll for \(hiddenCount) more", systemImage: "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(started ? Color.white.opacity(0.85) : Color.secondary)
            }
        }
    }

    // MARK: - Bottom: alarm checkbox and buttons

    /// The alarm checkbox (until the start) and the row of buttons. Snooze only offers
    /// times that haven't passed yet, and greys out entirely when none are left.
    private func actions(_ m: Meeting, now: Date, started: Bool) -> some View {
        let snoozeOptions = SnoozeOption.allCases.filter {
            m.start.addingTimeInterval(-Double($0.rawValue) * 60) > now
        }
        let alarmPending = now < m.start

        return VStack(alignment: .leading, spacing: 12) {
            if alarmPending {
                Toggle(isOn: Binding(
                    get: { !engine.silenced.contains(m.id) },
                    set: { engine.setAlarm($0, for: m) }
                )) {
                    Text("Play 2-minute alarm").font(.callout)
                }
                .toggleStyle(.checkbox)
            }

            HStack(spacing: 10) {
                if m.joinURL != nil {
                    Button {
                        engine.join(m)
                    } label: {
                        Label(m.joinTitle, systemImage: "video.fill")
                    }
                    .buttonStyle(PillButtonStyle(fill: started ? Color.white : m.tint,
                                                 text: started ? Color.red : Color.white))
                }

                if let phone = m.phone {
                    Button {
                        phone.call()
                    } label: {
                        Label("Call", systemImage: "phone.fill")
                    }
                    .buttonStyle(PillButtonStyle(fill: started ? Color.white : Self.callColor,
                                                 text: started ? Self.callColor : Color.white))
                    .help("Call \(phone.display) in the Phone app")
                }

                Group {
                    // Always shown; greyed out once no snooze time is left.
                    let canSnooze = !started && !snoozeOptions.isEmpty
                    let choice = snoozeOptions.contains(model.snoozeChoice) ? model.snoozeChoice
                        : (snoozeOptions.first ?? model.snoozeChoice)
                    // Solid split button: "Snooze" (about 3/4) applies the chosen time;
                    // the "2 min" part on the right picks 2, 5 or 10 min before.
                    HStack(spacing: 0) {
                        Button {
                            engine.snooze(m, choice)
                        } label: {
                            Label("Snooze", systemImage: "moon.zzz.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .frame(width: 104, height: 34)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Rectangle()
                            .fill(Color.white.opacity(0.35))
                            .frame(width: 1, height: 20)

                        Menu {
                            ForEach(snoozeOptions) { option in
                                Button {
                                    model.snoozeChoice = option
                                } label: {
                                    if option == choice {
                                        Label(option.title, systemImage: "checkmark")
                                    } else {
                                        Text(option.title)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text("\(choice.rawValue) min")
                                    .font(.system(size: 12, weight: .semibold))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 9, weight: .bold))
                            }
                            .foregroundStyle(Color.white)
                            .frame(width: 58, height: 34)
                            .contentShape(Rectangle())
                        }
                        .menuStyle(.button)
                        .buttonStyle(.plain)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("Choose how long to snooze")
                    }
                    .background(Capsule().fill(canSnooze ? Self.snoozeColor : Color.gray.opacity(0.45)))
                    .clipShape(Capsule())
                    .opacity(canSnooze ? 1 : 0.6)
                    .disabled(!canSnooze)
                    .help(canSnooze ? "Snooze until the chosen time before the meeting"
                                    : "Too late to snooze: every snooze time has passed")
                }

                Spacer(minLength: 0)

                if engine.activeReminderCount > 1 {
                    // Split button: "Dismiss" for this card, ▾ for "Dismiss all".
                    HStack(spacing: 0) {
                        Button {
                            engine.dismiss(m)
                        } label: {
                            Text("Dismiss")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .padding(.leading, 16)
                                .padding(.trailing, 8)
                                .frame(height: 34)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        // Faint hairline only, so it reads as one button.
                        Rectangle()
                            .fill(Color.white.opacity(0.18))
                            .frame(width: 1, height: 14)

                        Menu {
                            Button("Dismiss all \(engine.activeReminderCount) reminders") {
                                engine.dismissAll()
                            }
                        } label: {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Color.white)
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .tint(Color.white)
                        .frame(width: 30, height: 34)
                        .contentShape(Rectangle())
                        .fixedSize()
                        .help("Dismiss all reminders")
                    }
                    .background(Capsule().fill(started ? Color.white.opacity(0.25) : Color.red))
                    .clipShape(Capsule())
                } else {
                    Button("Dismiss") {
                        engine.dismiss(m)
                    }
                    .buttonStyle(PillButtonStyle(fill: started ? Color.white.opacity(0.25) : Color.red,
                                                 text: Color.white))
                }
            }
        }
    }

    // MARK: - Formatting

    /// 754 s -> "12:34", 3_725 s -> "1:02:05".
    static func clock(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval.rounded(.down)))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    static let snoozeColor = Color(red: 0.98, green: 0.58, blue: 0.13)   // warm amber
    static let callColor = Color(red: 0.16, green: 0.68, blue: 0.33)     // phone green

    /// "Started just now", "Started 1 min ago", "Started 12 min ago", "Started 1 hr 5 min ago".
    static func startedAgo(_ interval: TimeInterval) -> String {
        let minutes = max(0, Int(interval / 60))
        if minutes < 1 { return "Started just now" }
        if minutes < 60 { return "Started \(minutes) min ago" }
        let h = minutes / 60, r = minutes % 60
        return r == 0 ? "Started \(h) hr ago" : "Started \(h) hr \(r) min ago"
    }

    /// "12 people", "Just you", and similar.
    static func peopleLabel(_ m: Meeting) -> String {
        var label = m.peopleCount == 1 ? "Just you" : "\(m.peopleCount) people"
        if m.youAreOrganizer { label += " · you organized" }
        return label
    }

    /// Makes URLs in the invite body clickable.
    static func linkified(_ text: String) -> AttributedString {
        var attributed = AttributedString(text)
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return attributed
        }
        let ns = text as NSString
        for match in detector.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard let url = match.url,
                  let range = Range(match.range, in: text),
                  let lower = AttributedString.Index(range.lowerBound, within: attributed),
                  let upper = AttributedString.Index(range.upperBound, within: attributed) else { continue }
            attributed[lower..<upper].link = url
        }
        return attributed
    }

    /// Rough height for the details box so short invites don't get a tall empty box.
    static func estimatedHeight(_ text: String) -> CGFloat {
        let lines = text.components(separatedBy: .newlines)
            .reduce(0) { $0 + max(1, Int(ceil(Double($1.count) / 55.0))) }
        return CGFloat(lines) * 17 + 20
    }

    /// "Alex Rivera" -> "AR"; "sam.lee@x.com" -> "SL".
    static func initials(_ name: String) -> String {
        let base = name.contains("@") ? String(name.split(separator: "@").first ?? "") : name
        let parts = base.split(whereSeparator: { $0 == " " || $0 == "." || $0 == "_" })
        let letters = parts.prefix(2).compactMap { $0.first }.map { String($0).uppercased() }
        return letters.isEmpty ? "?" : letters.joined()
    }

    /// A stable color per name, so the same person always gets the same avatar tint.
    static func avatarColor(_ name: String) -> Color {
        let palette: [Color] = [.blue, .purple, .pink, .orange, .teal, .green, .indigo]
        let sum = name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return palette[sum % palette.count]
    }
}

/// The rounded, solid buttons on the card.
struct PillButtonStyle: ButtonStyle {
    var fill: Color
    var text: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(text)
            .padding(.horizontal, 16)
            .frame(height: 34)
            .background(Capsule().fill(fill.opacity(configuration.isPressed ? 0.75 : 1)))
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// The frosted-glass material behind the card (the same family Spotlight uses).
struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

// MARK: - Google Calendar button

/// Hover state for small buttons (an ObservableObject instead of @State; see top of file).
final class HoverModel: ObservableObject {
    @Published var hovering = false
}

/// A small calendar icon in front of the title that opens the event in Google Calendar.
/// It lifts and fills with blue on hover so it reads as a button.
struct CalendarLinkButton: View {
    let url: URL
    let day: Date
    let started: Bool
    @StateObject private var hover = HoverModel()

    private static let googleBlue = Color(red: 0.26, green: 0.52, blue: 0.96)

    var body: some View {
        Button {
            NSWorkspace.shared.open(url)
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(hover.hovering ? Self.googleBlue.opacity(started ? 0.9 : 0.18)
                                         : (started ? Color.white.opacity(0.2) : Color.primary.opacity(0.07)))
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(hover.hovering ? Self.googleBlue : Color.primary.opacity(0.15), lineWidth: 1)
                calendarGlyph
            }
            .frame(width: 34, height: 34)
            .scaleEffect(hover.hovering ? 1.08 : 1)
            .shadow(color: .black.opacity(hover.hovering ? 0.2 : 0), radius: 4, y: 2)
            .animation(.easeOut(duration: 0.12), value: hover.hovering)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            hover.hovering = inside
            if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
        .help("Open in Google Calendar")
    }

    /// A tiny calendar page: blue header with white page and the day number.
    private var calendarGlyph: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(Self.googleBlue)
                .frame(height: 6)
            Text(String(Calendar.current.component(.day, from: day)))
                .font(.system(size: 11, weight: .bold).monospacedDigit())
                .foregroundStyle(Self.googleBlue)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.white)
        }
        .frame(width: 20, height: 20)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous)
            .strokeBorder(Self.googleBlue.opacity(0.6), lineWidth: 0.75))
    }
}

// MARK: - Phone dial-in chip

/// Green chip under the platform: "📞 Dial-in  +1 646-558-8656 · PIN 123456" (or "Phone"
/// for a number from the location). Clicking it calls, same as the Call button.
struct PhoneDialButton: View {
    let phone: PhoneDial
    let started: Bool
    @StateObject private var hover = HoverModel()

    var body: some View {
        let color = started ? Color.white : ReminderView.callColor
        Button {
            phone.call()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "phone.fill")
                    .font(.system(size: 11, weight: .semibold))
                Text(phone.kind)
                    .font(.subheadline.weight(.semibold))
                Text(phone.display)
                    .font(.subheadline.monospacedDigit())
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .foregroundStyle(color)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(color.opacity(hover.hovering ? 0.28 : 0.13)))
            .contentShape(Capsule())
            .animation(.easeOut(duration: 0.12), value: hover.hovering)
        }
        .buttonStyle(.plain)
        .onHover { inside in
            hover.hovering = inside
            if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
        .help("Call in the Phone app (number and PIN are also copied)")
    }
}
