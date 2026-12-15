import AnkiCore
import Foundation

enum SettingsPage: String, CaseIterable, Identifiable {
    case appearance = "Darstellung", learning = "Lernen", agent = "Agent", account = "Konto", sync = "Sync", data = "Daten"
    var id: String { rawValue }
    var glyph: Glyph { switch self { case .appearance: .palette; case .learning: .brain; case .agent: .agent; case .account: .user; case .sync: .move; case .data: .storage } }
}

typealias DeckConfig = Anki_DeckConfig_DeckConfig.Config

/// Arbeitskopie aller Optionen eines Stapels.
struct PresetDraft: Equatable {
    var preset = Anki_DeckConfig_DeckConfig()
    var limits = Anki_DeckConfig_DeckConfigsForUpdate.CurrentDeck.Limits()
    var newIgnoresReviews = false
    var parentLimits = false
    var fsrs = false
    var children = false
    var removed: [Int64] = []
    var config: DeckConfig { get { preset.config } set { preset.config = newValue } }
}

/// Eine Einstellung. Seite, Stapeloptionen und Agent benutzen dieselbe Beschreibung.
struct Setting: Identifiable, Hashable {
    enum Kind { case toggle, number(ClosedRange<Int>, unit: String), decimal(ClosedRange<Double>, step: Double, digits: Int), percent(ClosedRange<Double>), steps, choice([(value: String, name: String)]), week }
    enum Scope { case app, collection, preset }
    enum Section: String, CaseIterable, Identifiable {
        case general = "Allgemein", limits = "Tageslimits", new = "Neue Karten", lapses = "Nach Fehlern", memory = "Gedächtnis", order = "Reihenfolge", bury = "Zurückstellen"
        case audio = "Ton", timer = "Zeit", auto = "Automatisch aufdecken", easy = "Ruhigere Tage", advanced = "Erweitert"
        var id: String { rawValue }
        var glyph: Glyph { switch self { case .general: .settings; case .limits: .target; case .new: .add; case .lapses: .retry; case .memory: .brain; case .order: .sort; case .bury: .moon; case .audio: .volume; case .timer: .time; case .auto: .play; case .easy: .calendar; case .advanced: .filter } }
    }

    let key: String, name: String
    var help = ""
    let kind: Kind
    var scope = Scope.preset
    var section = Section.general
    /// Gilt nur ohne FSRS.
    var classic = false
    var read: (PresetDraft) -> String = { _ in "" }
    var write: (inout PresetDraft, String) -> Void = { _, _ in }

    var id: String { key }
    var rawValue: String { key }
    var perDeck: Bool { scope == .preset }
    static func == (a: Setting, b: Setting) -> Bool { a.key == b.key }
    func hash(into hasher: inout Hasher) { hasher.combine(key) }
    init?(rawValue: String) { guard let found = Self.all.first(where: { $0.key == rawValue }) else { return nil }; self = found }
    private init(_ key: String, _ name: String, _ kind: Kind, help: String = "", scope: Scope = .preset, section: Section = .general, classic: Bool = false,
                 read: @escaping (PresetDraft) -> String = { _ in "" }, write: @escaping (inout PresetDraft, String) -> Void = { _, _ in }) {
        self.key = key; self.name = name; self.kind = kind; self.help = help; self.scope = scope; self.section = section; self.classic = classic; self.read = read; self.write = write
    }

    // MARK: Werte

    /// Bringt eine Eingabe in die gespeicherte Form oder lehnt sie ab.
    func normalize(_ text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespaces)
        let number = Double(text.replacingOccurrences(of: ",", with: "."))
        switch kind {
        case .toggle: return Bool(text).map(String.init)
        case .number(let range, _): if text.isEmpty, optional { return "" }; return Int(text).flatMap { range.contains($0) ? String($0) : nil }
        case .decimal(let range, _, let digits): return number.flatMap { range.contains($0) ? Self.decimal($0, digits) : nil }
        case .percent(let range): return number.map { $0 > 1 ? $0 / 100 : $0 }.flatMap { range.contains($0) ? Self.decimal($0, 2) : nil }
        case .steps: return Steps.parse(text).map(Steps.format)
        case .choice(let options): return options.contains { $0.value == text } ? text : nil
        case .week:
            let days = text.split(separator: " ").compactMap { Double($0) }
            return days.count == 7 && days.allSatisfy { (0...1).contains($0) } ? days.map { Self.decimal($0, 1) }.joined(separator: " ") : nil
        }
    }
    /// Leeres Feld heißt: keine eigene Grenze.
    var optional: Bool { ["new_this_deck", "reviews_this_deck", "new_today", "reviews_today"].contains(key) }

    static func decimal(_ value: Double, _ digits: Int) -> String { String(format: "%.\(digits)f", locale: Locale(identifier: "en_US_POSIX"), value) }

    /// Erlaubte Werte, so wie der Agent sie sieht.
    var format: String {
        switch kind {
        case .toggle: "true | false"
        case .number(let range, let unit): "\(range.lowerBound) bis \(range.upperBound) \(unit)\(optional ? ", leer für keine" : "")"
        case .decimal(let range, _, _): "\(range.lowerBound) bis \(range.upperBound)"
        case .percent(let range): "\(range.lowerBound) bis \(range.upperBound)"
        case .steps: "Schritte wie 1m 10m 1d"
        case .choice(let options): options.map { "\($0.value) (\($0.name))" }.joined(separator: " | ")
        case .week: "sieben Werte für Montag bis Sonntag, je 1.0 normal, 0.5 weniger, 0.0 möglichst nichts"
        }
    }
    func display(_ value: String) -> String {
        switch kind {
        case .toggle: value == "true" ? "An" : "Aus"
        case .number(_, let unit): value.isEmpty ? "Keine" : unit.isEmpty ? value : "\(value) \(unit)"
        case .percent: Double(value).map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? value
        case .decimal: value.replacingOccurrences(of: ".", with: ",")
        case .choice(let options): options.first { $0.value == value }?.name ?? value
        case .steps, .week: value
        }
    }

    // MARK: Liste

    static let appearance = Setting("appearance", "Darstellung", .choice([("system", "System"), ("light", "Hell"), ("dark", "Dunkel")]), scope: .app)
    static let fsrs = Setting("fsrs", "FSRS", .toggle, help: "Berechnet aus deinen Antworten, wann eine Karte wieder dran ist. Gilt für alle Stapel.", scope: .collection, section: .memory,
                              read: { String($0.fsrs) }, write: { $0.fsrs = $1 == "true" })
    static let dayStart = Setting("day_start", "Neuer Tag beginnt um", .number(0...23, unit: "Uhr"), scope: .collection)
    static let learnAhead = Setting("learn_ahead_minutes", "Vorauslernen", .number(0...1440, unit: "Min"), help: "Karten im Lernschritt kommen so viel früher, wenn sonst nichts mehr da ist.", scope: .collection)
    static let newPerDay = int("new_per_day", "Neue Karten pro Tag", 0...9999, "", .limits, \.newPerDay)
    static let reviewsPerDay = int("reviews_per_day", "Wiederholungen pro Tag", 0...9999, "", .limits, \.reviewsPerDay)
    static let retention = Setting("desired_retention", "Zielquote", .percent(0.7...0.97), help: "So viel möchtest du behalten. Höher heißt öfter wiederholen.", section: .memory,
                                   read: { decimal(Double($0.config.desiredRetention), 2) }, write: { $0.config.desiredRetention = Float($1) ?? 0.9 })
    static let learnSteps = Setting("learn_steps", "Lernschritte", .steps, help: "Abstände, bis eine neue Karte als gelernt gilt.", section: .new, read: { Steps.format($0.config.learnSteps) }, write: { $0.config.learnSteps = Steps.parse($1) ?? [] })
    static let relearnSteps = Setting("relearn_steps", "Schritte nach Fehler", .steps, section: .lapses, read: { Steps.format($0.config.relearnSteps) }, write: { $0.config.relearnSteps = Steps.parse($1) ?? [] })

    static let all: [Setting] = [appearance, fsrs, dayStart, learnAhead] + presetOnly
    static let allCases = all

    private static let presetOnly: [Setting] = [
        newPerDay, reviewsPerDay,
        limit("new_this_deck", "Neue Karten, nur dieser Stapel", { $0.hasNew ? $0.new : nil }, { if let v = $1 { $0.new = v } else { $0.clearNew() } }),
        limit("reviews_this_deck", "Wiederholungen, nur dieser Stapel", { $0.hasReview ? $0.review : nil }, { if let v = $1 { $0.review = v } else { $0.clearReview() } }),
        limit("new_today", "Neue Karten, nur heute", { $0.hasNewToday && $0.newTodayActive ? $0.newToday : nil }, { if let v = $1 { $0.newToday = v } else { $0.clearNewToday() }; $0.newTodayActive = $1 != nil }),
        limit("reviews_today", "Wiederholungen, nur heute", { $0.hasReviewToday && $0.reviewTodayActive ? $0.reviewToday : nil }, { if let v = $1 { $0.reviewToday = v } else { $0.clearReviewToday() }; $0.reviewTodayActive = $1 != nil }),
        Setting("new_ignores_review_limit", "Neue Karten trotz vollem Wiederholungslimit", .toggle, help: "Gilt für alle Stapel.", section: .limits, read: { String($0.newIgnoresReviews) }, write: { $0.newIgnoresReviews = $1 == "true" }),
        Setting("parent_limits", "Limits der Oberstapel gelten mit", .toggle, help: "Auch wenn du nur ein Kapitel lernst. Gilt für alle Stapel.", section: .limits, read: { String($0.parentLimits) }, write: { $0.parentLimits = $1 == "true" }),

        learnSteps,
        int("graduating_days", "Abstand nach dem Lernen", 1...9999, "Tage", .new, \.graduatingIntervalGood, classic: true),
        int("easy_days", "Abstand bei Einfach", 1...9999, "Tage", .new, \.graduatingIntervalEasy, classic: true),
        choice("new_insert_order", "Neue Karten einreihen", .new, \.newCardInsertOrder, [(.due, "in_order", "Der Reihe nach"), (.random, "random", "Zufällig")]),

        relearnSteps,
        int("lapse_minimum_days", "Kleinster Abstand nach Fehler", 1...9999, "Tage", .lapses, \.minimumLapseInterval),
        int("leech_threshold", "Problemkarte ab", 1...9999, "Fehlern", .lapses, \.leechThreshold),
        choice("leech_action", "Problemkarten", .lapses, \.leechAction, [(.suspend, "suspend", "Aussetzen"), (.tagOnly, "tag", "Nur markieren")]),

        retention,
        int("max_interval_days", "Höchster Abstand", 1...36500, "Tage", .memory, \.maximumReviewInterval),

        choice("new_gather", "Neue Karten auswählen", .order, \.newCardGatherPriority, [(.deck, "deck", "Stapel für Stapel"), (.deckThenRandomNotes, "deck_random", "Je Stapel zufällig"), (.lowestPosition, "oldest", "Älteste zuerst"), (.highestPosition, "newest", "Neueste zuerst"), (.randomNotes, "random_notes", "Zufällige Notizen"), (.randomCards, "random_cards", "Zufällige Karten")]),
        choice("new_sort", "Neue Karten sortieren", .order, \.newCardSortOrder, [(.template, "type", "Nach Kartentyp"), (.noSort, "none", "Wie ausgewählt"), (.templateThenRandom, "type_random", "Kartentyp, dann zufällig"), (.randomNoteThenTemplate, "note_random", "Notiz zufällig, dann Kartentyp"), (.randomCard, "random", "Zufällig")]),
        mix("new_mix", "Neue Karten kommen", \.newMix),
        mix("interday_mix", "Lernkarten von gestern kommen", \.interdayLearningMix),
        choice("review_order", "Wiederholungen sortieren", .order, \.reviewOrder, [(.day, "due", "Nach Fälligkeit"), (.dayThenDeck, "due_deck", "Fälligkeit, dann Stapel"), (.deckThenDay, "deck_due", "Stapel, dann Fälligkeit"), (.intervalsAscending, "short_first", "Kurze Abstände zuerst"), (.intervalsDescending, "long_first", "Lange Abstände zuerst"), (.easeAscending, "hard_first", "Schwere zuerst"), (.easeDescending, "easy_first", "Leichte zuerst"), (.retrievabilityAscending, "forgotten_first", "Fast vergessene zuerst"), (.retrievabilityDescending, "remembered_first", "Sichere zuerst"), (.relativeOverdueness, "overdue", "Überfällige zuerst"), (.random, "random", "Zufällig"), (.added, "added", "Älteste zuerst"), (.reverseAdded, "added_newest", "Neueste zuerst")]),

        toggle("bury_new", "Neue Geschwister bis morgen", .bury, \.buryNew, help: "Karten derselben Notiz kommen nicht am selben Tag."),
        toggle("bury_reviews", "Wiederholungen von Geschwistern bis morgen", .bury, \.buryReviews),
        toggle("bury_interday", "Lernkarten von Geschwistern bis morgen", .bury, \.buryInterdayLearning),

        Setting("autoplay", "Ton automatisch abspielen", .toggle, section: .audio, read: { String(!$0.config.disableAutoplay) }, write: { $0.config.disableAutoplay = $1 != "true" }),
        Setting("replay_question", "Bei der Antwort auch die Frage wiederholen", .toggle, section: .audio, read: { String(!$0.config.skipQuestionWhenReplayingAnswer) }, write: { $0.config.skipQuestionWhenReplayingAnswer = $1 != "true" }),

        int("answer_time_cap", "Antwortzeit zählt höchstens", 1...7200, "Sek", .timer, \.capAnswerTimeToSecs, help: "Damit Pausen die Statistik nicht verfälschen."),
        toggle("show_timer", "Zeit anzeigen", .timer, \.showTimer),
        toggle("stop_timer_on_answer", "Bei der Antwort anhalten", .timer, \.stopTimerOnAnswer),

        seconds("question_seconds", "Frage zeigen", \.secondsToShowQuestion, help: "0 heißt: nicht automatisch."),
        choice("question_action", "Danach", .auto, \.questionAction, [(.showAnswer, "show_answer", "Antwort zeigen"), (.showReminder, "remind", "Nur erinnern")]),
        seconds("answer_seconds", "Antwort zeigen", \.secondsToShowAnswer, help: "0 heißt: nicht automatisch."),
        choice("answer_action", "Danach ", .auto, \.answerAction, [(.buryCard, "bury", "Bis morgen zurückstellen"), (.answerAgain, "again", "Nochmal"), (.answerHard, "hard", "Schwer"), (.answerGood, "good", "Gut"), (.showReminder, "remind", "Nur erinnern")]),
        toggle("wait_for_audio", "Ton erst zu Ende spielen", .auto, \.waitForAudio),

        Setting("easy_days_week", "Wochentage", .week, section: .easy, read: { d in (d.config.easyDaysPercentages.count == 7 ? d.config.easyDaysPercentages : Array(repeating: 1, count: 7)).map { decimal(Double($0), 1) }.joined(separator: " ") },
                write: { $0.config.easyDaysPercentages = $1.split(separator: " ").compactMap { Float($0) } }),

        factor("initial_ease", "Anfangsfaktor", 1.31...5, \.initialEase), factor("easy_multiplier", "Faktor bei Einfach", 1...5, \.easyMultiplier),
        factor("interval_multiplier", "Faktor für alle Abstände", 0.5...2, \.intervalMultiplier), factor("hard_multiplier", "Faktor bei Schwer", 0.5...1.3, \.hardMultiplier),
        factor("lapse_multiplier", "Faktor nach Fehler", 0...1, \.lapseMultiplier),
    ]

    private static func int(_ key: String, _ name: String, _ range: ClosedRange<Int>, _ unit: String, _ section: Section, _ path: WritableKeyPath<DeckConfig, UInt32>, help: String = "", classic: Bool = false) -> Setting {
        Setting(key, name, .number(range, unit: unit), help: help, section: section, classic: classic, read: { String($0.config[keyPath: path]) }, write: { $0.config[keyPath: path] = UInt32($1) ?? 0 })
    }
    private static func toggle(_ key: String, _ name: String, _ section: Section, _ path: WritableKeyPath<DeckConfig, Bool>, help: String = "") -> Setting {
        Setting(key, name, .toggle, help: help, section: section, read: { String($0.config[keyPath: path]) }, write: { $0.config[keyPath: path] = $1 == "true" })
    }
    private static func factor(_ key: String, _ name: String, _ range: ClosedRange<Double>, _ path: WritableKeyPath<DeckConfig, Float>) -> Setting {
        Setting(key, name, .decimal(range, step: 0.05, digits: 2), section: .advanced, classic: true, read: { decimal(Double($0.config[keyPath: path]), 2) }, write: { $0.config[keyPath: path] = Float($1) ?? 1 })
    }
    private static func seconds(_ key: String, _ name: String, _ path: WritableKeyPath<DeckConfig, Float>, help: String) -> Setting {
        Setting(key, name, .number(0...600, unit: "Sek"), help: help, section: .auto, read: { String(Int($0.config[keyPath: path].rounded())) }, write: { $0.config[keyPath: path] = Float($1) ?? 0 })
    }
    private static func choice<T: Equatable>(_ key: String, _ name: String, _ section: Section, _ path: WritableKeyPath<DeckConfig, T>, _ options: [(T, String, String)]) -> Setting {
        Setting(key, name, .choice(options.map { ($0.1, $0.2) }), section: section, read: { d in options.first { $0.0 == d.config[keyPath: path] }?.1 ?? options[0].1 },
                write: { d, v in if let match = options.first(where: { $0.1 == v }) { d.config[keyPath: path] = match.0 } })
    }
    private static func mix(_ key: String, _ name: String, _ path: WritableKeyPath<DeckConfig, DeckConfig.ReviewMix>) -> Setting {
        choice(key, name, .order, path, [(.mixWithReviews, "mixed", "Gemischt mit Wiederholungen"), (.afterReviews, "after", "Nach den Wiederholungen"), (.beforeReviews, "before", "Vor den Wiederholungen")])
    }
    private typealias Limits = Anki_DeckConfig_DeckConfigsForUpdate.CurrentDeck.Limits
    private static func limit(_ key: String, _ name: String, _ get: @escaping (Limits) -> UInt32?, _ set: @escaping (inout Limits, UInt32?) -> Void) -> Setting {
        Setting(key, name, .number(0...9999, unit: ""), section: .limits, read: { get($0.limits).map(String.init) ?? "" }, write: { set(&$0.limits, UInt32($1)) })
    }
}

struct SettingError: LocalizedError {
    let setting: Setting, value: String
    var errorDescription: String? { "„\(value)“ passt nicht zu \(setting.name). Erlaubt: \(setting.format)" }
}

extension Library {
    func presets(for deck: Int64) throws -> Anki_DeckConfig_DeckConfigsForUpdate {
        var id = DeckID(); id.did = deck
        return try client.getDeckConfigsForUpdate(id)
    }
    func preset(for deck: Int64) -> (config: Anki_DeckConfig_DeckConfig, uses: Int)? {
        guard let data = try? presets(for: deck), let found = data.allConfig.first(where: { $0.config.id == data.currentDeck.configID }) else { return nil }
        return (found.config, Int(found.useCount))
    }
    func presetDraft(for deck: Int64) throws -> PresetDraft {
        let data = try presets(for: deck)
        return PresetDraft(preset: data.allConfig.first { $0.config.id == data.currentDeck.configID }?.config ?? data.defaults, limits: data.currentDeck.limits,
                           newIgnoresReviews: data.newCardsIgnoreReviewLimit, parentLimits: data.applyAllParentLimits, fsrs: data.fsrs)
    }
    func save(_ draft: PresetDraft, for deck: Int64) throws {
        let data = try presets(for: deck)
        var request = Anki_DeckConfig_UpdateDeckConfigsRequest()
        request.targetDeckID = deck
        request.configs = [draft.preset]   // Das letzte Profil wird dem Stapel zugewiesen.
        request.removedConfigIds = draft.removed
        request.mode = draft.children ? .applyToChildren : .normal
        request.cardStateCustomizer = data.cardStateCustomizer
        request.limits = draft.limits
        request.newCardsIgnoreReviewLimit = draft.newIgnoresReviews
        request.applyAllParentLimits = draft.parentLimits
        request.fsrs = draft.fsrs
        request.fsrsHealthCheck = data.fsrsHealthCheck
        _ = try client.updateDeckConfigs(request)
        reload()
    }

    func value(of setting: Setting, deck: Int64 = 1) -> String {
        switch setting {
        case .appearance: UserDefaults.standard.string(forKey: "appearance") ?? "system"
        case .dayStart: String((try? client.getPreferences().scheduling.rollover) ?? 4)
        case .learnAhead: String(((try? client.getPreferences().scheduling.learnAheadSecs) ?? 1200) / 60)
        default: (try? presetDraft(for: deck)).map(setting.read) ?? ""
        }
    }

    func set(_ setting: Setting, to value: String, deck: Int64 = 1) throws {
        guard let clean = setting.normalize(value) else { throw SettingError(setting: setting, value: value) }
        switch setting {
        case .appearance: UserDefaults.standard.set(clean, forKey: "appearance")
        case .dayStart, .learnAhead:
            var preferences = try client.getPreferences()
            if setting == .dayStart { preferences.scheduling.rollover = UInt32(clean) ?? 4 } else { preferences.scheduling.learnAheadSecs = (UInt32(clean) ?? 20) * 60 }
            _ = try client.setPreferences(preferences)
        default:
            var draft = try presetDraft(for: deck)
            setting.write(&draft, clean)
            try save(draft, for: deck)
        }
        reload()
    }
}
