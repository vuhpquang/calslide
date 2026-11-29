// UI/Settings/GeneralPane.swift — Settings → General: the interaction CalSlide opens with, what it shows on
// launch, the first day of the week, the time format, the hours time slots show, week numbers. No "Launch at
// login": CalSlide is not a background app.
import CalSlideCore
import SwiftUI

struct GeneralPane: View {
    let env: AppEnvironment

    var body: some View {
        let prefs = env.prefs
        let hours = prefs.hourRange
        Form {
            Section {
                Picker("Interaction", selection: Binding(
                    get: { prefs.interaction },
                    set: { env.timeline.setInteraction($0); prefs.interactionChosen = true })) {
                    Text("Slide").tag(Interaction.slide)
                    Text("Click").tag(Interaction.click)
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("Slide opens the day under the pointer as you move across the days. Click keeps the days still: hover a day to see its events, click it to open it.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Section {
                Picker("On launch, show", selection: Binding(get: { prefs.launchShows }, set: { prefs.launchShows = $0 })) {
                    Text("This month").tag(LaunchShows.thisMonth)
                    Text("Where I left off").tag(LaunchShows.lastPlace)
                }
                Picker("First day of week", selection: Binding(get: { prefs.firstWeekday },
                                                               set: { prefs.firstWeekday = $0 })) {
                    ForEach(Prefs.firstWeekdayChoices, id: \.self) { Text(Self.weekdayTitle($0)).tag($0) }
                }
                Picker("Time format", selection: Binding(get: { prefs.timeFormat }, set: { prefs.timeFormat = $0 })) {
                    Text("System").tag(TimeFormat.system)
                    Text("12-hour").tag(TimeFormat.h12)
                    Text("24-hour").tag(TimeFormat.h24)
                }
                Toggle("Show week numbers", isOn: Binding(get: { prefs.weekNumbers }, set: { prefs.weekNumbers = $0 }))
            }
            Section {
                Picker("From", selection: Binding(get: { hours.start },
                                                  set: { prefs.hourRange = prefs.hourRange.withStart($0) })) {
                    ForEach(hours.startOptions, id: \.self) { Text(HourLabel.text($0, format: prefs.timeFormat)).tag($0) }
                }
                Picker("To", selection: Binding(get: { hours.end },
                                                set: { prefs.hourRange = prefs.hourRange.withEnd($0) })) {
                    ForEach(hours.endOptions, id: \.self) { Text(HourLabel.text($0, format: prefs.timeFormat)).tag($0) }
                }
            } header: {
                Text("Time slots")
            } footer: {
                Text("With time slots on, these hours fill the height of the window. Fewer hours give each one more room (at least 4). You can also drag the handles in the hour gutter, or use View → Hour Range.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    /// "System (Monday)", "Monday", "Sunday", "Saturday".
    static func weekdayTitle(_ choice: Int, calendar: Calendar = .autoupdatingCurrent) -> String {
        let names = calendar.weekdaySymbols
        guard choice != 0 else {
            return String(localized: "System (\(names[calendar.firstWeekday - 1]))")
        }
        return names[choice - 1]
    }
}

/// "9:00 AM" / "09:00" for an hour of the day, in the chosen time format; 24 is the end of the day.
enum HourLabel {
    static func text(_ hour: Int, format: TimeFormat, calendar: Calendar = .autoupdatingCurrent) -> String {
        guard hour < 24 else { return String(localized: "End of day") }
        let date = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: hour)) ?? Date()
        return format.formatter(calendar: calendar).string(from: date)
    }
}
