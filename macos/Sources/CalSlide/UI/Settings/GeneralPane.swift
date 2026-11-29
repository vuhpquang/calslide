// UI/Settings/GeneralPane.swift — Settings → General: the interaction CalSlide opens with, the hours time
// slots show, week numbers. No "Launch at login": CalSlide is not a background app.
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
                Picker("From", selection: Binding(get: { hours.start },
                                                  set: { prefs.hourRange = prefs.hourRange.withStart($0) })) {
                    ForEach(hours.startOptions, id: \.self) { Text(HourLabel.text($0)).tag($0) }
                }
                Picker("To", selection: Binding(get: { hours.end },
                                                set: { prefs.hourRange = prefs.hourRange.withEnd($0) })) {
                    ForEach(hours.endOptions, id: \.self) { Text(HourLabel.text($0)).tag($0) }
                }
            } header: {
                Text("Time slots")
            } footer: {
                Text("With time slots on, these hours fill the height of the window. Fewer hours give each one more room.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Show week numbers", isOn: Binding(get: { prefs.weekNumbers }, set: { prefs.weekNumbers = $0 }))
            }
        }
        .formStyle(.grouped)
    }
}

/// "9:00 AM" / "09:00" for an hour of the day, in the user's locale; 24 is the end of the day.
enum HourLabel {
    static func text(_ hour: Int, locale: Locale = .autoupdatingCurrent, calendar: Calendar = .current) -> String {
        guard hour < 24 else { return String(localized: "End of day") }
        let date = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: hour)) ?? Date()
        return date.formatted(Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .hour(.defaultDigits(amPM: .abbreviated)).minute())
    }
}
