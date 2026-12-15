import Observation
import SwiftUI

@MainActor @Observable
final class ReviewSession {
    let library: Library
    let deckID: Int64
    let controller: CardWebController
    @ObservationIgnored let audio = AudioPlayer()

    private(set) var queued: NextCard?
    private(set) var rendered = RenderedCard()
    private(set) var html = ""
    private(set) var showsAnswer = false
    private(set) var intervals: [String] = []
    private(set) var new = 0
    private(set) var learn = 0
    private(set) var due = 0
    private(set) var answered = 0
    /// Eigener Hintergrund der Karte. Füllt die ganze Lernansicht.
    private(set) var background: NativeColor?
    private(set) var congrats: FinishedInfo?
    /// Letzte Schritte dieser Sitzung, true für beantwortete Karten.
    private var history: [Bool] = []
    private var shownAt = Date.now
    private let startedAt = Date.now
    /// Optionen des Stapels, aus dem die Karte stammt.
    private(set) var config = DeckConfig()
    private var answeredAt: Date?
    @ObservationIgnored private var auto: Task<Void, Never>?
    /// Erinnerung, dass die eingestellte Zeit um ist.
    private(set) var reminder = false

    /// Seit wann der Nutzer pausiert.
    private var pausedAt: Date?
    var paused: Bool { pausedAt != nil }
    /// true, sobald nach Ablauf der Zeit die letzte Karte beantwortet ist.
    private(set) var resting = false
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var unsaved: TimeInterval = 0
    /// Lernzeit in Minuten, 0 ohne Grenze.
    var limit: Int { library.studyTime.limit }
    var timeLeft: Int { library.studyTime.left }
    var timeUp: Bool { library.studyTime.isUp }

    var left: Int { new + learn + due }
    /// true, wenn es in dieser Runde etwas zu widerrufen gibt.
    var canUndo: Bool { !history.isEmpty }
    /// Vergangene Zeit dieser Karte, begrenzt wie in den Optionen eingestellt.
    func elapsed(at now: Date) -> Int { let now = pausedAt ?? now; return min(Int(config.capAnswerTimeToSecs), max(0, Int((config.stopTimerOnAnswer ? answeredAt ?? now : now).timeIntervalSince(shownAt)))) }

    var progress: Double {
        let total = answered + new + learn + due
        return total == 0 ? 1 : Double(answered) / Double(total)
    }
    var minutes: Int { max(1, Int(Date.now.timeIntervalSince(startedAt) / 60)) }

    init(library: Library, deckID: Int64) {
        self.library = library
        self.deckID = deckID
        controller = .take(media: library.mediaFolder)
        controller.onPlay = { [weak self] question, index in
            guard let self, let tag = (question ? rendered.questionAudio : rendered.answerAudio)[safe: index] else { return }
            audio.play([tag], media: library.mediaFolder)
        }
        controller.onBackground = { [weak self] in self?.background = $0 }
        do { try library.core.select(deck: deckID) } catch { library.errorMessage = error.localizedDescription }
        library.renewStudyTime()
        load()
        startClock()
    }

    // MARK: Lernzeit

    /// Zählt nur, solange wirklich gelernt wird. Menüs, Dialoge und andere Seiten halten die Zeit an.
    private func startClock() {
        clock?.cancel()
        clock = Task { [weak self] in
            var last = Date.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self else { return }
                // Nach dem Ruhezustand springt die Uhr nicht.
                tick(min(2, Date.now.timeIntervalSince(last))); last = .now
            }
        }
    }
    func tick(_ seconds: TimeInterval) {
        // Nur die offene Runde zählt, die Zeit ist für alle dieselbe.
        guard library.session === self, limit > 0, queued != nil, !resting, !paused, !covered else { return }
        library.studyTime.spent += seconds; library.studyTime.day = library.studyTime.spent == seconds ? library.studyDay : library.studyTime.day
        // Auch nach einem Absturz fehlen höchstens ein paar Sekunden.
        unsaved += seconds
        if unsaved >= 10 { saveTime() }
    }
    private func saveTime() { unsaved = 0; library.saveStudyTime() }
    /// Liegt etwas über der Karte?
    private var covered: Bool {
        #if os(macOS)
        library.hasModal || Menus.shared.owner != nil
        #else
        library.keysBusy
        #endif
    }

    /// Hält Lernzeit, Kartenzeit, Ton und automatisches Aufdecken an. Wer weiterlernt, hebt die Pause auf.
    func setPaused(_ on: Bool) {
        guard on != paused, queued != nil || !on else { return }
        if let since = pausedAt {
            let gap = Date.now.timeIntervalSince(since)
            pausedAt = nil; shownAt += gap
            if let at = answeredAt { answeredAt = at + gap }
        } else { pausedAt = .now; audio.stop() }
        saveTime()
    }
    /// Beginnt die Lernzeit neu, 0 nimmt sie weg.
    func setLimit(_ minutes: Int) {
        setPaused(false); library.setStudyTime(minutes)
        if resting { resting = false; load() }
    }
    func undone() { resting = false; load() }

    func load() {
        do {
            let queue = try library.core.next()
            new = queue.new; learn = queue.learn; due = queue.due
            queued = resting ? nil : queue.card
            if left == 0 { resting = false }
            showsAnswer = false; answeredAt = nil
            audio.stop()
            guard let queued else {
                congrats = try library.core.finished()
                return
            }
            congrats = nil
            config = library.preset(for: queued.card.homeDeckID == 0 ? queued.card.deckID : queued.card.homeDeckID)?.config.config ?? DeckConfig()
            if config.capAnswerTimeToSecs == 0 { config.capAnswerTimeToSecs = 60 }
            rendered = try CardRenderer.render(card: queued.card.id, library: library)
            intervals = queued.intervals
            html = CardRenderer.page(rendered, answer: false, typed: nil, library: library)
            shownAt = .now
            if !config.disableAutoplay { audio.play(rendered.questionAudio, media: library.mediaFolder) }
            schedule(config.secondsToShowQuestion)
        } catch { library.errorMessage = error.localizedDescription }
    }

    func reveal() {
        guard queued != nil, !showsAnswer else { return }
        setPaused(false)
        guard rendered.expected != nil else { return revealNow() }
        Task { revealNow(typed: await controller.typedAnswer()) }
    }
    func revealNow(typed: String? = nil) {
        guard queued != nil, !showsAnswer else { return }
        html = CardRenderer.page(rendered, answer: true, typed: typed, library: library)
        showsAnswer = true; answeredAt = .now
        if !config.disableAutoplay { audio.play(rendered.answerAudio, media: library.mediaFolder) }
        schedule(config.secondsToShowAnswer)
    }

    func answer(_ rating: Rating) {
        guard let queued, showsAnswer else { return }
        setPaused(false)
        auto?.cancel()
        let spent = Int(min(Double(config.capAnswerTimeToSecs), Date.now.timeIntervalSince(shownAt)) * 1000)
        guard library.change(nil, { try $0.answer(queued, rating, at: .now, milliseconds: spent) }) != nil else { return }
        answered += 1; history.append(true)
        if timeUp { resting = true }
        load()
    }

    func undo() {
        if history.popLast() == true { answered -= 1 }
        library.undo()
    }
    func replay() { audio.play(!showsAnswer ? rendered.questionAudio : (config.skipQuestionWhenReplayingAnswer ? [] : rendered.questionAudio) + rendered.answerAudio, media: library.mediaFolder) }
    func suspend() { act { library.suspend([$0]) } }
    func bury() { act { library.suspend([$0], mode: .bury) } }
    func delete() { act { library.delete(cards: [$0]) } }
    func flag(_ value: Int) { act { library.flag([$0], value) } }
    private func act(_ work: (Int64) -> Void) {
        guard let id = queued?.card.id else { return }
        work(id); history.append(false); load()
    }
    func end() { auto?.cancel(); clock?.cancel(); audio.stop(); saveTime(); library.session = nil; library.roundEnded(deckID) }

    func pause() { auto?.cancel(); clock?.cancel(); audio.stop(); saveTime() }

    /// Macht mit derselben Karte und derselben Seite weiter, auch wenn sich inzwischen Optionen geändert haben.
    func resume() {
        startClock()
        guard let current = queued else { return load() }
        guard let queue = try? library.core.next(), let now = library.card(current.card.id), now.modified == current.card.modified, now.queue == current.card.queue else { return load() }
        new = queue.new; learn = queue.learn; due = queue.due
        if let top = queue.card, top.card.id == current.card.id { queued = top; intervals = top.intervals }
        config = library.preset(for: now.homeDeckID == 0 ? now.deckID : now.homeDeckID)?.config.config ?? config
        if config.capAnswerTimeToSecs == 0 { config.capAnswerTimeToSecs = 60 }
        refresh()
        if !showsAnswer { shownAt = .now }
        schedule(showsAnswer ? config.secondsToShowAnswer : config.secondsToShowQuestion)
    }

    /// Zeichnet die offene Karte neu, ohne die Runde zu unterbrechen. Geändertes auf der Rückseite wird aufgedeckt.
    func refresh() {
        guard let queued, let fresh = try? CardRenderer.render(card: queued.card.id, library: library), fresh != rendered else { return }
        let backOnly = fresh.question == rendered.question && fresh.css == rendered.css
        rendered = fresh
        if showsAnswer || backOnly { showsAnswer = true; answeredAt = answeredAt ?? .now; html = CardRenderer.page(rendered, answer: true, typed: nil, library: library) }
        else { html = CardRenderer.page(rendered, answer: false, typed: nil, library: library) }
    }

    /// Automatisches Aufdecken und Bewerten. Pausiert, solange ein Menü, ein Dialog oder der Agent dran ist.
    private func schedule(_ seconds: Float) {
        auto?.cancel(); reminder = false
        guard seconds > 0, queued != nil else { return }
        let question = !showsAnswer
        auto = Task { [weak self] in
            var left = Double(seconds)
            while left > 0 || self?.mustWait == true {
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled, let self else { return }
                if !library.keysBusy, !paused { left -= 0.2 }
            }
            guard !Task.isCancelled, let self else { return }
            if question { config.questionAction == .showAnswer ? reveal() : (reminder = true); return }
            switch config.answerAction {
            case .answerAgain: answer(.again)
            case .answerHard: answer(.hard)
            case .answerGood: answer(.good)
            case .buryCard: bury()
            default: reminder = true
            }
        }
    }
    private var mustWait: Bool { paused || library.keysBusy || (config.waitForAudio && audio.playing) }
}
