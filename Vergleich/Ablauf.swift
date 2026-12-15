#if os(iOS)
@testable import Karto
#endif
import Foundation
import XCTest

/// Fester Lernablauf. Schreibt auf, was die App zeigt und was danach in der Datei steht. Beide Fassungen müssen dasselbe ergeben.
@MainActor
enum Ablauf {
    /// Antworten in fester, aber gemischter Folge.
    static func rating(_ step: Int) -> Int { [3, 3, 1, 3, 4, 2, 3, 3, 1, 3, 3, 2, 3, 4, 3, 3][(step &* 7) % 16] }

    static func run(_ library: Library, answers: Int) throws -> [String] {
        var lines: [String] = library.flatDecks.map { "stapel \($0.path) \($0.new) \($0.learn) \($0.due) \($0.total)" }, done = 0
        let busy = library.decks.filter { $0.ready > 0 }.sorted { ($0.ready, $0.id) > ($1.ready, $1.id) }.prefix(6)
        for deck in busy {
            library.study(deck.id)
            guard let session = library.session else { continue }
            for step in 0..<(answers / max(1, busy.count)) {
                guard let card = session.queued?.card else { break }
                lines.append("karte \(card.id) \(session.new) \(session.learn) \(session.due) \(session.intervals.joined(separator: "|"))")
                session.revealNow()
                switch rating(step) { case 1: session.answer(.again); case 2: session.answer(.hard); case 4: session.answer(.easy); default: session.answer(.good) }
                done += 1
                if step % 25 == 24 { session.undo(); lines.append("zurück \(session.queued?.card.id ?? 0) \(session.new) \(session.learn) \(session.due)") }
            }
            session.end()
        }
        library.reload()
        lines += library.flatDecks.map { "danach \($0.path) \($0.new) \($0.learn) \($0.due)" }
        if let message = library.errorMessage { lines.append("FEHLER \(message)") }
        lines.append("antworten \(done)")
        return lines
    }

    /// Karten und Antworten aus der Datei, ohne alles, was nur von der Uhr abhängt.
    static func dump(_ file: URL) throws -> [String] {
        let db = try SQLiteFile(file, readOnly: true)
        return try db.text("select id||' '||did||' '||type||' '||queue||' '||(case when queue=1 then 'uhr' else due end)||' '||ivl||' '||factor||' '||reps||' '||lapses||' '||left||' '||odue||' '||odid||' '||flags||' '||coalesce(round(json_extract(nullif(data,''),'$.s'),2),'-')||' '||coalesce(round(json_extract(nullif(data,''),'$.d'),2),'-') from cards order by id").map { "c " + ($0[0] ?? "") }
            + db.text("select cid||' '||ease||' '||(case when ivl<0 then 'sek' else ivl end)||' '||(case when lastIvl<0 then 'sek' else lastIvl end)||' '||factor||' '||type from revlog order by id").map { "r " + ($0[0] ?? "") }
    }
}

#if os(macOS)
/// Läuft nur mit TEST_RUNNER_KARTO_SAMMLUNGEN=<Ordner> und TEST_RUNNER_KARTO_ERGEBNIS=<Ordner>.
@MainActor
final class AblaufTests: XCTestCase {
    func testAblauf() throws {
        let env = ProcessInfo.processInfo.environment
        guard let source = env["KARTO_SAMMLUNGEN"], let target = env["KARTO_ERGEBNIS"] else { throw XCTSkip("Nur auf Wunsch") }
        for name in ["klein", "mittel", "gross"] {
            let root = FileManager.default.temporaryDirectory.appending(path: "karto-ablauf-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: root) }
            try FileManager.default.copyItem(at: URL(filePath: source).appending(path: name), to: root)
            let library = try Library(root: root)
            let lines = try Ablauf.run(library, answers: 900)
            library.close()
            try (lines + Ablauf.dump(root.appending(path: "collection.anki2"))).joined(separator: "\n").write(to: URL(filePath: target).appending(path: "\(name).txt"), atomically: true, encoding: .utf8)
            print("ABLAUF", name, lines.last ?? "")
        }
    }
}
#endif
