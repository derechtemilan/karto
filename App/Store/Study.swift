import Foundation

enum Steps {
    static func format(_ minutes: [Float]) -> String {
        minutes.map { m in
            if m >= 1440, m.truncatingRemainder(dividingBy: 1440) == 0 { return "\(Int(m / 1440))d" }
            if m >= 60, m.truncatingRemainder(dividingBy: 60) == 0 { return "\(Int(m / 60))h" }
            return m < 1 ? "\(Int((m * 60).rounded()))s" : "\(m.formatted(.number.grouping(.never).locale(Locale(identifier: "en"))))m"
        }.joined(separator: " ")
    }
    static func parse(_ text: String) -> [Float]? {
        var result: [Float] = []
        for part in text.split(separator: " ") {
            let unit = part.last!.isLetter ? part.last! : "m"
            guard let value = Float(part.last!.isLetter ? part.dropLast() : part), value > 0,
                  let factor: Float = ["s": 1 / 60, "m": 1, "h": 60, "d": 1440][unit] else { return nil }
            result.append(value * factor)
        }
        return result
    }
}

/// Zusätzliche Lernrunde außerhalb der Tageslimits.
enum StudyMode: String, CaseIterable, Identifiable {
    case new = "Mehr neue Karten", review = "Mehr Wiederholungen", forgot = "Vergessene Karten", ahead = "Vorauslernen", all = "Alle Karten üben"
    var id: String { rawValue }
    var name: String { L(.init(rawValue)) }
    var unit: String { switch self { case .new, .review, .all: Word.card(2); case .forgot, .ahead: Word.day(2) } }
    var question: String { switch self { case .new, .review: L("Heute zusätzlich"); case .forgot: L("Aus den letzten"); case .ahead: L("Fällig in den nächsten"); case .all: L("Höchstens") } }
    var start: Int { switch self { case .new: 10; case .review: 50; case .all: 100; case .forgot, .ahead: 1 } }
    func unit(for amount: Int) -> String { self == .forgot || self == .ahead ? Word.day(amount) : Word.card(amount) }
}

extension Library {
    /// Legt die Runde an und nennt den Stapel, in dem sie liegt. nil, wenn es nichts zu lernen gibt.
    func prepare(_ mode: StudyMode, amount: Int, deck: Int64) -> Int64? {
        let deck = source(of: deck), n = max(1, amount)
        return change(nil) { core in
            let chapters = mode == .new ? openChapters(of: deck) : []
            guard !chapters.isEmpty else { return try core.startExtra(mode, amount: n, deck: deck) }
            // Ein Schritt für „Rückgängig“. Nach jedem Teil wird zusammengefasst, weil der Kern nur die letzten 30 Schritte behält.
            let step = try core.beginStep(mode.name)
            let target = try core.startExtra(mode, amount: n, deck: deck); try core.mergeStep(step)
            for chapter in chapters { try core.allowMoreNew(chapter.id, by: n, day: chapter.day); try core.mergeStep(step) }
            return target
        }
    }

    /// Alle Kapitel eines Stapels, die heute neue Karten bringen. Jedes hat sein eigenes Tageslimit und bremst sonst den Oberstapel.
    /// Kapitel mit Limit 0 fehlen: Sie sollen keine neuen Karten bringen, etwa weil eine Prüfung sie auslässt.
    private func openChapters(of id: Int64) -> [(id: Int64, day: Int)] {
        guard let root = deck(id), let day = try? core.today().number else { return [] }
        return (flatDecks + flatArchive).filter { !$0.filtered && $0.path.hasPrefix(root.path + "::") }.compactMap { chapter in
            guard let details = try? core.details(of: chapter.id), !details.filtered else { return nil }
            let today = details.newToday.flatMap { $0.day == day ? $0.limit : nil }
            return (today ?? details.newLimit ?? Int(preset(for: chapter.id)?.config.config.newPerDay ?? 0)) > 0 ? (chapter.id, day) : nil
        }
    }

    /// Der Stapel, aus dem ein Übungsstapel seine Karten holt. Andere Stapel bleiben, wie sie sind.
    /// Der Übungsstapel wird vor dem Füllen geleert, aus sich selbst fände er nichts.
    private func source(of id: Int64) -> Int64 {
        guard deck(id)?.filtered == true, let search = try? core.details(of: id).search else { return id }
        return flatDecks.first { deck in
            guard !deck.filtered, let text = try? core.searchTerm(deck: deck.path) else { return false }
            return search == text || search.hasSuffix(" " + text)
        }?.id ?? id
    }
}
