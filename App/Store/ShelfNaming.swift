import Foundation

/// Welche Unterlagen ein Auftrag meint: beim Namen genannt oder mit Nummer, zum Beispiel „Kapitel 6 und 7“ oder diktiert „Kapiteln sechs und sieben“.
enum ShelfNaming {
    /// Dateien, deren ganzer Name vorkommt. Längere Namen zuerst, sonst träfe „Teil I“ auch „Teil II“.
    static func titles(in question: String, _ files: [ShelfFile]) -> [ShelfFile] {
        var rest = question.lowercased()
        var hits: Set<UUID> = []
        for file in files.sorted(by: { $0.title.count > $1.title.count }) {
            let title = file.title.lowercased()
            let forms = ["„\(title)“", "“\(title)”"] + (title.count > 3 ? [title] : [])
            guard let form = forms.first(where: rest.contains) else { continue }
            hits.insert(file.id)
            rest = rest.replacingOccurrences(of: form, with: " ")
        }
        return files.filter { hits.contains($0.id) }
    }

    /// Dateien zu den genannten Nummern. „Kapitel 6“ trifft „Kapitel 6.pdf“, sonst „06_Varianzanalyse.pdf“, sonst eine Datei mit einer 6 im Namen.
    static func numbered(in question: String, _ files: [ShelfFile]) -> [ShelfFile] {
        let titles = files.map { tokens($0.title) }
        var hits: Set<Int> = []
        for (kind, number) in mentions(question) {
            func find(_ fits: ([String]) -> Bool) -> [Int] { titles.indices.filter { fits(titles[$0]) } }
            var found = find { title in title.indices.dropLast().contains { kind.contains(title[$0]) && Int(title[$0 + 1]) == number } }
            // „Tutorial 2“ meint nicht Vorlesung 2.
            if found.isEmpty, kind == general {
                found = find { $0.first.flatMap(Int.init) == number }
                if found.isEmpty { found = find { $0.contains { Int($0) == number } } }
            }
            hits.formUnion(found)
        }
        return hits.sorted().map { files[$0] }
    }

    private static let general: Set<String> = [
        "kapitel", "kapiteln", "vorlesung", "vorlesungen", "pdf", "pdfs", "datei", "dateien", "dokument", "dokumente", "dokumenten", "unterlage", "unterlagen", "skript", "skripte", "skripten",
        "foliensatz", "foliensätze", "foliensätzen", "einheit", "einheiten", "woche", "wochen", "lektion", "lektionen", "thema", "themen",
        "chapter", "chapters", "lecture", "lectures", "file", "files", "document", "documents", "unit", "units", "week", "weeks", "session", "sessions", "lesson", "lessons"]
    private static let special: [Set<String>] = [
        ["tutorial", "tutorials", "tutorium", "tutorien"], ["übung", "übungen", "übungsblatt", "übungsblätter", "blatt", "aufgabenblatt", "exercise", "exercises", "sheet", "sheets"], ["klausur", "klausuren", "altklausur", "exam", "exams"]]
    /// Eine Zahl dahinter ist keine Nummer einer Datei.
    private static let places: Set<String> = ["seite", "seiten", "folie", "folien", "aufgabe", "aufgaben", "frage", "fragen", "abschnitt", "page", "pages", "slide", "slides", "question", "questions", "task", "section"]
    /// Eine Zahl davor ist eine Menge.
    private static let amounts: Set<String> = places.union(["karte", "karten", "anki", "ankis", "lernkarten", "punkte", "stück", "minuten", "tage", "beispiele", "card", "cards", "flashcards", "points", "minutes", "days", "examples"])
    private static let words: [String: Int] = {
        let lists = [["eins", "zwei", "drei", "vier", "fünf", "sechs", "sieben", "acht", "neun", "zehn", "elf", "zwölf", "dreizehn", "vierzehn", "fünfzehn"],
                     ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen"]]
        return Dictionary(uniqueKeysWithValues: lists.flatMap { $0.enumerated().map { ($0.element, $0.offset + 1) } })
    }()
    private static let ordinals: [String: Int] = {
        var all: [String: Int] = [:]
        for (i, stem) in ["erst", "zweit", "dritt", "viert", "fünft", "sechst", "siebt", "acht", "neunt", "zehnt", "elft", "zwölft"].enumerated() { for end in ["e", "en", "es", "er", "em"] { all[stem + end] = i + 1 } }
        for (i, word) in ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth", "eleventh", "twelfth"].enumerated() { all[word] = i + 1 }
        return all
    }()

    private static func tokens(_ text: String) -> [String] { text.lowercased().precomposedStringWithCanonicalMapping.matches(of: /\d+|\p{L}+|[\-–.!?,&]/).map { String($0.0) } }

    /// Genannte Nummern, jeweils mit den Wörtern für die Art der Unterlage.
    private static func mentions(_ question: String) -> [(kind: Set<String>, number: Int)] {
        let all = tokens(question)
        var found: [(kind: Set<String>, number: Int)] = []
        var kind: Set<String>?, last: Int?, gap = 0
        func number(_ i: Int) -> Int? { all.indices.contains(i) ? (all[i].count <= 3 ? Int(all[i]) : nil) ?? words[all[i]] : nil }
        /// Steht direkt hinter „Kapitel“ oder setzt die Aufzählung fort, wie die 7 in „Kapitel 6 und 7“.
        func listed(_ i: Int) -> Bool { gap == 0 || (last != nil && gap == 1 && ["und", "and", "bis", "to", "through", "&", ",", "-", "–", "oder", "or"].contains(all[i - 1])) }
        for i in all.indices {
            let token = all[i]
            if let next = general.contains(token) ? general : special.first(where: { $0.contains(token) }) {
                kind = next; last = nil; gap = 0
                // „das 6. Kapitel“, „im sechsten Kapitel“
                if i > 0, let n = ordinals[all[i - 1]] { found.append((next, n)) }
                else if i > 1, all[i - 1] == ".", let n = Int(all[i - 2]) { found.append((next, n)) }
            } else if let n = number(i), let now = kind {
                // Zu weit weg vom letzten Kapitel gehört die Zahl zu etwas anderem.
                if gap <= 5, !places.contains(all[i - 1]), listed(i) || !all[(i + 1)...].prefix(2).contains(where: amounts.contains) {
                    if let start = last, i > 1, ["-", "–", "bis", "to", "through"].contains(all[i - 1]), number(i - 2) == start, start < n, n - start <= 30 {
                        found += ((start + 1)...n).map { (now, $0) }
                    } else { found.append((now, n)) }
                    last = n; gap = 0
                }
            } else if ["!", "?"].contains(token) || (token == "." && i > 0 && number(i - 1) == nil) { kind = nil; last = nil }
            else if token != "," || gap == 0 { gap += 1 }
        }
        return found
    }
}
