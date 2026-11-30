import XCTest
@testable import CalSlideCore

final class HighlightTests: XCTestCase {
    private func makeIndexer(_ tz: String) -> DayIndexer {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: tz)!
        return DayIndexer(calendar: cal)
    }

    private func cd(_ s: String) -> CalendarDate { CalendarDate(string: s)! }

    func testCalendarDateParsesAndPrints() {
        let d = cd("2026-12-09")
        XCTAssertEqual(d.year, 2026)
        XCTAssertEqual(d.month, 12)
        XCTAssertEqual(d.day, 9)
        XCTAssertEqual(d.string, "2026-12-09")
        XCTAssertNil(CalendarDate(string: "2026-13-01"))
        XCTAssertNil(CalendarDate(string: "2026-02-30"))
        XCTAssertNil(CalendarDate(string: "nonsense"))
        XCTAssertNil(CalendarDate(string: "2026-1-5"))
    }

    func testCalendarDateOrderingAndArithmetic() {
        XCTAssertTrue(cd("2026-12-31") < cd("2027-01-01"))
        XCTAssertEqual(cd("2026-12-31").adding(days: 1), cd("2027-01-01"))
        XCTAssertEqual(cd("2028-03-01").adding(days: -1), cd("2028-02-29"))
        XCTAssertEqual(cd("2026-01-01").days(until: cd("2026-12-31")), 364)
    }

    func testJSONRoundTrip() throws {
        let id = UUID()
        let h = Highlight(id: id, label: "Trip", color: .teal, start: cd("2026-12-24"), end: cd("2026-12-28"))
        let data = try JSONEncoder().encode([h])
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains("\"2026-12-24\""))
        XCTAssertTrue(text.contains("\"teal\""))
        XCTAssertEqual(try JSONDecoder().decode([Highlight].self, from: data), [h])
        XCTAssertEqual(Highlights.decode(data), [h])
    }

    func testUnknownColorDecodesAsGray() throws {
        let json = #"[{"id":"\#(UUID().uuidString)","label":"x","color":"chartreuse","start":"2026-12-01","end":"2026-12-02"}]"#
        let list = try JSONDecoder().decode([Highlight].self, from: Data(json.utf8))
        XCTAssertEqual(list.first?.color, .gray)
    }

    func testMissingLabelIsEmptyAndExtraFieldsAreIgnored() throws {
        let json = #"{"id":"\#(UUID().uuidString)","color":"red","start":"2026-12-01","end":"2026-12-02","future":1}"#
        let h = try JSONDecoder().decode(Highlight.self, from: Data(json.utf8))
        XCTAssertEqual(h.label, "")
    }

    func testLossyDecodeSkipsBadEntries() {
        let json = #"[{"id":"\#(UUID().uuidString)","label":"ok","color":"red","start":"2026-12-01","end":"2026-12-02"},{"id":"zzz","start":"bad"}]"#
        let list = Highlights.decode(Data(json.utf8))
        XCTAssertEqual(list.map(\.label), ["ok"])
        XCTAssertTrue(Highlights.decode(Data("not json".utf8)).isEmpty)
    }

    func testAllColorsRoundTripByRawValue() {
        XCTAssertEqual(HighlightColor.allCases.map(\.rawValue),
                       ["red", "orange", "yellow", "green", "teal", "blue", "purple", "pink", "gray"])
    }

    func testSanitizedSwapsReversedRange() {
        let h = Highlight(label: "a", color: .red, start: cd("2026-12-10"), end: cd("2026-12-01")).sanitized()
        XCTAssertEqual(h.start, cd("2026-12-01"))
        XCTAssertEqual(h.end, cd("2026-12-10"))
    }

    func testSanitizedLimitsTo366Days() {
        let h = Highlight(label: "a", color: .red, start: cd("2026-01-01"), end: cd("2028-01-01")).sanitized()
        XCTAssertEqual(h.start, cd("2026-01-01"))
        XCTAssertEqual(h.end, cd("2026-01-01").adding(days: 365))
        XCTAssertEqual(h.dayCount, 366)
        let ok = Highlight(label: "a", color: .red, start: cd("2026-01-01"), end: cd("2027-01-01")).sanitized()
        XCTAssertEqual(ok.end, cd("2027-01-01"))
    }

    func testSanitizedTrimsLabel() {
        XCTAssertEqual(Highlight(label: "  Trip \n", color: .red, start: cd("2026-12-01"), end: cd("2026-12-01"))
            .sanitized().label, "Trip")
    }

    func testCovering() {
        let ix = makeIndexer("Asia/Ho_Chi_Minh")
        let a = Highlight(label: "a", color: .red, start: cd("2026-12-01"), end: cd("2026-12-05"))
        let b = Highlight(label: "b", color: .blue, start: cd("2026-12-05"), end: cd("2026-12-05"))
        let c = Highlight(label: "c", color: .green, start: cd("2026-12-06"), end: cd("2026-12-07"))
        func idx(_ s: String) -> Int { cd(s).dayIndex(indexer: ix) }
        XCTAssertEqual(Highlights.covering(day: idx("2026-12-05"), in: [a, b, c], indexer: ix).map(\.label), ["a", "b"])
        XCTAssertEqual(Highlights.covering(day: idx("2026-12-01"), in: [a, b, c], indexer: ix).map(\.label), ["a"])
        XCTAssertTrue(Highlights.covering(day: idx("2026-11-30"), in: [a, b, c], indexer: ix).isEmpty)
        XCTAssertEqual(Highlights.covering(day: idx("2026-12-07"), in: [a, b, c], indexer: ix).map(\.label), ["c"])
    }

    func testDayIndexRoundTripAcrossZonesAndDST() {
        // The same date strings map to consecutive local days, in any zone, including across DST changes
        // (Santiago springs forward at midnight 2026-09-06; London falls back 2026-10-25).
        for (tz, from) in [("America/Santiago", "2026-09-03"), ("Europe/London", "2026-10-22"),
                           ("Pacific/Auckland", "2026-09-25"), ("Asia/Ho_Chi_Minh", "2026-12-01")] {
            let ix = makeIndexer(tz)
            var date = cd(from)
            let first = date.dayIndex(indexer: ix)
            for n in 0..<10 {
                XCTAssertEqual(date.dayIndex(indexer: ix), first + n, "\(tz) \(date.string)")
                XCTAssertEqual(CalendarDate(day: first + n, indexer: ix), date, "\(tz) \(date.string)")
                date = date.adding(days: 1)
            }
        }
    }

    func testHighlightKeepsItsDatesWhenTheTimeZoneChanges() {
        let h = Highlight(label: "a", color: .red, start: cd("2026-10-24"), end: cd("2026-10-26"))
        for tz in ["Europe/London", "Pacific/Auckland", "America/Santiago"] {
            let ix = makeIndexer(tz)
            let days = (h.start.dayIndex(indexer: ix)...h.end.dayIndex(indexer: ix))
            XCTAssertEqual(days.count, 3, tz)
            XCTAssertEqual(days.map { CalendarDate(day: $0, indexer: ix).string },
                           ["2026-10-24", "2026-10-25", "2026-10-26"], tz)
        }
    }

    func testSanitizedListKeepsOrder() {
        let a = Highlight(label: "a", color: .red, start: cd("2026-12-03"), end: cd("2026-12-01"))
        let b = Highlight(label: "b", color: .red, start: cd("2026-12-01"), end: cd("2026-12-01"))
        let out = Highlights.sanitized([a, b])
        XCTAssertEqual(out.map(\.label), ["a", "b"])
        XCTAssertEqual(out[0].start, cd("2026-12-01"))
    }
}

extension HighlightTests {
    func testYearsAreCapped() {
        XCTAssertNil(CalendarDate(year: 12345, month: 1, day: 1))
        XCTAssertNil(CalendarDate(year: 0, month: 1, day: 1))
        XCTAssertNil(CalendarDate(string: "12345-01-01"))
        XCTAssertEqual(cd("9999-12-31").adding(days: 5), cd("9999-12-31"))
    }

    func testDecodeSanitizes() {
        let json = #"[{"id":"\#(UUID().uuidString)","label":" a ","color":"red","start":"2026-12-10","end":"2026-12-01"},{"id":"\#(UUID().uuidString)","label":"long","color":"red","start":"2020-01-01","end":"2026-01-01"}]"#
        let list = Highlights.decode(Data(json.utf8))
        XCTAssertEqual(list[0].label, "a")
        XCTAssertEqual(list[0].start, cd("2026-12-01"))
        XCTAssertEqual(list[1].dayCount, 366)
    }

    func testDayRangeAndIndex() {
        let ix = makeIndexer("Europe/London")
        let a = Highlight(label: "a", color: .red, start: cd("2026-10-24"), end: cd("2026-10-26"))
        let b = Highlight(label: "b", color: .blue, start: cd("2026-10-26"), end: cd("2026-10-27"))
        let r = a.dayRange(indexer: ix)
        XCTAssertEqual(r.count, 3)
        let index = HighlightIndex([a, b], indexer: ix)
        XCTAssertEqual(index.highlights(on: r.upperBound).map(\.label), ["a", "b"])
        XCTAssertEqual(index.tint(on: r.upperBound), .blue)
        XCTAssertEqual(index.tint(on: r.lowerBound), .red)
        XCTAssertNil(index.tint(on: r.lowerBound - 1))
        XCTAssertTrue(index.highlights(on: r.lowerBound - 1).isEmpty)
    }
}

extension HighlightTests {
    func testDateConversionsRoundTrip() {
        for tz in ["America/Santiago", "Asia/Ho_Chi_Minh", "Pacific/Auckland"] {
            let ix = makeIndexer(tz)
            let d = cd("2026-09-06")
            XCTAssertEqual(CalendarDate(date: d.date(indexer: ix), indexer: ix), d, tz)
        }
    }

    func testBarsPackOverlapsAndSkipUnlabelled() {
        let ix = makeIndexer("Asia/Ho_Chi_Minh")
        let a = Highlight(label: "a", color: .red, start: cd("2026-12-01"), end: cd("2026-12-05"))
        let b = Highlight(label: "b", color: .blue, start: cd("2026-12-04"), end: cd("2026-12-06"))
        let c = Highlight(label: "c", color: .green, start: cd("2026-12-06"), end: cd("2026-12-08"))
        let none = Highlight(label: "", color: .pink, start: cd("2026-12-01"), end: cd("2026-12-02"))
        let far = Highlight(label: "far", color: .gray, start: cd("2027-03-01"), end: cd("2027-03-02"))
        let visible = cd("2026-12-03").dayIndex(indexer: ix)...cd("2026-12-31").dayIndex(indexer: ix)
        let bars = Highlights.bars([a, b, c, none, far], visible: visible, indexer: ix)
        XCTAssertEqual(bars.map(\.highlight.label), ["a", "b", "c"])
        XCTAssertEqual(bars.map(\.row), [0, 1, 0])  // c starts after a ends: row 0 again
        XCTAssertEqual(bars[0].firstDay, visible.lowerBound, "clipped to the visible days")
        XCTAssertEqual(bars[0].lastDay, cd("2026-12-05").dayIndex(indexer: ix))
    }
}
