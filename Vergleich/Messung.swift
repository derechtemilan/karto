#if os(iOS)
@testable import Karto
import UIKit
import XCTest

/// Misst die iPhone-App mit den Testsammlungen aus dem Testpaket. Ergebnis als Zeilen „MESSUNG Sammlung|Was|Median|Längster Lauf|Läufe“ in Millisekunden.
@MainActor
final class Messung: XCTestCase {
    private static let runs = 10
    private func ms(_ d: Duration) -> Double { d / .microseconds(1) / 1000 }
    private func report(_ set: String, _ name: String, _ values: [Double]) {
        guard !values.isEmpty else { return }
        let sorted = values.sorted(), middle = sorted.count / 2
        let median = sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
        print("MESSUNG \(set)|\(name)|\(String(format: "%.2f|%.2f", median, sorted.last!))|\(values.count)")
    }
    /// Höchster Speicherstand während einer Arbeit.
    private func peak(_ work: () async throws -> Void) async rethrows -> Double {
        final class Box: @unchecked Sendable { let lock = NSLock(); var top = 0.0, on = true }
        let box = Box()
        let thread = Thread { while box.lock.withLock({ box.on }) { let now = Self.footprint(); box.lock.withLock { box.top = max(box.top, now) }; usleep(2_000) } }
        thread.start(); try await work(); box.lock.withLock { box.on = false }
        return box.top
    }
    /// Belegter Speicher der App in MB, so wie iOS ihn zählt.
    private nonisolated static func footprint() -> Double {
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let ok = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
        return ok == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }

    func testMittel() async throws { try await measure("mittel") }
    func testGross() async throws { try await measure("gross") }

    private func measure(_ name: String) async throws {
        UIApplication.shared.isIdleTimerDisabled = true
        guard let package = Bundle(for: Messung.self).url(forResource: name, withExtension: "colpkg", subdirectory: "Sammlungen") else { throw XCTSkip("Testsammlung fehlt, siehe scripts/vergleich.sh") }
        let clock = ContinuousClock(), root = FileManager.default.temporaryDirectory.appending(path: "karto-messung-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: root) }
        let library = try Library(root: root)
        var start = clock.now
        let importPeak = await peak { await library.importCollection(package) }
        report(name, "Sammlung einlesen", [ms(clock.now - start)]); report(name, "Speicher beim Einlesen (MB)", [importPeak])
        XCTAssertNil(library.errorMessage)
        library.close()

        var opened: [Double] = []
        for _ in 0..<Self.runs { start = clock.now; let again = try Library(root: root); opened.append(ms(clock.now - start)); again.close() }
        report(name, "Öffnen", opened)
        library.reopen(); XCTAssertNil(library.errorMessage)

        func many(_ title: String, _ work: () throws -> Void) rethrows { var values: [Double] = []; for _ in 0..<Self.runs { let t = clock.now; try work(); values.append(ms(clock.now - t)) }; report(name, title, values) }
        many("Stapel laden") { library.reload() }

        let deck = try XCTUnwrap(library.decks.max { ($0.ready, $0.id) < ($1.ready, $1.id) })
        var begin: [Double] = [], reveal: [Double] = [], answer: [Double] = [], undo: [Double] = []
        let studyPeak = await peak {
            for _ in 0..<Self.runs { let t = clock.now; library.study(deck.id); begin.append(ms(clock.now - t)); library.session?.end() }
            library.study(deck.id)
            for step in 0..<60 {
                guard let session = library.session, session.queued != nil else { break }
                var t = clock.now; session.revealNow(); reveal.append(ms(clock.now - t))
                t = clock.now
                switch Ablauf.rating(step) { case 1: session.answer(.again); case 2: session.answer(.hard); case 4: session.answer(.easy); default: session.answer(.good) }
                answer.append(ms(clock.now - t))
                if step % 6 == 5 { t = clock.now; session.undo(); undo.append(ms(clock.now - t)) }
            }
            library.session?.end()
        }
        report(name, "Lernen starten", begin); report(name, "Antwort zeigen", reveal); report(name, "Bewerten bis nächste Karte", answer); report(name, "Widerrufen", undo)
        report(name, "Speicher beim Lernen (MB)", [studyPeak])
        XCTAssertNil(library.errorMessage)

        for (title, query) in [("Suche alles", ""), ("Suche Wort", "Niere"), ("Suche Stapel", "deck:\"Fach 001\""), ("Suche heute fällig", "is:due")] { try many(title) { _ = try library.search(query, sort: "noteFld", reverse: false) } }

        var stats: [Double] = [], widgets: [Double] = []
        let statsPeak = await peak {
            for _ in 0..<Self.runs {
                var t = clock.now; let graphs = await library.graphs(); _ = graphs.map { StudyStats($0, days: 90) }; stats.append(ms(clock.now - t))
                t = clock.now; _ = await WidgetFeed.snapshot(library); widgets.append(ms(clock.now - t))
            }
        }
        report(name, "Statistik", stats); report(name, "Widgets", widgets); report(name, "Speicher bei der Statistik (MB)", [statsPeak])

        // Karto Kern gleicht erst ab Etappe 6 ab.
        if Bundle.main.bundleIdentifier?.hasSuffix(".kern") == true { library.close(); return }

        // Sync gegen einen Ordner, ohne Netz: einmal alles, danach je eine geänderte Karte.
        let cloud = FileManager.default.temporaryDirectory.appending(path: "karto-cloud-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: cloud) }
        let sync = SyncRun(client: library.client, store: FolderStore(folder: cloud), home: library.root, mediaFolder: library.mediaFolder, media: false, provider: "ordner")
        func pass() async throws -> Double {
            let t = clock.now, begin = Date.now.timeIntervalSince1970; var state = sync.loadState()
            _ = try await sync.merge(try await sync.look(), &state, choice: nil, start: begin)
            return ms(clock.now - t)
        }
        report(name, "Sync, erstes Mal", [try await pass()])
        let some = try library.search(deck.filtered ? "" : "deck:" + quoted(deck.path), sort: "noteCrt", reverse: false)
        var small: [Double] = []
        for i in 0..<5 { library.flag([some[i]], i % 4 + 1); small.append(try await pass()) }
        report(name, "Sync, kleine Änderung", small)
        XCTAssertNil(library.errorMessage)
        library.close()
    }
}
#endif
