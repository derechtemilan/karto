#if os(macOS)
import Foundation
import XCTest

/// Zwei Geräte, der Mac mit Ankis Kern und das iPhone mit Kartos eigenem, arbeiten zufällig und gleichen über einen Ordner ab.
/// Uploads brechen ab, und manchmal zeigt die Cloud einen Stand erst später. Danach darf keine Antwort fehlen, und beide müssen dasselbe haben.
/// Läuft nur mit TEST_RUNNER_KARTO_SYNC_RUNDEN=<Zahl>. TEST_RUNNER_KARTO_SYNC_START=<Zahl> wiederholt ab einem bestimmten Ablauf.
/// TEST_RUNNER_KARTO_SYNC_KERNE=aa, ak, ka oder kk wählt die Kerne, a heißt Anki.
final class SyncZufall: XCTestCase {
    private struct Offline: Error {}
    private final class Cloud: CloudStore, @unchecked Sendable {
        let folder: FolderStore
        var broken = false, hidden = Set<String>()
        init(_ url: URL) { folder = FolderStore(folder: url) }
        func list() async throws -> [CloudItem] { try await folder.list().filter { !hidden.contains($0.name) } }
        func download(_ name: String, to file: URL) async throws { try await folder.download(name, to: file) }
        func upload(_ file: URL, as name: String) async throws { if broken { throw Offline() }; try await folder.upload(file, as: name) }
        func delete(_ name: String) async throws { try await folder.delete(name) }
    }
    private struct Device {
        let name: String, core: any LearningCore, place: CollectionPlace
        func run(_ cloud: Cloud) -> SyncRun { SyncRun(core: core, store: cloud, place: place, media: false, provider: "ordner") }
        func reopen() throws { try core.close(); try core.open(place) }
    }

    func testZufall() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let rounds = env["KARTO_SYNC_RUNDEN"].flatMap(Int.init) else { throw XCTSkip("Nur auf Wunsch") }
        let first = env["KARTO_SYNC_START"].flatMap(Int.init) ?? 1, kinds = Array(env["KARTO_SYNC_KERNE"] ?? "ak")
        var answers = 0, syncs = 0, aborted = 0, lost = 0, wrong = 0
        for seed in first..<(first + rounds) {
            let result = try await flow(UInt64(seed), kinds)
            answers += result.answers; syncs += result.syncs; aborted += result.aborted; lost += result.lost
            if let problem = result.problem { wrong += 1; print("SYNCFEHLER Ablauf \(seed): \(problem)") }
        }
        print("SYNCZUFALL \(String(kinds)) \(rounds) Abläufe ab \(first), \(answers) Antworten, \(syncs) Abgleiche, \(aborted) Abbrüche, \(lost) untergegangene Stände, \(wrong) Fehler")
        XCTAssertEqual(wrong, 0)
    }

    private struct Result { var answers = 0, syncs = 0, aborted = 0, lost = 0, problem: String? }

    private func flow(_ seed: UInt64, _ kinds: [Character]) async throws -> Result {
        var dice = seed &* 0x9E37_79B9_7F4A_7C15 &+ 77, result = Result(), log: [String] = []
        func roll(_ n: Int) -> Int { dice = dice &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int((dice >> 33) % UInt64(max(1, n))) }
        func pick<T>(_ list: [T]) -> T? { list.isEmpty ? nil : list[roll(list.count)] }
        let base = FileManager.default.temporaryDirectory.appending(path: "karto-zufall-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: base) }
        let cloud = Cloud(base.appending(path: "wolke"))
        let devices = try zip(["mac", "iphone"], kinds).map { name, kind in
            let place = CollectionPlace(root: base.appending(path: name))
            try FileManager.default.createDirectory(at: place.media, withIntermediateDirectories: true)
            let core: any LearningCore = kind == "a" ? try AnkiLearningCore(languages: ["de"]) : KartoLearningCore()
            try core.open(place); try core.setValue("fsrs", Data("true".utf8), undoable: false)
            return Device(name: name, core: core, place: place)
        }
        defer { for device in devices { try? device.core.close() } }
        /// Jede Antwort hat eine eigene Dauer. Daran ist sie im Verlauf wiederzuerkennen, auch wenn sich Kennungen ändern.
        var given = Set<Int>(), taken = 1_000

        func sync(_ device: Device, broken: Bool = false) async throws -> Bool {
            let run = device.run(cloud); var state = run.loadState()
            let remote = try await run.look(), start = Date.now.timeIntervalSince1970
            if run.verify(remote, &state) {
                result.lost += 1
                try device.core.close(); try SyncRun.remark(run.collection, since: state.confirmedTime); try device.core.open(device.place)
            }
            cloud.broken = broken; defer { cloud.broken = false }
            result.syncs += 1
            do {
                guard case .done(let changed, _) = try await run.merge(remote, &state, choice: nil, start: start) else { throw Problem("Auswahl verlangt") }
                return changed
            } catch is Offline { result.aborted += 1; return true }
        }

        do {
            let mac = devices[0].core
            for path in ["Bio", "Bio::Zelle", "Chemie"] { let id = try mac.addDeck(path: path); try mac.addPlainNotes((0..<4).map { ["\(path) \($0)", "Antwort"] }, deck: id) }
            _ = try await sync(devices[0]); _ = try await sync(devices[1])

            var previous = ""
            for step in 0..<(12 + roll(14)) {
                let device = devices[roll(2)], core = device.core
                // Ändern beide Geräte dasselbe in derselben Sekunde, lässt Ankis Kern sie verschieden. Das ist selten und hier nicht gemeint, der eigene Kern muss auch damit zurechtkommen.
                if kinds.contains("a"), device.name != previous { try await Task.sleep(for: .milliseconds(1_010)) }
                previous = device.name
                let paths = try core.deckPaths().sorted(), cards = try core.search("deck:*", sort: "noteCrt", reverse: false).sorted()
                let some = Array(Set((0..<(1 + roll(3))).compactMap { _ in pick(cards) })).sorted(), path = pick(paths)!, deck = try core.deckID(path: path)
                var what = ""
                switch roll(20) {
                case 0...5:
                    what = "lernt \(path)"
                    try core.select(deck: deck)
                    for _ in 0..<(1 + roll(4)) {
                        guard let card = try core.next().card else { break }
                        taken += 1; what += " \(card.card.id)#\(taken)"
                        try core.answer(card, Rating(rawValue: 1 + roll(4))!, at: .now, milliseconds: taken)
                        given.insert(taken); result.answers += 1
                        if roll(8) == 0 { try core.undo(); given.remove(taken); result.answers -= 1; what += " widerrufen" }
                    }
                case 6: what = "Notizen in \(path)"; try core.addPlainNotes((0...roll(3)).map { ["\(device.name) \(step) \($0)", "Antwort"] }, deck: deck)
                case 7: what = "löscht \(some)"; try core.deleteNotes(of: some)
                case 8 where path != "Default" && deck != 1: what = "löscht Stapel \(path)"; try core.removeDecks([deck])
                case 9 where deck != 1: what = "benennt \(path) um"; try core.renameDeck(deck, to: "Fach \(roll(4))")
                case 10: what = "neuer Stapel"; _ = try core.addDeck(path: "Neu \(roll(3))")
                case 11: what = "verschiebt \(some) nach \(path)"; try core.move(cards: some, to: deck)
                // Markieren ändert bei Anki die Änderungszeit nicht. Markieren beide dieselbe Karte, bleibt sie dort immer verschieden.
                case 12 where !kinds.contains("a") || device.name == "mac": what = "markiert"; try core.flag(some, roll(5))
                case 13: what = "setzt aus"; try core.suspend(some, roll(2) == 0 ? .suspend : .bury)
                case 14: what = "holt zurück"; try core.restore(some)
                case 15: what = "setzt zurück \(some)"; try core.reset(some)
                case 16: what = "Limit heute"; try core.setTodayLimits(deck, new: roll(30), review: nil, day: try core.today().number)
                case 17: what = "beschreibt \(path)"; try core.describe(deck, "Text \(step)")
                case 18:
                    what = "Profil"
                    let list = try core.presets(for: deck)
                    if var preset = list.all.first(where: { $0.config.id == list.current })?.config {
                        preset.config.newPerDay = UInt32(5 + roll(30))
                        try core.savePreset(.init(deck: deck, preset: preset, limits: list.limits, newIgnoresReviews: list.newIgnoresReviews, parentLimits: list.parentLimits, fsrs: list.fsrs, children: false, removed: []))
                    }
                default: what = "Einstellung"; try core.setValue("kartoProbe\(roll(3))", Data("\(step)".utf8), undoable: false)
                }
                log.append("\(device.name) \(what)")
                switch roll(10) {
                case 0...3: log.append("\(device.name) gleicht ab"); _ = try await sync(device)
                case 4: log.append("\(device.name) gleicht ab, bricht ab"); _ = try await sync(device, broken: true)
                case 5:
                    // Der neueste Stand ist noch nicht zu sehen, wie bei verzögertem iCloud.
                    if let head = try await device.run(cloud).look().head { cloud.hidden = [head.name] }
                    log.append("\(device.name) gleicht ab und sieht \(cloud.hidden) nicht"); _ = try await sync(device); cloud.hidden = []
                default: break
                }
            }
            // Drei Runden genügen, damit alles überall ankommt.
            var last = true
            for _ in 0..<3 { last = try await sync(devices[0]); last = try await sync(devices[1]) || last }
            // Mit Ankis Kern entsteht bei jedem Abholen ein neuer Stand. Der eigene meldet nur, was er wirklich beiträgt.
            if !kinds.contains("a"), last { throw Problem("kommt nicht zur Ruhe") }
            for device in devices { try device.core.close() }
            let sides = try devices.map { try Self.content($0.place.file) }
            for (what, rows) in sides[0] where rows != sides[1][what] {
                let a = Set(rows), b = Set(sides[1][what] ?? [])
                throw Problem("\(what) verschieden\n   Mac:    \(a.subtracting(b).sorted().prefix(4))\n   iPhone: \(b.subtracting(a).sorted().prefix(4))")
            }
            for device in devices {
                let db = try SQLiteFile(device.place.file, readOnly: true), found = try db.rows("select time from revlog where ease > 0").compactMap { $0[0].map(Int.init) }
                guard found.count == Set(found).count else { throw Problem("\(device.name): Antwort doppelt") }
                guard Set(found) == given else { throw Problem("\(device.name): Antworten fehlen \(given.subtracting(found).sorted()), zu viel \(Set(found).subtracting(given).sorted())") }
                guard try db.rows("select count() from cards where nid not in (select id from notes) or did not in (select id from decks)").first?.first == 0 else { throw Problem("\(device.name): Karte ohne Notiz oder Stapel") }
                guard try db.text("pragma integrity_check").first?.first == "ok" else { throw Problem("\(device.name): Datei beschädigt") }
            }
        } catch { result.problem = "\(error)\n   " + log.joined(separator: "\n   ") }
        return result
    }
    private struct Problem: Error, CustomStringConvertible { let description: String; init(_ text: String) { description = text } }

    /// Alles, was auf beiden Geräten gleich sein muss. `usn` und was nur ein Gerät angeht, fehlt.
    private static func content(_ file: URL) throws -> [String: [String]] {
        let db = try SQLiteFile(file, readOnly: true)
        func rows(_ sql: String) throws -> [String] { try db.text(sql).map { $0.map { $0 ?? "-" }.joined(separator: "|") }.sorted() }
        return ["Karten": try rows("select id,nid,did,ord,mod,type,queue,due,ivl,factor,reps,lapses,left,odue,odid,flags,data from cards"),
                "Notizen": try rows("select id,guid,mid,mod,tags,flds,sfld,csum from notes"),
                "Verlauf": try rows("select id,cid,ease,ivl,lastIvl,factor,time,type from revlog"),
                "Stapel": try rows("select id,name,mtime_secs,hex(common),hex(kind) from decks"),
                "Profile": try rows("select id,name,mtime_secs,hex(config) from deck_config"),
                "Notiztypen": try rows("select id,name,mtime_secs,hex(config) from notetypes"),
                "Einstellungen": try rows("select key,cast(val as text) from config")]
    }
}
#endif
