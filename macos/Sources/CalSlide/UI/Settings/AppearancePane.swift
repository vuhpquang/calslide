// UI/Settings/AppearancePane.swift — Settings → Appearance (spec goals 14, 15, 17): the accent (preset
// swatches, the system accent, or any colour from the stock colour picker), the parts of today's highlight,
// the weekend shading and the year overview. Everything applies at once: the canvases redraw on change.
import AppKit
import CalSlideCore
import SwiftUI

struct AppearancePane: View {
    let env: AppEnvironment

    var body: some View {
        let prefs = env.prefs
        let choice = prefs.accentChoice
        Form {
            Section {
                Picker("Appearance", selection: Binding(get: { prefs.appearance }, set: { prefs.appearance = $0 })) {
                    Text("System").tag(AppearanceMode.system)
                    Text("Light").tag(AppearanceMode.light)
                    Text("Dark").tag(AppearanceMode.dark)
                }
                .pickerStyle(.segmented)
            }
            Section {
                LabeledContent("Accent color") {
                    HStack(spacing: Theme.Space.s) {
                        ForEach(AccentChoice.presets, id: \.self) { option in
                            AccentSwatch(choice: option, selected: option == choice) { prefs.accentChoice = option }
                        }
                        // The system accent sits apart: it isn't CalSlide's colour but whatever macOS uses.
                        Divider().frame(height: Theme.Size.accentSwatch)
                        AccentSwatch(choice: .system, selected: choice == .system) { prefs.accentChoice = .system }
                    }
                }
                ColorPicker(selection: Binding(
                    get: { Color(nsColor: choice.colors().light) },
                    set: { prefs.accentChoice = .custom(AccentChoice.hex(NSColor($0))) }),
                            supportsOpacity: false) {
                    Text(choice.isCustom ? "Custom color (in use)" : "Custom color")
                }
            } footer: {
                Text("Marks today, the visible span in the year overview and the selected toolbar buttons. A very pale or very dark custom color is adjusted in Light and Dark Mode so it stays easy to see.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Border", isOn: Binding(get: { prefs.todayBorder }, set: { prefs.todayBorder = $0 }))
                Toggle("Background", isOn: Binding(get: { prefs.todayBackground }, set: { prefs.todayBackground = $0 }))
                Toggle("Date badge", isOn: Binding(get: { prefs.todayBadge }, set: { prefs.todayBadge = $0 }))
            } header: {
                Text("Today")
            } footer: {
                Text("Without the badge, today's date is written in the accent color.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            WorkingTimeSection(env: env)
            Section {
                Toggle("Show year overview", isOn: Binding(get: { prefs.showOverview }, set: { prefs.showOverview = $0 }))
            }
        }
        .formStyle(.grouped)
    }
}

/// Settings → Appearance → Working time: the work days, the hours and the two washes they drive.
private struct WorkingTimeSection: View {
    let env: AppEnvironment

    var body: some View {
        let prefs = env.prefs
        let calendar = env.indexer.calendar
        let first = prefs.effectiveFirstWeekday(system: calendar.firstWeekday)
        // Weekdays in the first-day-of-week order (Calendar weekdays 1 = Sunday … 7 = Saturday).
        let weekdays = (0..<7).map { (first - 1 + $0) % 7 + 1 }
        Section {
            LabeledContent("Work days") {
                HStack(spacing: Theme.Space.xs) {
                    ForEach(weekdays, id: \.self) { day in
                        Toggle(calendar.shortStandaloneWeekdaySymbols[day - 1], isOn: Binding(
                            get: { prefs.workDays.contains(day) },
                            set: { on in
                                if on { prefs.workDays.insert(day) } else { prefs.workDays.remove(day) }
                            }))
                            .toggleStyle(.button)
                            .help(calendar.standaloneWeekdaySymbols[day - 1])
                            .accessibilityLabel(calendar.standaloneWeekdaySymbols[day - 1])
                    }
                }
            }
            Picker("From", selection: Binding(get: { prefs.workStart }, set: { start in
                prefs.workingTime = WorkingTime(days: prefs.workDays, start: start,
                                                end: max(prefs.workEnd, start + WorkingTime.step))
            })) {
                ForEach(Array(stride(from: 0, through: 1440 - WorkingTime.step, by: WorkingTime.step)), id: \.self) { m in
                    Text(Self.label(m, prefs: prefs, calendar: calendar)).tag(m)
                }
            }
            Picker("To", selection: Binding(get: { prefs.workEnd }, set: { end in
                prefs.workingTime = WorkingTime(days: prefs.workDays, start: min(prefs.workStart, end - WorkingTime.step),
                                                end: end)
            })) {
                ForEach(Array(stride(from: WorkingTime.step, through: 1440, by: WorkingTime.step)), id: \.self) { m in
                    Text(Self.label(m, prefs: prefs, calendar: calendar)).tag(m)
                }
            }
            Toggle("Shade days off", isOn: Binding(get: { prefs.shadeWeekends }, set: { prefs.shadeWeekends = $0 }))
            Toggle("Shade hours outside working time",
                   isOn: Binding(get: { prefs.shadeOffHours }, set: { prefs.shadeOffHours = $0 }))
        } header: {
            Text("Working time")
        } footer: {
            Text("Days that aren't work days are days off. Shading hours needs Time slots on.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    /// "9:30" / "9:30 AM" / "09:30" for `minutes` after midnight, in the chosen time format; the end of the
    /// day (24:00) reads "Midnight", not the next day's 00:00.
    private static func label(_ minutes: Int, prefs: Prefs, calendar: Calendar) -> String {
        if minutes >= 1440 { return String(localized: "Midnight") }
        let midnight = calendar.startOfDay(for: Date())
        let date = calendar.date(byAdding: .minute, value: minutes, to: midnight) ?? midnight
        return prefs.timeFormat.formatter(calendar: calendar).string(from: date)
    }
}

/// One accent choice as a round swatch; the chosen one carries a dot. A button, so it is keyboard reachable.
private struct AccentSwatch: View {
    let choice: AccentChoice
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(choice.color)
                .overlay(Circle().strokeBorder(Color(nsColor: .separatorColor), lineWidth: Theme.Size.gridLine))
                .overlay {
                    if selected {
                        Circle()
                            .fill(Color(nsColor: Self.dotColor(choice)))
                            .frame(width: Theme.Size.accentSwatchDot, height: Theme.Size.accentSwatchDot)
                    }
                }
                .frame(width: Theme.Size.accentSwatch, height: Theme.Size.accentSwatch)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(choice.title)
        .accessibilityLabel(choice.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private static func dotColor(_ choice: AccentChoice) -> NSColor {
        let on = choice.onAccent()
        return NSColor(name: nil) { Theme.isDark($0) ? on.dark : on.light }
    }
}

extension AccentChoice {
    var isCustom: Bool {
        if case .custom = self { return true }
        return false
    }
}
