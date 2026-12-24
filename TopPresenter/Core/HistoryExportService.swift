//
//  HistoryExportService.swift
//  TopPresenter
//
//  Exports the presentation history (CSV + JSON) — launched only from the History
//  viewer. Deliberately separate from ExportService / the song & bible GOAT JSON:
//  history is never part of a song/bible file.
//

import Foundation

nonisolated enum HistoryExportService {

    // MARK: CSV (flat event log — opens in Excel/Numbers/Sheets)

    /// As the spreadsheets of a region read it: where numbers have a comma, the
    /// columns are parted by ";", and Excel put a whole row in one cell. The mark
    /// at the start says UTF-8; without it "ț" was two other letters there.
    static func eventsCSV(_ events: [PresentationEvent], locale: Locale = .current) -> String {
        let point = locale.decimalSeparator ?? ".", separator = point == "," ? ";" : ","
        let header = ["timestamp", "type", "title", "songKey", "verse", "slide",
                      "translation", "book", "chapter", "verseStart", "verseEnd",
                      "reference", "sessionID", "dwellSeconds"]
        var rows = [header.joined(separator: separator)]
        for e in events {
            let cols: [String] = [
                e.timestamp.formatted(.iso8601), e.contentType,
                e.contentType == "bible" ? e.bookName : e.songTitle, e.songKey,
                e.verseLabel, String(e.slideIndex),
                e.translation, e.bookName, e.chapter > 0 ? String(e.chapter) : "",
                e.verseStart > 0 ? String(e.verseStart) : "",
                e.verseEnd > 0 ? String(e.verseEnd) : "",
                e.reference, e.sessionID.uuidString, String(format: "%.1f", e.dwellSeconds).replacing(".", with: point),
            ]
            rows.append(cols.map { csvEscape($0, separator) }.joined(separator: separator))
        }
        return "\u{FEFF}" + rows.joined(separator: "\n")
    }

    private static func csvEscape(_ s: String, _ separator: String) -> String {
        guard s.contains(separator) || s.contains("\"") || s.contains(where: \.isNewline) else { return s }
        return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    // MARK: JSON ("TopPresenter History" — events + computed aggregates)

    static func json(_ log: HistoryReader, since start: Date = .distantPast) throws -> String {
        let events = log.events(#Predicate { $0.timestamp >= start })
        let songs = log.songSummaries(since: start).map { s -> [String: Any] in
            ["songKey": s.songKey, "title": s.title, "timesPresented": s.timesPresented,
             "verseShows": s.verseShows, "firstPresented": s.firstPresented.formatted(.iso8601),
             "lastPresented": s.lastPresented.formatted(.iso8601)]
        }
        let bible = log.bibleSummaries(since: start).map { b -> [String: Any] in
            ["translation": b.translation, "reference": b.reference, "bookNumber": b.bookNumber,
             "bookName": b.bookName, "chapter": b.chapter, "verseStart": b.verseStart, "verseEnd": b.verseEnd,
             "timesPresented": b.timesPresented, "shows": b.shows,
             "firstPresented": b.firstPresented.formatted(.iso8601), "lastPresented": b.lastPresented.formatted(.iso8601)]
        }
        let eventObjs = events.map { e -> [String: Any] in
            var d: [String: Any] = ["timestamp": e.timestamp.formatted(.iso8601), "type": e.contentType,
                                    "sessionID": e.sessionID.uuidString, "dwellSeconds": e.dwellSeconds]
            if e.contentType == "song" {
                d["title"] = e.songTitle; d["songKey"] = e.songKey
                if !e.versionName.isEmpty { d["version"] = e.versionName }
                if !e.verseLabel.isEmpty { d["verse"] = e.verseLabel }
                d["slide"] = e.slideIndex
            } else if e.contentType == "bible" {
                d["translation"] = e.translation; d["reference"] = e.reference
                d["bookNumber"] = e.bookNumber; d["bookName"] = e.bookName
                d["chapter"] = e.chapter; d["verseStart"] = e.verseStart; d["verseEnd"] = e.verseEnd
            } else {
                d["title"] = e.songTitle
            }
            return d
        }
        let root: [String: Any] = [
            "schemaVersion": "1.0.0", "format": "TopPresenter History",
            "exportInfo": ["source": "TopPresenter", "exportDate": Date().formatted(.iso8601),
                           "totalEvents": events.count],
            "aggregates": ["songs": songs, "bible": bible],
            "events": eventObjs,
        ]
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        return String(data: data, encoding: .utf8) ?? "{}"
    }
}
