import AnkiCore
import Foundation

/// Ankis Kern hinter Kartos Schnittstelle. Nur dieser Ordner kennt Ankis Typen.
final class AnkiLearningCore: LearningCore {
    let name = "anki"
    let client: AnkiCoreBackendClient
    init(languages: [String]) throws { client = try AnkiCoreBackendClient(preferredLangs: languages) }

    // MARK: Sammlung

    func open(_ place: CollectionPlace) throws {
        var request = Anki_Collection_OpenCollectionRequest()
        request.collectionPath = place.file.path; request.mediaFolderPath = place.media.path; request.mediaDbPath = place.mediaIndex.path
        try client.openCollection(request)
    }
    func close() throws { try client.closeCollection(.init()) }
    func backup(to folder: URL, force: Bool) throws {
        var request = Anki_Collection_CreateBackupRequest()
        request.backupFolder = folder.path; request.force = force; request.waitForCompletion = true
        _ = try client.createBackup(request)
    }
    func exportCollection(to file: URL, media: Bool) throws {
        var request = Anki_ImportExport_ExportCollectionPackageRequest()
        request.outPath = file.path; request.includeMedia = media
        try client.exportCollectionPackage(request)
    }
    func replaceCollection(_ place: CollectionPlace, with file: URL) throws {
        var request = Anki_ImportExport_ImportCollectionPackageRequest()
        request.colPath = place.file.path; request.backupPath = file.path; request.mediaFolder = place.media.path; request.mediaDb = place.mediaIndex.path
        try client.importCollectionPackage(request)
    }
    func inspect(package: URL) throws -> PackageSummary {
        let found = try AnkiCoreBackendClient.inspectApkg(atPath: package.path)
        return PackageSummary(decks: found.decks.map { .init(id: $0.id, name: $0.name, total: Int($0.totalIncludingChildren)) },
                              cards: found.cardCount, notes: found.noteCount, media: found.mediaCount, hasProgress: found.hasScheduling)
    }
    func importPackage(_ file: URL, progress: Bool, options: Bool) throws -> ImportCounts {
        var request = Anki_ImportExport_ImportAnkiPackageRequest()
        request.packagePath = file.path; request.options.withScheduling = progress; request.options.withDeckConfigs = options
        let log = try client.importAnkiPackage(request).log
        return ImportCounts(new: log.new.count, updated: log.updated.count, same: log.duplicate.count)
    }

    func link(with copy: SyncCopy, place: CollectionPlace) throws -> any SyncLink { AnkiSyncLink(client: client, place: place, copy: copy) }

    // MARK: Stapel

    private static func key(_ id: Int64) -> Anki_Decks_DeckId { var key = Anki_Decks_DeckId(); key.did = id; return key }
    private static func text(_ value: String) -> Anki_Generic_String { var text = Anki_Generic_String(); text.val = value; return text }

    func tree(at date: Date) throws -> [DeckNode] {
        var request = Anki_Decks_DeckTreeRequest(); request.now = Int64(date.timeIntervalSince1970)
        func node(_ n: Anki_Decks_DeckTreeNode) -> DeckNode {
            DeckNode(id: n.deckID, name: n.name, level: Int(n.level), new: Int(n.newCount), learn: Int(n.learnCount), due: Int(n.reviewCount),
                     total: Int(n.totalIncludingChildren), filtered: n.filtered, children: n.children.map(node))
        }
        return try client.deckTree(request).children.map(node)
    }
    func today() throws -> StudyDayInfo {
        let timing = try client.schedTimingToday()
        return StudyDayInfo(number: Int(timing.daysElapsed), next: Date(timeIntervalSince1970: TimeInterval(timing.nextDayAt)))
    }
    func deckPaths() throws -> [String] {
        var names = Anki_Decks_GetDeckNamesRequest(); names.includeFiltered = true
        return try client.getDeckNames(names).entries.map(\.name)
    }
    func deckID(path: String) throws -> Int64 { try client.getDeckIdByName(Self.text(path)).did }
    func addDeck(path: String) throws -> Int64 { var deck = try client.newDeck(); deck.name = path; return try client.addDeck(deck).id }
    func renameDeck(_ id: Int64, to path: String) throws { var r = Anki_Decks_RenameDeckRequest(); r.deckID = id; r.newName = path; _ = try client.renameDeck(r) }
    func removeDecks(_ ids: [Int64]) throws { var r = Anki_Decks_DeckIds(); r.dids = ids; _ = try client.removeDecks(r) }
    func moveDecks(_ ids: [Int64], under parent: Int64) throws { var r = Anki_Decks_ReparentDecksRequest(); r.deckIds = ids; r.newParent = parent; _ = try client.reparentDecks(r) }

    func details(of deck: Int64) throws -> DeckDetails {
        let full = try client.getDeck(Self.key(deck))
        switch full.kind {
        case .filtered(let filtered)?: return DeckDetails(search: filtered.searchTerms.first?.search, filtered: true)
        case .normal(let normal)?:
            func day(_ has: Bool, _ limit: Anki_Decks_Deck.Normal.DayLimit) -> DeckDetails.Today? { has ? .init(limit: Int(limit.limit), day: Int(limit.today)) : nil }
            return DeckDetails(newLimit: normal.hasNewLimit ? Int(normal.newLimit) : nil, newToday: day(normal.hasNewLimitToday, normal.newLimitToday),
                               reviewToday: day(normal.hasReviewLimitToday, normal.reviewLimitToday), text: normal.description_p, preset: normal.configID)
        case nil: return DeckDetails()
        }
    }
    private func edit(_ deck: Int64, _ work: (inout Anki_Decks_Deck, inout Anki_Decks_Deck.Normal) -> Void) throws {
        var full = try client.getDeck(Self.key(deck))
        guard case .normal(var normal)? = full.kind else { return }
        work(&full, &normal); full.kind = .normal(normal)
        _ = try client.updateDeck(full)
    }
    func describe(_ deck: Int64, _ text: String) throws { try edit(deck) { $1.description_p = text } }
    func setTodayLimits(_ deck: Int64, new: Int?, review: Int?, day: Int) throws {
        try edit(deck) { _, normal in
            if let new { normal.newLimitToday.limit = UInt32(new); normal.newLimitToday.today = UInt32(day) } else { normal.clearNewLimitToday() }
            if let review { normal.reviewLimitToday.limit = UInt32(review); normal.reviewLimitToday.today = UInt32(day) } else { normal.clearReviewLimitToday() }
        }
    }
    func allowMoreNew(_ deck: Int64, by count: Int, day: Int) throws {
        try edit(deck) { full, _ in
            if full.common.lastDayStudied != UInt32(day) {
                full.common.lastDayStudied = UInt32(day)
                full.common.newStudied = 0; full.common.reviewStudied = 0; full.common.learningStudied = 0; full.common.millisecondsStudied = 0
            }
            full.common.newStudied -= Int32(count)
        }
    }
    func startedToday(_ deck: Int64) throws -> Int { Int(try client.countsForDeckToday(Self.key(deck)).new) }

    // MARK: Optionen

    func presets(for deck: Int64) throws -> PresetList {
        let data = try client.getDeckConfigsForUpdate(Self.key(deck)), limits = data.currentDeck.limits
        return PresetList(all: try data.allConfig.map { .init(config: try Preset($0.config), uses: Int($0.useCount)) }, current: data.currentDeck.configID, defaults: try Preset(data.defaults),
                          limits: DeckLimits(new: limits.hasNew ? limits.new : nil, review: limits.hasReview ? limits.review : nil,
                                             newToday: limits.hasNewToday && limits.newTodayActive ? limits.newToday : nil, reviewToday: limits.hasReviewToday && limits.reviewTodayActive ? limits.reviewToday : nil),
                          newIgnoresReviews: data.newCardsIgnoreReviewLimit, parentLimits: data.applyAllParentLimits, fsrs: data.fsrs)
    }
    func savePreset(_ change: PresetChange) throws {
        let data = try client.getDeckConfigsForUpdate(Self.key(change.deck))
        var request = Anki_DeckConfig_UpdateDeckConfigsRequest()
        request.targetDeckID = change.deck
        request.configs = [try Anki_DeckConfig_DeckConfig(change.preset)]   // Das letzte Profil wird dem Stapel zugewiesen.
        request.removedConfigIds = change.removed
        request.mode = change.children ? .applyToChildren : .normal
        request.cardStateCustomizer = data.cardStateCustomizer
        // Eine eigene Zielquote des Stapels kennt Karto nicht, sie bleibt stehen.
        request.limits = data.currentDeck.limits
        let limits = change.limits
        if let v = limits.new { request.limits.new = v } else { request.limits.clearNew() }
        if let v = limits.review { request.limits.review = v } else { request.limits.clearReview() }
        if let v = limits.newToday { request.limits.newToday = v } else { request.limits.clearNewToday() }
        if let v = limits.reviewToday { request.limits.reviewToday = v } else { request.limits.clearReviewToday() }
        request.limits.newTodayActive = limits.newToday != nil; request.limits.reviewTodayActive = limits.reviewToday != nil
        request.newCardsIgnoreReviewLimit = change.newIgnoresReviews
        request.applyAllParentLimits = change.parentLimits
        request.fsrs = change.fsrs
        request.fsrsHealthCheck = data.fsrsHealthCheck
        _ = try client.updateDeckConfigs(request)
    }
    func timeRules() throws -> TimeRules { let found = try client.getPreferences().scheduling; return TimeRules(dayStart: Int(found.rollover), learnAheadMinutes: Int(found.learnAheadSecs) / 60) }
    func setTimeRules(_ rules: TimeRules) throws {
        var preferences = try client.getPreferences()
        preferences.scheduling.rollover = UInt32(rules.dayStart); preferences.scheduling.learnAheadSecs = UInt32(rules.learnAheadMinutes) * 60
        _ = try client.setPreferences(preferences)
    }
    func value(_ key: String) throws -> Data? { try client.getConfigJson(Self.text(key)).json }
    func setValue(_ key: String, _ json: Data, undoable: Bool) throws {
        var request = Anki_Config_SetConfigJsonRequest(); request.key = key; request.valueJson = json
        if undoable { request.undoable = true; _ = try client.setConfigJson(request) } else { try client.setConfigJsonNoUndo(request) }
    }

    // MARK: Lernen

    func select(deck: Int64) throws { _ = try client.setCurrentDeck(Self.key(deck)) }
    func next() throws -> StudyQueue {
        var request = Anki_Scheduler_GetQueuedCardsRequest(); request.fetchLimit = 1
        let queue = try client.getQueuedCards(request)
        let card = try queue.cards.first.map { NextCard(card: Card($0.card), intervals: try client.describeNextStates($0.states).vals.map(Self.interval), ticket: $0.states) }
        return StudyQueue(new: Int(queue.newCount), learn: Int(queue.learningCount), due: Int(queue.reviewCount), card: card)
    }
    /// Aus "<10 Min." wird "10 Min".
    private static func interval(_ text: String) -> String {
        var text = text.filter { !"\u{2068}\u{2069}<".contains($0) }
        if text.hasSuffix("Tg.") { text = text.replacingOccurrences(of: "Tg.", with: text.hasPrefix("1 ") || text.hasPrefix("1\u{a0}") ? "Tag" : "Tage") }
        return text.hasSuffix(".") ? String(text.dropLast()) : text
    }
    func answer(_ card: NextCard, _ rating: Rating, at: Date, milliseconds: Int) throws {
        guard let states = card.ticket as? Anki_Scheduler_SchedulingStates else { throw AnkiCoreError.invalidArgument("ticket") }
        var answer = Anki_Scheduler_CardAnswer()
        answer.cardID = card.card.id; answer.currentState = states.current
        switch rating {
        case .again: answer.newState = states.again; answer.rating = .again
        case .hard: answer.newState = states.hard; answer.rating = .hard
        case .good: answer.newState = states.good; answer.rating = .good
        case .easy: answer.newState = states.easy; answer.rating = .easy
        }
        answer.answeredAtMillis = Int64(at.timeIntervalSince1970 * 1000); answer.millisecondsTaken = UInt32(milliseconds)
        _ = try client.answerCard(answer)
    }
    func finished() throws -> FinishedInfo { let info = try client.congratsInfo(); return FinishedInfo(buried: info.haveUserBuried || info.haveSchedBuried) }
    func unbury(deck: Int64) throws { var r = Anki_Scheduler_UnburyDeckRequest(); r.deckID = deck; _ = try client.unburyDeck(r) }

    func compare(expected: String, typed: String) throws -> String {
        var request = Anki_CardRendering_CompareAnswerRequest()
        request.expected = expected; request.provided = typed; request.combining = true
        return try client.compareAnswer(request).val
    }
    func startExtra(_ mode: StudyMode, amount: Int, deck: Int64) throws -> Int64 {
        var request = Anki_Scheduler_CustomStudyRequest()
        request.deckID = deck
        switch mode {
        case .new: request.newLimitDelta = Int32(amount)
        case .review: request.reviewLimitDelta = Int32(amount)
        case .forgot: request.forgotDays = UInt32(amount)
        case .ahead: request.reviewAheadDays = UInt32(amount)
        case .all: request.cram.kind = .all; request.cram.cardLimit = UInt32(amount)
        }
        _ = try client.customStudy(request)
        // Den Übungsstapel gibt es vielleicht schon, neben anderen Auswahlstapeln. Anki macht ihn nach dem Füllen zum aktuellen.
        return [.new, .review].contains(mode) ? deck : try client.getCurrentDeck().id
    }
    func addSearchDeck(name: String, search: String, limit: Int, weakestFirst: Bool) throws -> Int64 {
        var update = try client.getOrCreateFilteredDeck(.init())
        var term = Anki_Decks_Deck.Filtered.SearchTerm()
        term.search = search; term.limit = UInt32(limit); if weakestFirst { term.order = .retrievabilityAscending }
        update.name = name; update.config.searchTerms = [term]; update.config.reschedule = true
        return try client.addOrUpdateFilteredDeck(update).id
    }

    // MARK: Karten

    func search(_ query: String, sort: String?, reverse: Bool) throws -> [Int64] {
        var request = Anki_Search_SearchRequest()
        request.search = query
        if let sort { request.order.builtin.column = sort; request.order.builtin.reverse = reverse }
        return try client.searchCards(request).ids
    }
    func searchTerm(deck path: String) throws -> String { var node = Anki_Search_SearchNode(); node.deck = path; return try client.buildSearchString(node).val }
    func card(_ id: Int64) throws -> Card { var request = Anki_Cards_CardId(); request.cid = id; return Card(try client.getCard(request)) }
    func note(_ id: Int64) throws -> Note { var request = Anki_Notes_NoteId(); request.nid = id; return Note(try client.getNote(request)) }
    func tags() throws -> [String] { try client.allTags().vals }
    func noteTypes() throws -> [NoteTypeInfo] { try client.getNotetypeNamesAndCounts().entries.map { .init(id: $0.id, name: $0.name, count: Int($0.useCount)) } }
    func addPlainNotes(_ notes: [[String]], deck: Int64) throws {
        let types = try client.getNotetypeNames().entries
        var type = Anki_Notetypes_NotetypeId(); type.ntid = types.first { ["Einfach", "Basic"].contains($0.name) }?.id ?? types.min { $0.id < $1.id }?.id ?? 0
        var batch = Anki_Notes_AddNotesRequest()
        batch.requests = try notes.map { fields in
            var request = Anki_Notes_AddNoteRequest()
            request.note = try client.newNote(type); request.note.fields = fields; request.deckID = deck
            return request
        }
        _ = try client.addNotes(batch)
    }
    func suspend(_ cards: [Int64], _ mode: SuspendMode) throws {
        var r = Anki_Scheduler_BuryOrSuspendCardsRequest(); r.cardIds = cards; r.mode = mode == .suspend ? .suspend : .buryUser; _ = try client.buryOrSuspendCards(r)
    }
    func restore(_ cards: [Int64]) throws { var r = Anki_Cards_CardIds(); r.cids = cards; _ = try client.restoreBuriedAndSuspendedCards(r) }
    func flag(_ cards: [Int64], _ flag: Int) throws { var r = Anki_Cards_SetFlagRequest(); r.cardIds = cards; r.flag = UInt32(flag); _ = try client.setFlag(r) }
    func move(cards: [Int64], to deck: Int64) throws { var r = Anki_Cards_SetDeckRequest(); r.cardIds = cards; r.deckID = deck; _ = try client.setDeck(r) }
    func deleteNotes(of cards: [Int64]) throws { var r = Anki_Notes_RemoveNotesRequest(); r.cardIds = cards; _ = try client.removeNotes(r) }
    func reset(_ cards: [Int64]) throws {
        var r = Anki_Scheduler_ScheduleCardsAsNewRequest(); r.cardIds = cards; r.log = true; r.restorePosition = true
        _ = try client.scheduleCardsAsNew(r)
    }
    func graphs(_ search: String, days: Int) throws -> StudyGraphs {
        var request = Anki_Stats_GraphsRequest(); request.days = UInt32(days); request.search = search
        return StudyGraphs(try client.graphs(request))
    }

    // MARK: Widerrufen

    func undoSteps() throws -> (undo: String, redo: String) { let status = try client.getUndoStatus(); return (status.undo, status.redo) }
    func undo() throws { _ = try client.undo() }
    func redo() throws { _ = try client.redo() }
    func beginStep(_ name: String) throws -> UInt32 { try client.addCustomUndoEntry(Self.text(name)).val }
    func mergeStep(_ step: UInt32) throws { var entry = Anki_Generic_UInt32(); entry.val = step; _ = try client.mergeUndoEntries(entry) }
}

// MARK: Umrechnen

extension Card {
    init(_ c: Anki_Cards_Card) {
        self.init(id: c.id, noteID: c.noteID, deckID: c.deckID, homeDeckID: c.originalDeckID, ordinal: Int(c.templateIdx), modified: c.mtimeSecs,
                  kind: Int(c.ctype), queue: Int(c.queue), due: Int(c.due), homeDue: Int(c.originalDue), interval: Int(c.interval), reps: Int(c.reps), lapses: Int(c.lapses), flags: Int(c.flags))
    }
}
extension Note { init(_ n: Anki_Notes_Note) { self.init(id: n.id, typeID: n.notetypeID, tags: n.tags, fields: n.fields) } }

extension StudyGraphs {
    init(_ g: Anki_Stats_GraphsResponse) {
        answers = .init(uniqueKeysWithValues: g.reviews.count.map { (Int($0), Day(learn: Int($1.learn), relearn: Int($1.relearn), young: Int($1.young), mature: Int($1.mature), filtered: Int($1.filtered))) })
        milliseconds = .init(uniqueKeysWithValues: g.reviews.time.map { (Int($0), Int($1.learn) + Int($1.relearn) + Int($1.young) + Int($1.mature) + Int($1.filtered)) })
        upcoming = .init(uniqueKeysWithValues: g.futureDue.futureDue.map { (Int($0), Int($1)) })
        func recall(_ r: Anki_Stats_GraphsResponse.TrueRetentionStats.TrueRetention) -> Recall { Recall(passed: Int(r.youngPassed + r.maturePassed), failed: Int(r.youngFailed + r.matureFailed)) }
        month = recall(g.trueRetention.month); year = recall(g.trueRetention.year)
    }
}

extension Preset {
    init(_ p: Anki_DeckConfig_DeckConfig) throws {
        self.init(id: p.id, name: p.name, config: DeckConfig(p.config), original: try p.serializedBytes())
    }
}
extension Anki_DeckConfig_DeckConfig {
    /// Nimmt das gespeicherte Profil und setzt nur, was Karto kennt.
    init(_ preset: Preset) throws {
        try self.init(serializedBytes: preset.original)
        id = preset.id; name = preset.name
        // Unverändertes bleibt genau, wie es war.
        if DeckConfig(config) != preset.config { config.take(preset.config) }
    }
}

extension DeckConfig {
    fileprivate init(_ c: Anki_DeckConfig_DeckConfig.Config) {
        learnSteps = c.learnSteps; relearnSteps = c.relearnSteps; newPerDay = c.newPerDay; reviewsPerDay = c.reviewsPerDay
        initialEase = c.initialEase; easyMultiplier = c.easyMultiplier; hardMultiplier = c.hardMultiplier; lapseMultiplier = c.lapseMultiplier; intervalMultiplier = c.intervalMultiplier
        maximumReviewInterval = c.maximumReviewInterval; minimumLapseInterval = c.minimumLapseInterval; graduatingIntervalGood = c.graduatingIntervalGood; graduatingIntervalEasy = c.graduatingIntervalEasy
        newCardInsertOrder = .init(rawValue: c.newCardInsertOrder.rawValue) ?? .due; newCardGatherPriority = .init(rawValue: c.newCardGatherPriority.rawValue) ?? .deck; newCardSortOrder = .init(rawValue: c.newCardSortOrder.rawValue) ?? .template
        newMix = .init(rawValue: c.newMix.rawValue) ?? .mixWithReviews; reviewOrder = .init(rawValue: c.reviewOrder.rawValue) ?? .day; interdayLearningMix = .init(rawValue: c.interdayLearningMix.rawValue) ?? .mixWithReviews
        leechAction = .init(rawValue: c.leechAction.rawValue) ?? .suspend; leechThreshold = c.leechThreshold
        disableAutoplay = c.disableAutoplay; skipQuestionWhenReplayingAnswer = c.skipQuestionWhenReplayingAnswer
        capAnswerTimeToSecs = c.capAnswerTimeToSecs; showTimer = c.showTimer; stopTimerOnAnswer = c.stopTimerOnAnswer
        secondsToShowQuestion = c.secondsToShowQuestion; secondsToShowAnswer = c.secondsToShowAnswer
        questionAction = .init(rawValue: c.questionAction.rawValue) ?? .showAnswer; answerAction = .init(rawValue: c.answerAction.rawValue) ?? .buryCard; waitForAudio = c.waitForAudio
        buryNew = c.buryNew; buryReviews = c.buryReviews; buryInterdayLearning = c.buryInterdayLearning
        desiredRetention = c.desiredRetention; easyDaysPercentages = c.easyDaysPercentages
        fsrsParams = c.fsrsParams6; paramSearch = c.paramSearch
    }
}
extension Anki_DeckConfig_DeckConfig.Config {
    fileprivate mutating func take(_ c: DeckConfig) {
        learnSteps = c.learnSteps; relearnSteps = c.relearnSteps; newPerDay = c.newPerDay; reviewsPerDay = c.reviewsPerDay
        initialEase = c.initialEase; easyMultiplier = c.easyMultiplier; hardMultiplier = c.hardMultiplier; lapseMultiplier = c.lapseMultiplier; intervalMultiplier = c.intervalMultiplier
        maximumReviewInterval = c.maximumReviewInterval; minimumLapseInterval = c.minimumLapseInterval; graduatingIntervalGood = c.graduatingIntervalGood; graduatingIntervalEasy = c.graduatingIntervalEasy
        newCardInsertOrder = .init(rawValue: c.newCardInsertOrder.rawValue) ?? newCardInsertOrder; newCardGatherPriority = .init(rawValue: c.newCardGatherPriority.rawValue) ?? newCardGatherPriority; newCardSortOrder = .init(rawValue: c.newCardSortOrder.rawValue) ?? newCardSortOrder
        newMix = .init(rawValue: c.newMix.rawValue) ?? newMix; reviewOrder = .init(rawValue: c.reviewOrder.rawValue) ?? reviewOrder; interdayLearningMix = .init(rawValue: c.interdayLearningMix.rawValue) ?? interdayLearningMix
        leechAction = .init(rawValue: c.leechAction.rawValue) ?? leechAction; leechThreshold = c.leechThreshold
        disableAutoplay = c.disableAutoplay; skipQuestionWhenReplayingAnswer = c.skipQuestionWhenReplayingAnswer
        capAnswerTimeToSecs = c.capAnswerTimeToSecs; showTimer = c.showTimer; stopTimerOnAnswer = c.stopTimerOnAnswer
        secondsToShowQuestion = c.secondsToShowQuestion; secondsToShowAnswer = c.secondsToShowAnswer
        questionAction = .init(rawValue: c.questionAction.rawValue) ?? questionAction; answerAction = .init(rawValue: c.answerAction.rawValue) ?? answerAction; waitForAudio = c.waitForAudio
        buryNew = c.buryNew; buryReviews = c.buryReviews; buryInterdayLearning = c.buryInterdayLearning
        desiredRetention = c.desiredRetention; easyDaysPercentages = c.easyDaysPercentages
        fsrsParams6 = c.fsrsParams; paramSearch = c.paramSearch
    }
}
