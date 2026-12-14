import AnkiCore
import Foundation

enum SettingsPage: String, CaseIterable, Identifiable {
    case appearance = "Darstellung", learning = "Lernen", agent = "Agent", account = "Konto", data = "Daten"
    var id: String { rawValue }
    var glyph: Glyph { switch self { case .appearance: .palette; case .learning: .brain; case .agent: .agent; case .account: .user; case .data: .storage } }
}

/// Alles, was sich in Karto einstellen lässt. Die Einstellungen und der Agent benutzen dieselben Wege.
enum Setting: String, CaseIterable {
    case appearance, autoplay, fsrs
    case dayStart = "day_start", learnAhead = "learn_ahead_minutes"
    case newPerDay = "new_per_day", reviewsPerDay = "reviews_per_day", retention = "desired_retention"
    case learnSteps = "learn_steps", relearnSteps = "relearn_steps", maxInterval = "max_interval_days"

    var perDeck: Bool {
        switch self { case .newPerDay, .reviewsPerDay, .retention, .learnSteps, .relearnSteps, .maxInterval: true; default: false }
    }
    var name: String {
        switch self {
        case .appearance: "Darstellung"
        case .autoplay: "Ton automatisch abspielen"
        case .fsrs: "FSRS"
        case .dayStart: "Neuer Tag beginnt um"
        case .learnAhead: "Vorauslernen"
        case .newPerDay: "Neue Karten pro Tag"
        case .reviewsPerDay: "Wiederholungen pro Tag"
        case .retention: "Zielquote"
        case .learnSteps: "Lernschritte"
        case .relearnSteps: "Schritte nach Fehler"
        case .maxInterval: "Höchstes Intervall"
        }
    }
    /// Erlaubte Werte, so wie der Agent sie sieht.
    var format: String {
        switch self {
        case .appearance: "system | light | dark"
        case .autoplay, .fsrs: "true | false"
        case .dayStart: "Stunde 0 bis 23"
        case .learnAhead: "Minuten 0 bis 1440"
        case .newPerDay, .reviewsPerDay: "Zahl 0 bis 9999"
        case .retention: "0.70 bis 0.97"
        case .learnSteps, .relearnSteps: "Schritte wie 1m 10m 1d"
        case .maxInterval: "Tage 1 bis 36500"
        }
    }
    func display(_ value: String) -> String {
        switch self {
        case .appearance: ["system": "System", "light": "Hell", "dark": "Dunkel"][value] ?? value
        case .autoplay, .fsrs: value == "true" ? "An" : "Aus"
        case .dayStart: "\(value) Uhr"
        case .learnAhead: "\(value) Min"
        case .retention: Double(value).map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? value
        case .maxInterval: "\(value) Tage"
        default: value
        }
    }
}

struct SettingError: LocalizedError {
    let setting: Setting, value: String
    var errorDescription: String? { "„\(value)“ passt nicht zu \(setting.name)" }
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

    func value(of setting: Setting, deck: Int64 = 1) -> String {
        let defaults = UserDefaults.standard
        switch setting {
        case .appearance: return defaults.string(forKey: "appearance") ?? "system"
        case .autoplay: return String(defaults.object(forKey: "autoplay") as? Bool ?? true)
        case .fsrs: return String((try? presets(for: 1).fsrs) ?? false)
        case .dayStart: return String((try? client.getPreferences().scheduling.rollover) ?? 4)
        case .learnAhead: return String(((try? client.getPreferences().scheduling.learnAheadSecs) ?? 1200) / 60)
        default:
            guard let config = preset(for: deck)?.config.config else { return "" }
            switch setting {
            case .newPerDay: return String(config.newPerDay)
            case .reviewsPerDay: return String(config.reviewsPerDay)
            case .retention: return String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), config.desiredRetention)
            case .learnSteps: return Steps.format(config.learnSteps)
            case .relearnSteps: return Steps.format(config.relearnSteps)
            default: return String(config.maximumReviewInterval)
            }
        }
    }

    func set(_ setting: Setting, to value: String, deck: Int64 = 1) throws {
        let bad = SettingError(setting: setting, value: value)
        func number(_ range: ClosedRange<Int>) throws -> UInt32 {
            guard let n = Int(value), range.contains(n) else { throw bad }
            return UInt32(n)
        }
        func flag() throws -> Bool { guard let b = Bool(value) else { throw bad }; return b }
        switch setting {
        case .appearance:
            guard ["system", "light", "dark"].contains(value) else { throw bad }
            UserDefaults.standard.set(value, forKey: "appearance")
        case .autoplay: UserDefaults.standard.set(try flag(), forKey: "autoplay")
        case .fsrs: let on = try flag(); try updatePreset(deck: 1) { $0.fsrs = on }
        case .dayStart, .learnAhead:
            var preferences = try client.getPreferences()
            if setting == .dayStart { preferences.scheduling.rollover = try number(0...23) } else { preferences.scheduling.learnAheadSecs = try number(0...1440) * 60 }
            _ = try client.setPreferences(preferences)
        default:
            let steps = [.learnSteps, .relearnSteps].contains(setting) ? Steps.parse(value) : []
            guard let steps else { throw bad }
            let retention = setting == .retention ? Float(value) ?? 0 : 0.9
            guard (0.7...0.97).contains(retention) else { throw bad }
            let count = [.newPerDay, .reviewsPerDay].contains(setting) ? try number(0...9999) : setting == .maxInterval ? try number(1...36500) : 0
            try updatePreset(deck: deck) { request in
                switch setting {
                case .newPerDay: request.configs[0].config.newPerDay = count
                case .reviewsPerDay: request.configs[0].config.reviewsPerDay = count
                case .retention: request.configs[0].config.desiredRetention = retention
                case .learnSteps: request.configs[0].config.learnSteps = steps
                case .relearnSteps: request.configs[0].config.relearnSteps = steps
                default: request.configs[0].config.maximumReviewInterval = count
                }
            }
        }
        reload()
    }

    /// Ändert das Profil eines Stapels, ohne seine übrigen Einstellungen anzufassen.
    private func updatePreset(deck: Int64, _ change: (inout Anki_DeckConfig_UpdateDeckConfigsRequest) -> Void) throws {
        let data = try presets(for: deck)
        guard let config = data.allConfig.first(where: { $0.config.id == data.currentDeck.configID })?.config else { return }
        var request = Anki_DeckConfig_UpdateDeckConfigsRequest()
        request.targetDeckID = deck
        request.configs = [config]
        request.mode = .normal
        request.cardStateCustomizer = data.cardStateCustomizer
        request.limits = data.currentDeck.limits
        request.newCardsIgnoreReviewLimit = data.newCardsIgnoreReviewLimit
        request.applyAllParentLimits = data.applyAllParentLimits
        request.fsrs = data.fsrs
        request.fsrsHealthCheck = data.fsrsHealthCheck
        change(&request)
        _ = try client.updateDeckConfigs(request)
    }
}
