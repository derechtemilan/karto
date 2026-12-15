import AnkiCore
import Foundation

/// Prüfungstermin eines Stapels. Liegt in der Konfiguration der Sammlung und wandert deshalb mit dem Sync.
struct Exam: Codable, Equatable, Identifiable {
    var deck: Int64
    /// Tag der Prüfung als „2026-12-31“.
    var day: String
    /// So viele Tage vor der Prüfung kommt nichts Neues mehr, nur noch die Schlussrunde.
    var finalDays = 3
    /// Kapitel, die nicht drankommen.
    var excluded: [Int64] = []
    var id: Int64 { deck }

    var date: Date { Self.format.date(from: day) ?? .distantPast }
    init(deck: Int64, date: Date, finalDays: Int = 3, excluded: [Int64] = []) {
        self.deck = deck; day = Self.format.string(from: date); self.finalDays = finalDays; self.excluded = excluded
    }
    private static let format: DateFormatter = {
        let format = DateFormatter()
        format.calendar = Calendar(identifier: .gregorian); format.locale = Locale(identifier: "en_US_POSIX"); format.dateFormat = "yyyy-MM-dd"
        return format
    }()
}

/// Alle Termine und die Tageslimits, die Karto dafür heute gesetzt hat.
struct ExamBook: Codable, Equatable {
    var exams: [Exam] = []
    var day = 0
    var limits: [String: Int] = [:]
    /// Auswahlstapel der laufenden Schlussrunde.
    var round: Int64?
}

/// Was für eine Prüfung heute ansteht.
struct ExamPlan: Equatable {
    /// Tage bis zur Prüfung, 0 am Tag selbst.
    let daysLeft: Int
    /// Tage, auf die sich die neuen Karten noch verteilen.
    let learnDays: Int
    /// Neue Karten, die noch nie dran waren.
    let newLeft: Int
    let perDay: Int
    /// true, sobald die Schlussrunde läuft.
    let final: Bool
    /// Karten, die heute in der Schlussrunde dran sind.
    let round: Int

    var countdown: String { switch daysLeft { case 0: L("Prüfung heute"); case 1: L("Prüfung morgen"); default: L("Prüfung in \(daysLeft) Tagen") } }

    /// Verteilt die neuen Karten gleichmäßig. Schon heute gelernte zählen mit, damit die Menge tagsüber gleich bleibt.
    static func spread(_ cards: Int, over days: Int) -> Int { (cards + max(1, days) - 1) / max(1, days) }
    /// Neue Karten kommen bis zur Prüfung noch ein paarmal wieder.
    func minutes(seconds: Double, due: Int) -> Int {
        StudyStats.minutes(new: perDay, learn: 0, due: due + perDay * min(2, learnDays / 5), seconds: seconds)
    }
}

extension Library {
    nonisolated static let examKey = "kartoExams"

    func exam(for deck: Int64) -> Exam? { examBook.exams.first { $0.deck == deck } }
    /// Prüfung, die für einen Stapel gilt: seine eigene oder die des nächsten Oberstapels. Weggelassene Kapitel gehören nicht dazu.
    func examCovering(_ deck: Deck) -> Exam? {
        var path = deck.path, below: [Int64] = []
        while true {
            if let here = flatDecks.first(where: { $0.path == path }) {
                if let exam = exam(for: here.id) { return exam.excluded.contains(where: below.contains) ? nil : exam }
                below.append(here.id)
            }
            guard let cut = path.range(of: "::", options: .backwards) else { return nil }
            path = String(path[..<cut.lowerBound])
        }
    }
    /// Anstehende Prüfungen, die nächste zuerst.
    var exams: [Exam] { examBook.exams.filter { exam in flatDecks.contains { $0.id == exam.deck } }.sorted { $0.day < $1.day } }

    func loadExams() -> ExamBook {
        var key = Anki_Generic_String(); key.val = Self.examKey
        return (try? client.getConfigJson(key)).flatMap { try? JSONDecoder().decode(ExamBook.self, from: $0.json) } ?? ExamBook()
    }

    func setExam(_ exam: Exam) {
        examBook.exams.removeAll { $0.deck == exam.deck }
        examBook.exams.append(exam)
        refreshExams(force: true)
    }
    func removeExam(_ deck: Int64) {
        examBook.exams.removeAll { $0.deck == deck }
        refreshExams(force: true)
    }

    /// Der heutige Lerntag. Er beginnt nicht um Mitternacht, sondern zu der in den Einstellungen gewählten Stunde.
    private func today() throws -> (number: Int, date: Date) {
        let timing = try client.schedTimingToday()
        return (Int(timing.daysElapsed), Calendar.current.startOfDay(for: Date(timeIntervalSince1970: TimeInterval(timing.nextDayAt) - 86_400)))
    }
    var studyDay: Date { (try? today().date) ?? Calendar.current.startOfDay(for: .now) }

    private func scope(_ exam: Exam) -> String? {
        guard let root = deck(exam.deck) else { return nil }
        return (["deck:" + quoted(root.path)] + exam.excluded.compactMap { deck($0).map { "-deck:" + quoted($0.path) } }).joined(separator: " ")
    }
    private func count(_ query: String) throws -> Int { try search(query, sort: "noteCrt", reverse: false).count }

    func plan(for exam: Exam) -> ExamPlan? {
        guard let scope = scope(exam), let today = try? today(), let left = Calendar.current.dateComponents([.day], from: today.date, to: exam.date).day, left >= 0,
              let new = try? count(scope + " is:new -is:suspended") else { return nil }
        var id = DeckID(); id.did = exam.deck
        let started = max(0, Int((try? client.countsForDeckToday(id).new) ?? 0))
        let learnDays = max(1, left - exam.finalDays), final = left <= exam.finalDays
        var round = 0
        if final {
            let open = (try? count(roundQuery(scope, exam, left))) ?? 0, done = (try? count(scope + " rated:1 -introduced:1")) ?? 0
            round = min(open, max(0, ExamPlan.spread(open + done, over: left) - done))
        }
        return ExamPlan(daysLeft: left, learnDays: final ? max(1, left) : learnDays, newLeft: new, perDay: new == 0 ? 0 : ExamPlan.spread(new + started, over: final ? left : learnDays), final: final, round: round)
    }
    /// Gelernte Karten, die seit Beginn der Schlussrunde noch nicht dran waren.
    private func roundQuery(_ scope: String, _ exam: Exam, _ left: Int) -> String { scope + " -is:new -is:learn -is:suspended -rated:\(exam.finalDays - left + 1)" }

    /// Setzt die Tageslimits der Prüfungsstapel. Es sind Ankis Werte für „nur heute“, sie verfallen von selbst.
    /// Vom Nutzer gesetzte Tageswerte bleiben stehen. Schreiben leert den Verlauf von „Rückgängig“, deshalb geschieht es nur, wenn sich etwas ändert.
    func refreshExams(force: Bool = false) {
        guard force || !examBook.exams.isEmpty || !examBook.limits.isEmpty || examBook.round != nil, !studying else { return }
        do {
            let today = try today(), day = UInt32(today.number)
            var book = examBook, changed = force
            let old = book.day == today.number ? book.limits : [:]
            book.exams.removeAll { $0.date < today.date }
            if let round = book.round {
                if deck(round)?.filtered == true { var r = Anki_Decks_DeckIds(); r.dids = [round]; _ = try client.removeDecks(r) }
                book.round = nil
            }

            var wanted: [Int64: Int] = [:]
            // Die nächste Prüfung kommt zuletzt und hat damit Vorrang.
            for exam in book.exams.sorted(by: { $0.day > $1.day }) {
                guard let root = deck(exam.deck), !isArchived(root), let plan = plan(for: exam) else { continue }
                let left = exam.excluded.compactMap { deck($0)?.path }
                for deck in flatDecks where !deck.filtered && (deck.id == root.id || deck.path.hasPrefix(root.path + "::")) {
                    let out = left.contains { deck.path == $0 || deck.path.hasPrefix($0 + "::") }
                    // Ohne neue Karten bleibt das übliche Limit, damit später ergänzte nicht verschwinden.
                    if out || plan.newLeft > 0 { wanted[deck.id] = out ? 0 : plan.perDay }
                }
            }

            var limits: [String: Int] = [:]
            for id in Set(wanted.keys).union(old.keys.compactMap { Int64($0) }) {
                var key = DeckID(); key.did = id
                guard deck(id) != nil, var item = try? client.getDeck(key), case .normal(var normal)? = item.kind else { continue }
                let now = normal.hasNewLimitToday && normal.newLimitToday.today == day ? Int(normal.newLimitToday.limit) : nil
                if let now, old[String(id)] != now { continue }
                if let new = wanted[id] {
                    limits[String(id)] = new
                    if now == new { continue }
                    normal.newLimitToday.limit = UInt32(new); normal.newLimitToday.today = day
                    if new > 0, !(normal.hasReviewLimitToday && normal.reviewLimitToday.today == day) { normal.reviewLimitToday.limit = 9999; normal.reviewLimitToday.today = day }
                } else {
                    normal.clearNewLimitToday()
                    if normal.reviewLimitToday.limit == 9999 { normal.clearReviewLimitToday() }
                }
                item.kind = .normal(normal)
                _ = try client.updateDeck(item); changed = true
            }
            book.day = today.number; book.limits = limits
            guard changed || book != examBook else { return }
            try saveExams(book)
            reload()
        } catch { errorMessage = error.localizedDescription }
    }
    private func saveExams(_ book: ExamBook) throws {
        var request = Anki_Config_SetConfigJsonRequest(); request.key = Self.examKey; request.valueJson = try JSONEncoder().encode(book)
        try client.setConfigJsonNoUndo(request)
        examBook = book
    }

    // MARK: Schlussrunde

    /// Jede gelernte Karte kommt vor der Prüfung noch einmal dran, die unsichersten zuerst. Antworten zählen ganz normal.
    func startRound(_ exam: Exam) {
        session?.end()
        refreshExams()
        guard let scope = scope(exam), let plan = plan(for: exam), plan.round > 0, let name = deck(exam.deck)?.name else { return }
        let id = perform { client -> Int64 in
            var update = try client.getOrCreateFilteredDeck(DeckID())
            var term = Anki_Decks_Deck.Filtered.SearchTerm()
            term.search = roundQuery(scope, exam, plan.daysLeft); term.limit = UInt32(plan.round); term.order = .retrievabilityAscending
            update.name = L("Schlussrunde \(name)"); update.config.searchTerms = [term]; update.config.reschedule = true
            let id = try client.addOrUpdateFilteredDeck(update).id
            var book = examBook; book.round = id
            try saveExams(book)
            return id
        }
        guard let id else { return }
        #if os(macOS)
        go(.deck(exam.deck))
        #endif
        session = ReviewSession(library: self, deckID: id)
    }
    /// Räumt den Auswahlstapel weg. Offene Karten liegen danach wieder in ihrem Stapel.
    func roundEnded(_ deck: Int64) { if deck == examBook.round { refreshExams() } }
}
