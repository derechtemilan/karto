#if os(macOS)
import Foundation

/// Liest eine Sammlung so, dass zwei Fassungen vergleichbar sind: Neu vergebene Kennungen werden zu Nummern der Reihe nach, Uhrzeiten entfallen.
enum Dateivergleich {
    /// Protobuf ohne Bauplan lesbar machen.
    static func wire(_ data: [UInt8], nested: Set<Int> = []) -> [(Int, String)] {
        var out: [(Int, String)] = [], i = 0
        func varint() -> UInt64 { var v: UInt64 = 0, shift: UInt64 = 0; while i < data.count { let b = data[i]; i += 1; v |= UInt64(b & 0x7f) << shift; if b < 0x80 { break }; shift += 7 }; return v }
        while i < data.count {
            let key = varint(), field = Int(key >> 3)
            switch key & 7 {
            case 0: out.append((field, "\(Int64(bitPattern: varint()))"))
            case 1: out.append((field, data[i..<min(i + 8, data.count)].map { String(format: "%02x", $0) }.joined())); i += 8
            case 5: out.append((field, data[i..<min(i + 4, data.count)].map { String(format: "%02x", $0) }.joined())); i += 4
            case 2:
                let n = Int(varint()), part = Array(data[i..<min(i + n, data.count)]); i += n
                out.append((field, nested.contains(field) ? "{" + text(part) + "}" : part.map { String(format: "%02x", $0) }.joined()))
            default: out.append((field, "?")); i = data.count
            }
        }
        return out
    }
    static func text(_ data: [UInt8], nested: Set<Int> = []) -> String { wire(data, nested: nested).map { "\($0)=\($1)" }.joined(separator: " ") }
    private static func bytes(_ hex: String) -> [UInt8] { var out: [UInt8] = [], rest = Substring(hex); while rest.count >= 2 { out.append(UInt8(rest.prefix(2), radix: 16) ?? 0); rest = rest.dropFirst(2) }; return out }

    /// Merkt sich nur Ankis Kern, für seine eigenen Fenster. Karto liest davon nichts.
    private static let ankiOnly: Set<String> = ["backups", "defaultSearchText", "fsrsShortTermWithStepsEnabled", "fsrsHealthCheck", "hideAudioPlayButtons", "ignoreAccentsInSearch", "interruptAudioWhenAnswering", "mergeNotetypes", "updateNotes", "updateNotetypes",
        "withDeckConfigs", "withScheduling", "pastePNG", "pasteImagesAsPng", "pasteStripsFormatting", "renderLatex", "showIntervalsAboveAnswerButtons", "showRemainingDueCountsInStudy", "timeLimitSecs", "estTimes", "dueCounts", "timeLim", "dayLearnFirst", "newSpread", "addToCur", "loadBalancerEnabled", "cardStateCustomizer"]
    /// Neue Felder und Vorlagen tragen eine zufällige Kennung. Leere Vorlagen für die Kartenliste (3 und 4) füllt Anki beim Umbenennen eines Felds von selbst, Karto lässt sie leer.
    private static func layout(_ hex: String, _ random: Int, without: Set<Int> = []) -> String { wire(bytes(hex)).filter { $0.0 != random && $0.0 != 255 && !without.contains($0.0) }.map { "\($0)=\($1)" }.joined(separator: " ") }
    struct Options { var positions = true, notes = true, configTimes = false }

    /// Abschnitt → Zeilen. `since` ist der Beginn des Vergleichs in Millisekunden, jüngere Kennungen gelten als neu.
    static func dump(_ file: URL, since: Int64, _ options: Options = Options()) throws -> [String: [String]] {
        let db = try SQLiteFile(file, readOnly: true)
        var maps: [Character: [String: String]] = [:]
        for (mark, sql) in [("D", "select id from decks order by name collate binary"), ("P", "select id from deck_config order by name, id"), ("T", "select id from notetypes order by name, id"),
                            ("N", "select id from notes order by flds, id"), ("C", "select c.id from cards c left join notes n on n.id = c.nid order by n.flds, c.nid, c.ord")] {
            var n = 0; maps[Character(mark)] = [:]
            for row in try db.text(sql) { if let id = row[0], (Int64(id) ?? 0) >= since { n += 1; maps[Character(mark)]![id] = "neu\(n)" } }
        }
        func id(_ mark: Character, _ value: String) -> String { String(mark) + (maps[mark]?[value] ?? value) }
        func rows(_ sql: String) throws -> [[String]] { try db.text(sql).map { $0.map { $0 ?? "-" } } }
        var out: [String: [String]] = [:]
        out["Stapel"] = try rows("select id, replace(name, char(31), '::'), hex(common), hex(kind), usn from decks order by name collate binary").map { r in
            let kind = wire(bytes(r[3])).map { field, hex -> String in
                let inner = wire(bytes(hex)).map { $0 == 1 && field == 1 ? "1=" + id("P", $1) : "\($0)=\($1)" }
                return "\(field){" + inner.joined(separator: " ") + "}"
            }
            return "\(id("D", r[0])) \(r[1]) | \(text(bytes(r[2]))) | \(kind.joined()) | u\(r[4])"
        }
        out["Profile"] = try rows("select id, name, hex(config), usn from deck_config order by name, id").map { "\(id("P", $0[0])) \($0[1]) | \(text(bytes($0[2]))) | u\($0[3])" }
        // Stabilität auf sechs Stellen: Wird sie für viele Karten auf einmal berechnet, rundet FSRS die siebte Stelle je nach Bündelung anders.
        out["Karten"] = try rows("""
            select id, nid, did, odid, ord, type, queue, case when queue = 1 then 'uhr' when did <> 1 and odid <> 0 and \(options.positions ? "0" : "1") then 'platz' else due end, ivl, factor, reps, lapses, left,
              case when odue > 1000000000 then 'uhr' else odue end, flags, usn,
              coalesce(printf('%.6g',json_extract(nullif(data,''),'$.s')),'-')||' '||coalesce(json_extract(nullif(data,''),'$.d'),'-')||' '||coalesce(json_extract(nullif(data,''),'$.dr'),'-')||' '||coalesce(json_extract(nullif(data,''),'$.decay'),'-')||' '||coalesce(json_extract(nullif(data,''),'$.pos'),'-')||' '||coalesce(json_extract(nullif(data,''),'$.lrt'),'-')||' '||coalesce(json_extract(nullif(data,''),'$.cd'),'-') from cards
            """).map { r in "\(id("C", r[0])) \(id("N", r[1])) \(id("D", r[2])) \(id("D", r[3])) " + r[4...].joined(separator: " ") }.sorted()
        out["Notizen"] = try rows("select id, guid, mid, tags, replace(flds, char(31), '|'), sfld, csum, flags, usn from notes").map { r in
            let fresh = (Int64(r[0]) ?? 0) >= since
            return "\(id("N", r[0])) \(fresh ? "guid" : r[1]) \(id("T", r[2])) [\(r[3])] \(r[4...].joined(separator: " ¦ "))"
        }.sorted()
        out["Notiztypen"] = try rows("select id, name, hex(config), usn from notetypes order by name, id").map { r in
            "\(id("T", r[0])) \(r[1].replacing(/db-check-\d+/, with: "db-check")) | \(wire(bytes(r[2])).map { $0 == 10 ? "10=" + id("T", $1) : "\($0)=\($1)" }.joined(separator: " ")) | u\(r[3])"
        } + rows("select ntid, ord, name, hex(config) from fields order by ntid, ord").map { "F \(id("T", $0[0])) \($0[1]) \($0[2]) \(layout($0[3], 9))" }
          + rows("select ntid, ord, name, hex(config), usn from templates order by ntid, ord").map { "V \(id("T", $0[0])) \($0[1]) \($0[2]) \(layout($0[3], 8, without: [3, 4])) u\($0[4])" }
        // Antworten aus dem Vergleich selbst tragen die Uhrzeit als Kennung.
        out["Verlauf"] = try rows("select id, cid, ease, ivl, lastIvl, factor, time, type, usn from revlog order by id").map { r in "\((Int64(r[0]) ?? 0) >= since ? "neu" : r[0]) \(id("C", r[1])) " + r[2...].joined(separator: " ") }.sorted()
        out["Grabsteine"] = try rows("select oid, type, usn from graves").map { r in "\(id(["C", "N", "D"][Int(r[1]) ?? 0], r[0])) u\(r[2])" }.map { $0.contains("neu") || (Int64($0.drop { !$0.isNumber }.prefix { $0.isNumber }) ?? 0) < since ? $0 : "\($0.first!)frisch" }.sorted()
        out["Tags"] = try rows("select tag, usn from tags order by tag").map { $0.joined(separator: " u") }
        out["Einstellungen"] = try rows("select key, cast(val as text) from config order by key").filter { !ankiOnly.contains($0[0]) }.map { r in
            var key = r[0], value = r[1]
            if let m = key.firstMatch(of: /^_deck_(\d+)_/) { key = key.replacingOccurrences(of: String(m.1), with: id("D", String(m.1))) }
            if let m = key.firstMatch(of: /^_nt_(\d+)_/) { key = key.replacingOccurrences(of: String(m.1), with: id("T", String(m.1))) }
            if key == "curDeck" || key.hasSuffix("_lastDeck") { value = id("D", value) }
            if key == "curModel" || key.hasSuffix("_lastNotetype") { value = id("T", value) }
            if let data = value.data(using: .utf8), let json = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed), let sorted = try? JSONSerialization.data(withJSONObject: json, options: [.fragmentsAllowed, .sortedKeys]) { value = String(decoding: sorted, as: UTF8.self) }
            return "\(key) = \(value)"
        }.sorted()
        return out
    }

    /// Gleich bis auf die letzte gespeicherte Stelle einer Kommazahl. So weit können Gedächtniswerte auseinanderliegen, die für viele Karten auf einmal entstehen.
    static func onlyRounding(_ a: String, _ b: String) -> Bool {
        let x = a.split(separator: " "), y = b.split(separator: " ")
        guard x.count == y.count else { return false }
        return zip(x, y).allSatisfy { u, v in
            if u == v { return true }
            guard u.contains("."), v.contains("."), let p = Double(u), let q = Double(v) else { return false }
            return abs(p - q) <= 3e-6 * max(abs(p), abs(q))
        }
    }
}
#endif
