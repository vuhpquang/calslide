// UI/Settings/AppearancePane.swift — Settings → Appearance (spec goals 14, 15, 17): the accent (preset
// swatches, the system accent, or any colour from the stock colour picker), the parts of today's highlight,
// the weekend shading and the year overview. Everything applies at once: the canvases redraw on change.
import AppKit
import SwiftUI

struct AppearancePane: View {
    let env: AppEnvironment

    var body: some View {
        let prefs = env.prefs
        let choice = prefs.accentChoice
        Form {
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
            Section {
                Toggle("Shade weekends", isOn: Binding(get: { prefs.shadeWeekends }, set: { prefs.shadeWeekends = $0 }))
                Toggle("Show year overview", isOn: Binding(get: { prefs.showOverview }, set: { prefs.showOverview = $0 }))
            }
        }
        .formStyle(.grouped)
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
