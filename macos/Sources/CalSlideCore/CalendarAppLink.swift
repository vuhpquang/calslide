import Foundation

/// The link that shows one event in Apple Calendar.
///
/// Undocumented, so it copies what EventKit itself makes for an event (`-[EKEvent showEventURLString]`, read on
/// macOS 27.3): `ical://occurrence/[<date>/]<calendarItemIdentifier>?method=show&options=more`. The identifier is
/// the local one: `calendarItemExternalIdentifier` is the server's id. Only an event with recurrence rules names
/// the date of its occurrence; a detached one (moved or edited on its own) doesn't.
public enum CalendarAppLink {
    /// - Parameters:
    ///   - occurrence: the original date of an occurrence of a repeating event, nil for a single event.
    ///   - timeZone: the event's own zone; nil when it has none (all-day and floating events, whose date is written
    ///     as the wall clock of `localTimeZone`).
    public static func url(itemID: String, occurrence: Date?, timeZone: TimeZone?,
                           localTimeZone: TimeZone = .current, host: String = Self.host) -> URL? {
        guard !itemID.isEmpty, let id = itemID.addingPercentEncoding(withAllowedCharacters: idCharacters) else { return nil }
        let date = occurrence.map { stamp($0, in: timeZone == nil ? localTimeZone : utc) + "/" } ?? ""
        return URL(string: "ical://\(host)/\(date)\(id)?method=show&options=more")
    }

    /// macOS 26 keeps the `ekevent` host CalSlide has always used: what EventKit makes there hasn't been checked.
    public static var host: String {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 ? "occurrence" : "ekevent"
    }

    private static let utc = TimeZone(secondsFromGMT: 0) ?? .gmt
    private static let idCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))

    /// `yyyyMMdd'T'HHmmss'Z'` of `date` in `zone`.
    private static func stamp(_ date: Date, in zone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(format: "%04d%02d%02dT%02d%02d%02dZ", c.year ?? 0, c.month ?? 0, c.day ?? 0,
                      c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
    }
}
