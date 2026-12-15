import AnkiCore
import Foundation

enum Samples {
    @MainActor static func install(in library: Library) {
        let sets: [(String, [(String, String)])] = [
            ("Hauptstädte", [("Portugal", "Lissabon"), ("Norwegen", "Oslo"), ("Kanada", "Ottawa"), ("Australien", "Canberra"), ("Türkei", "Ankara"),
                             ("Marokko", "Rabat"), ("Neuseeland", "Wellington"), ("Brasilien", "Brasília")]),
            ("Mathematik", [("Ableitung von \\(\\ln x\\)", "\\(\\dfrac{1}{x}\\)"), ("\\(\\displaystyle\\int x^n\\,dx\\)", "\\(\\dfrac{x^{n+1}}{n+1}+C\\)"),
                            ("Eulersche Identität", "\\(e^{i\\pi}+1=0\\)"), ("Satz des Pythagoras", "\\(a^2+b^2=c^2\\)")]),
        ]
        library.perform("Beispiel geladen") { client in
            let basic = try client.getNotetypeNames().entries.min { $0.id < $1.id }
            let typeID = try client.getNotetypeNames().entries.first { ["Einfach", "Basic"].contains($0.name) }?.id ?? basic?.id ?? 0
            var type = Anki_Notetypes_NotetypeId(); type.ntid = typeID
            for (name, cards) in sets {
                var deck = try client.newDeck(); deck.name = name
                let id = try client.addDeck(deck).id
                var batch = Anki_Notes_AddNotesRequest()
                batch.requests = try cards.map { front, back in
                    var request = Anki_Notes_AddNoteRequest()
                    request.note = try client.newNote(type)
                    request.note.fields = [front, back]; request.deckID = id
                    return request
                }
                _ = try client.addNotes(batch)
            }
        }
    }
}
