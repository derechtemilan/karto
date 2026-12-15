import AnkiCore
import XCTest

@MainActor
final class ExamTests: XCTestCase {
    private func makeLibrary(_ decks: [String: Int]) throws -> Library {
        let library = try Library(root: FileManager.default.temporaryDirectory.appending(path: "karto-exam-\(UUID().uuidString)"))
        let type = try XCTUnwrap(library.client.getNotetypeNames().entries.min { $0.id < $1.id }).id
        library.perform { client in
            var key = Anki_Notetypes_NotetypeId(); key.ntid = type
            for (name, count) in decks.sorted(by: { $0.key < $1.key }) {
                var deck = try client.newDeck(); deck.name = name
                let id = try client.addDeck(deck).id
                var batch = Anki_Notes_AddNotesRequest()
                batch.requests = try (0..<count).map { i in
                    var request = Anki_Notes_AddNoteRequest(); request.note = try client.newNote(key)
                    request.note.fields = ["\(name) \(i)", "Antwort"]; request.deckID = id; return request
                }
                _ = try client.addNotes(batch)
            }
        }
        XCTAssertNil(library.errorMessage)
        return library
    }
    private func deck(_ path: String, _ library: Library) throws -> Deck { try XCTUnwrap(library.flatDecks.first { $0.path == path }) }
    private func inDays(_ days: Int, _ library: Library) -> Date { Calendar.current.date(byAdding: .day, value: days, to: library.studyDay)! }
    private func learn(_ session: ReviewSession, _ rating: Anki_Scheduler_CardAnswer.Rating = .easy, max: Int = 500) {
        var n = 0
        while session.queued != nil, n < max { session.revealNow(); session.answer(rating); n += 1 }
    }

    func testSpreadIntroducesEverythingEvenAfterSkippedDays() {
        var left = 200, day = 0
        let learnDays = 11   // 14 Tage, drei davon Schlussrunde
        while day < learnDays {
            if day != 3, day != 4 { left -= min(left, ExamPlan.spread(left, over: learnDays - day)) }
            day += 1
        }
        XCTAssertEqual(left, 0)
    }

    func testLimitsFollowTheExamWithChapters() throws {
        let library = try makeLibrary(["Uni": 0, "Uni::A": 120, "Uni::B": 80, "Uni::C": 50, "Anderes": 50])
        let root = try deck("Uni", library), c = try deck("Uni::C", library), other = try deck("Anderes", library).new
        XCTAssertEqual(root.new, 20)
        library.setExam(Exam(deck: root.id, date: inDays(13, library), excluded: [c.id]))
        XCTAssertNil(library.errorMessage)
        let plan = try XCTUnwrap(library.plan(for: XCTUnwrap(library.exam(for: root.id))))
        XCTAssertEqual(plan, ExamPlan(daysLeft: 13, learnDays: 10, newLeft: 200, perDay: 20, final: false, round: 0))
        library.setExam(Exam(deck: root.id, date: inDays(8, library), excluded: [c.id]))
        XCTAssertEqual(try deck("Uni", library).new, 40)
        XCTAssertEqual(try deck("Uni::A", library).new, 40)
        XCTAssertEqual(try deck("Uni::C", library).new, 0)
        XCTAssertEqual(try deck("Anderes", library).new, other)
        // Die Menge bleibt über den Tag gleich und reicht auch für die ganze Runde.
        library.study(root.id)
        let session = try XCTUnwrap(library.session)
        XCTAssertEqual(session.new, 40)
        learn(session)
        XCTAssertEqual(session.answered, 40)
        session.end(); library.refreshExams()
        XCTAssertEqual(try deck("Uni", library).new, 0)
        XCTAssertEqual(library.plan(for: try XCTUnwrap(library.exam(for: root.id)))?.perDay, 40)
        // Ohne Termin gilt wieder das übliche Limit.
        library.removeExam(root.id)
        XCTAssertTrue(library.exams.isEmpty)
        XCTAssertEqual(try deck("Uni::C", library).new, 20)
    }

    func testChaptersShareTheExamOfTheirDeck() throws {
        let library = try makeLibrary(["Uni": 0, "Uni::A": 10, "Uni::A::Teil": 5, "Uni::B": 10, "Uni::C": 10, "Anderes": 5])
        let root = try deck("Uni", library), c = try deck("Uni::C", library)
        library.setExam(Exam(deck: root.id, date: inDays(9, library), excluded: [c.id]))
        for path in ["Uni", "Uni::A", "Uni::A::Teil", "Uni::B"] { XCTAssertEqual(library.examCovering(try deck(path, library))?.deck, root.id, path) }
        XCTAssertNil(library.examCovering(c)); XCTAssertNil(library.examCovering(try deck("Anderes", library)))
        library.setExam(Exam(deck: c.id, date: inDays(4, library)))
        XCTAssertEqual(library.examCovering(try deck("Uni::C", library))?.deck, c.id)
    }

    func testOwnDailyLimitWins() throws {
        let library = try makeLibrary(["Stapel": 100]), id = try deck("Stapel", library).id
        try library.set(XCTUnwrap(Setting(rawValue: "new_today")), to: "7", deck: id)
        library.setExam(Exam(deck: id, date: inDays(5, library)))
        XCTAssertEqual(try deck("Stapel", library).new, 7)
        library.removeExam(id)
        XCTAssertEqual(try deck("Stapel", library).new, 7)
    }

    func testExamSurvivesRestartAndEnds() throws {
        let library = try makeLibrary(["Stapel": 30]), id = try deck("Stapel", library).id
        library.setExam(Exam(deck: id, date: inDays(6, library)))
        library.reopen()
        XCTAssertEqual(library.exams.map(\.deck), [id])
        XCTAssertTrue(library.undoLabel.isEmpty)
        library.setExam(Exam(deck: id, date: inDays(-1, library)))
        XCTAssertTrue(library.exams.isEmpty)
        XCTAssertNil(library.errorMessage)
    }

    func testFinalRoundBringsEveryLearnedCardBackAndCleansUp() throws {
        let library = try makeLibrary(["Stapel": 12]), id = try deck("Stapel", library).id
        library.study(id); learn(try XCTUnwrap(library.session)); library.session?.end()
        // Gestern gelernt.
        library.close()
        try SQLiteFile(library.root.appending(path: "collection.anki2"), readOnly: false).run("update revlog set id = id - 86400000 * 5")
        library.reopen()
        XCTAssertNil(library.errorMessage)
        library.setExam(Exam(deck: id, date: inDays(3, library)))
        let exam = try XCTUnwrap(library.exam(for: id)), plan = try XCTUnwrap(library.plan(for: exam))
        XCTAssertTrue(plan.final); XCTAssertEqual(plan.round, 4)
        library.startRound(exam)
        XCTAssertNil(library.errorMessage)
        let session = try XCTUnwrap(library.session)
        XCTAssertEqual(session.left, 4)
        session.revealNow(); session.answer(.good)
        session.end()
        XCTAssertFalse(library.flatDecks.contains(where: \.filtered))
        XCTAssertEqual(try deck("Stapel", library).total, 12)
        XCTAssertEqual(library.plan(for: exam)?.round, 3)
        library.startRound(exam)
        learn(try XCTUnwrap(library.session), .good); library.session?.end()
        XCTAssertEqual(library.plan(for: exam)?.round, 0)
        XCTAssertNil(library.errorMessage)
    }

    func testStudyTimeEndsAfterTheOpenCard() throws {
        let library = try makeLibrary(["Stapel": 10]), id = try deck("Stapel", library).id
        library.study(id)
        let session = try XCTUnwrap(library.session)
        defer { session.end() }
        session.setLimit(1)
        session.tick(30); XCTAssertEqual(session.timeLeft, 30)
        library.sheet = .customStudy(id); session.tick(30); XCTAssertEqual(session.timeLeft, 30); library.sheet = nil
        session.tick(31)
        XCTAssertTrue(session.timeUp); XCTAssertFalse(session.resting); XCTAssertNotNil(session.queued)
        session.revealNow(); session.answer(.easy)
        XCTAssertTrue(session.resting); XCTAssertNil(session.queued); XCTAssertEqual(session.left, 9)
        session.undo()
        XCTAssertFalse(session.resting); XCTAssertNotNil(session.queued); XCTAssertEqual(session.answered, 0)
        session.revealNow(); session.answer(.easy)
        session.setLimit(session.limit)
        XCTAssertNotNil(session.queued); XCTAssertEqual(session.timeLeft, 60)
    }

    func testStudyTimeCanPauseAndIsKept() throws {
        let library = try makeLibrary(["A": 5, "B": 5]), a = try deck("A", library).id
        library.setStudyTime(25); library.study(a)
        let first = try XCTUnwrap(library.session)
        first.tick(60); XCTAssertEqual(first.timeLeft, 1440)
        first.setPaused(true); first.tick(60); XCTAssertEqual(first.timeLeft, 1440, "Pause hält an")
        first.setPaused(false); first.tick(60); XCTAssertEqual(first.timeLeft, 1380)
        first.setPaused(true); first.revealNow(); first.answer(.good); XCTAssertFalse(first.paused, "Weiterlernen hebt die Pause auf")
        first.end()
        first.tick(60); XCTAssertEqual(library.studyTime.left, 1380, "Eine beendete Runde zählt nicht weiter")
        // Zurück in die Übersicht, anderer Stapel, Neustart der App: die Zeit bleibt stehen.
        XCTAssertTrue(library.studyTime.started); XCTAssertEqual(library.studyTime.clock, "23:00")
        library.study(try deck("B", library).id); XCTAssertEqual(library.session?.timeLeft, 1380); library.session?.end()
        library.close()
        let again = try Library(root: library.root)
        XCTAssertEqual(again.studyTime.left, 1380)
        // Gestrige Zeit beginnt neu, ebenso abgelaufene.
        again.studyTime.day = again.studyDay.addingTimeInterval(-86_400); again.renewStudyTime()
        XCTAssertEqual(again.studyTime.left, 1500)
        again.studyTime.spent = 1600; again.study(a)
        XCTAssertEqual(again.session?.timeLeft, 1500); again.session?.end()
    }
}
