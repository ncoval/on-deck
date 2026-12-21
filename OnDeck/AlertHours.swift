//
//  AlertHours.swift
//  On Deck
//
//  "Working hours" for reminders. Meetings that start outside the chosen days and times
//  get no card and no alarm (they still appear, dimmed, in the menu list). Includes the
//  small settings block shown in the bell menu.
//

import SwiftUI

extension PrefKeys {
    static let alertHoursOn = "alertHoursOn"
    /// Weekdays as digits, Calendar style: 1 = Sunday … 7 = Saturday. "23456" = Mon–Fri.
    static let alertDays = "alertDays"
    static let alertStartMinutes = "alertStartMinutes"
    static let alertEndMinutes = "alertEndMinutes"
}

/// When reminders are allowed. Default: Monday–Friday, 8:00 AM to 6:00 PM, judged by the
/// meeting's start time (a meeting starting at 6:00 PM or later is outside). Turn it off
/// to get alerts at any time.
enum AlertHours {
    /// Registered at launch in OnDeckApp.swift.
    static let defaults: [String: Any] = [
        PrefKeys.alertHoursOn: true,
        PrefKeys.alertDays: "23456",
        PrefKeys.alertStartMinutes: 8 * 60,
        PrefKeys.alertEndMinutes: 18 * 60,
    ]

    /// True if a meeting starting at `date` may alert. Always true when the feature is off.
    static func allows(_ date: Date) -> Bool {
        let d = UserDefaults.standard
        guard d.bool(forKey: PrefKeys.alertHoursOn) else { return true }
        let cal = Calendar.current
        let weekday = cal.component(.weekday, from: date)
        guard (d.string(forKey: PrefKeys.alertDays) ?? "").contains(String(weekday)) else { return false }
        let minutes = cal.component(.hour, from: date) * 60 + cal.component(.minute, from: date)
        let start = d.integer(forKey: PrefKeys.alertStartMinutes)
        let end = d.integer(forKey: PrefKeys.alertEndMinutes)
        if start <= end { return minutes >= start && minutes < end }
        return minutes >= start || minutes < end   // overnight window, e.g. 10 PM–2 AM
    }
}

/// The settings block in the bell menu.
struct AlertHoursSettings: View {
    @AppStorage(PrefKeys.alertHoursOn) private var on = true
    @AppStorage(PrefKeys.alertDays) private var days = "23456"
    @AppStorage(PrefKeys.alertStartMinutes) private var startMinutes = 8 * 60
    @AppStorage(PrefKeys.alertEndMinutes) private var endMinutes = 18 * 60
    var onChange: () -> Void = {}

    /// Mon first, the way a work week reads.
    private let order: [(Int, String)] = [(2, "M"), (3, "T"), (4, "W"), (5, "T"), (6, "F"), (7, "S"), (1, "S")]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Only alert during set hours", isOn: $on)
                .onChange(of: on) { _, _ in onChange() }
            if on {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 4) {
                        ForEach(order, id: \.0) { day, letter in
                            let isOn = days.contains(String(day))
                            Button {
                                if isOn { days.removeAll { $0 == Character(String(day)) } }
                                else { days.append(String(day)) }
                                onChange()
                            } label: {
                                Text(letter)
                                    .font(.caption.weight(.semibold))
                                    .frame(width: 24, height: 24)
                                    .foregroundStyle(isOn ? Color.white : Color.primary)
                                    .background(Circle().fill(isOn ? Color.accentColor : Color.primary.opacity(0.1)))
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    HStack(spacing: 6) {
                        Text("From").font(.callout)
                        DatePicker("", selection: timeBinding($startMinutes), displayedComponents: .hourAndMinute)
                            .labelsHidden()
                        Text("to").font(.callout)
                        DatePicker("", selection: timeBinding($endMinutes), displayedComponents: .hourAndMinute)
                            .labelsHidden()
                    }
                }
                .padding(.leading, 20)
            }
        }
    }

    /// Adapts a "minutes since midnight" setting to the `Date` a `DatePicker` expects.
    private func timeBinding(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(bySettingHour: minutes.wrappedValue / 60,
                                      minute: minutes.wrappedValue % 60, second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                minutes.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0)
                onChange()
            }
        )
    }
}
