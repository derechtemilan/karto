import AnkiCore
import Observation
import SwiftUI

@MainActor @Observable
final class ReviewSession {
    let library: Library
    let deckID: Int64
    let controller: CardWebController
    @ObservationIgnored let audio = AudioPlayer()

    private(set) var queued: Anki_Scheduler_QueuedCards.QueuedCard?
    private(set) var rendered = RenderedCard()
    private(set) var html = ""
    private(set) var showsAnswer = false
    private(set) var intervals: [String] = []
    private(set) var new = 0
    private(set) var learn = 0
    private(set) var due = 0
    private(set) var answered = 0
    /// Eigener Hintergrund der Karte. Füllt die ganze Lernansicht.
    private(set) var background: NSColor?
    private(set) var congrats: Anki_Scheduler_CongratsInfoResponse?
    /// Letzte Schritte dieser Sitzung, true für beantwortete Karten.
    private var history: [Bool] = []
    private var shownAt = Date.now
    private let startedAt = Date.now
    private var autoplay: Bool { UserDefaults.standard.object(forKey: "autoplay") as? Bool ?? true }

    var progress: Double {
        let total = answered + new + learn + due
        return total == 0 ? 1 : Double(answered) / Double(total)
    }
    var minutes: Int { max(1, Int(Date.now.timeIntervalSince(startedAt) / 60)) }

    init(library: Library, deckID: Int64) {
        self.library = library
        self.deckID = deckID
        controller = CardWebController(media: library.mediaFolder)
        controller.onPlay = { [weak self] question, index in
            guard let self, let tag = (question ? rendered.questionAudio : rendered.answerAudio)[safe: index] else { return }
            audio.play([tag], media: library.mediaFolder)
        }
        controller.onBackground = { [weak self] in self?.background = $0 }
        do {
            var request = Anki_Decks_DeckId(); request.did = deckID
            _ = try library.client.setCurrentDeck(request)
        } catch { library.errorMessage = error.localizedDescription }
        load()
    }

    func load() {
        do {
            var request = Anki_Scheduler_GetQueuedCardsRequest()
            request.fetchLimit = 1
            let queue = try library.client.getQueuedCards(request)
            new = Int(queue.newCount); learn = Int(queue.learningCount); due = Int(queue.reviewCount)
            queued = queue.cards.first
            showsAnswer = false
            audio.stop()
            guard let queued else {
                congrats = try library.client.congratsInfo()
                return
            }
            congrats = nil
            rendered = try CardRenderer.render(card: queued.card.id, library: library)
            intervals = try library.client.describeNextStates(queued.states).vals
                .map(Self.interval)
            html = CardRenderer.page(rendered, answer: false, typed: nil, library: library)
            shownAt = .now
            if autoplay { audio.play(rendered.questionAudio, media: library.mediaFolder) }
        } catch { library.errorMessage = error.localizedDescription }
    }

    /// Aus "<10 Min." wird "10 Min".
    private static func interval(_ text: String) -> String {
        var text = text.filter { !"\u{2068}\u{2069}<".contains($0) }
        if text.hasSuffix("Tg.") { text = text.replacingOccurrences(of: "Tg.", with: text.hasPrefix("1 ") || text.hasPrefix("1\u{a0}") ? "Tag" : "Tage") }
        return text.hasSuffix(".") ? String(text.dropLast()) : text
    }

    func reveal() {
        guard queued != nil, !showsAnswer else { return }
        Task {
            let typed = rendered.expected == nil ? nil : await controller.typedAnswer()
            html = CardRenderer.page(rendered, answer: true, typed: typed, library: library)
            showsAnswer = true
            if autoplay { audio.play(rendered.answerAudio, media: library.mediaFolder) }
        }
    }

    func answer(_ rating: Anki_Scheduler_CardAnswer.Rating) {
        guard let queued, showsAnswer else { return }
        var answer = Anki_Scheduler_CardAnswer()
        answer.cardID = queued.card.id
        answer.currentState = queued.states.current
        answer.newState = switch rating {
        case .again: queued.states.again
        case .hard: queued.states.hard
        case .easy: queued.states.easy
        default: queued.states.good
        }
        answer.rating = rating
        answer.answeredAtMillis = Int64(Date.now.timeIntervalSince1970 * 1000)
        answer.millisecondsTaken = UInt32(min(60_000, Date.now.timeIntervalSince(shownAt) * 1000))
        guard library.perform(nil, { try $0.answerCard(answer) }) != nil else { return }
        answered += 1; history.append(true)
        load()
    }

    func undo() {
        if history.popLast() == true { answered -= 1 }
        library.undo()
    }
    func replay() { audio.play(showsAnswer ? rendered.answerAudio : rendered.questionAudio, media: library.mediaFolder) }
    func suspend() { act { library.suspend([$0]) } }
    func bury() { act { library.suspend([$0], mode: .buryUser) } }
    func delete() { act { library.delete(cards: [$0]) } }
    func flag(_ value: Int) { act { library.flag([$0], value) } }
    private func act(_ work: (Int64) -> Void) {
        guard let id = queued?.card.id else { return }
        work(id); history.append(false); load()
    }
    func end() { audio.stop(); library.session = nil }
}
