import AnkiCore
import Foundation

/// Karten zeigen mit Ankis Kern.
extension AnkiLearningCore {
    func render(card id: Int64) throws -> RenderedCard {
        var request = Anki_CardRendering_RenderExistingCardRequest(); request.cardID = id
        let response = try client.renderExistingCard(request)
        let card = try? self.card(id), note = card.flatMap { try? self.note($0.noteID) }
        return try build(response, ordinal: card?.ordinal ?? 0, note: note)
    }

    /// Zeigt eine Notiz, die so noch nicht gespeichert ist.
    func render(note: Anki_Notes_Note, ordinal: Int, type: Anki_Notetypes_Notetype) throws -> RenderedCard {
        var request = Anki_CardRendering_RenderUncommittedCardRequest()
        request.note = note; request.cardOrd = UInt32(ordinal)
        guard let template = type.config.kind == .cloze ? type.templates.first : type.templates[safe: ordinal] else { return RenderedCard() }
        request.template = template; request.fillEmpty = false
        return try build(client.renderUncommittedCard(request), ordinal: ordinal, note: Note(note))
    }

    private func build(_ response: Anki_CardRendering_RenderCardResponse, ordinal: Int, note: Note?) throws -> RenderedCard {
        func text(_ nodes: [Anki_CardRendering_RenderedTemplateNode]) -> String {
            nodes.map { node in
                switch node.value {
                case .text(let text): text
                case .replacement(let field): field.currentText
                case nil: ""
                }
            }.joined()
        }
        func audio(_ html: String, question: Bool) throws -> (String, [RenderedCard.Sound]) {
            var request = Anki_CardRendering_ExtractAvTagsRequest()
            // Dateinamen mit %, # oder ? müssen kodiert sein, sonst findet der Browser sie nicht.
            var raw = Anki_Generic_String()
            raw.val = html.replacing(/(<(?:img|audio|video|source|object)\b[^>]*?\b(?:src|data)\s*=\s*["'])([^"']*%[^"']*)/.ignoresCase()) { match in
                let name = String(match.2)
                return match.1 + (name.contains("://") || name.hasPrefix("data:") ? name : name.replacingOccurrences(of: "%", with: "%25"))
            }
            request.text = try client.encodeIriPaths(raw).val; request.questionSide = question
            let result = try client.extractAvTags(request)
            return (result.text, result.avTags.map { tag in
                switch tag.value {
                case .soundOrVideo(let file): .file(file)
                case .tts(let tag): .speech(text: tag.fieldText, language: tag.lang, speed: tag.speed)
                case nil: .file("")
                }
            })
        }
        var card = RenderedCard(css: response.css, ordinal: ordinal)
        (card.question, card.questionAudio) = try audio(text(response.questionNodes), question: true)
        (card.answer, card.answerAudio) = try audio(text(response.answerNodes), question: false)
        if let match = card.question.firstMatch(of: /\[\[type:(.+?)\]\]/), let note { card.expected = expected(String(match.1), note: note, ordinal: ordinal) }
        return card
    }

    private func expected(_ spec: String, note: Note, ordinal: Int) -> String? {
        var parts = spec.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        let name = parts.removeLast()
        var key = Anki_Notetypes_NotetypeId(); key.ntid = note.typeID
        guard let type = try? client.getNotetype(key), let index = type.fields.firstIndex(where: { $0.name == name }), let field = note.fields[safe: index] else { return nil }
        guard parts.contains("cloze") else { return field }
        var request = Anki_CardRendering_ExtractClozeForTypingRequest()
        request.text = field; request.ordinal = UInt32(ordinal + 1)
        return try? client.extractClozeForTyping(request).val
    }
}
