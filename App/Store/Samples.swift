import Foundation

enum Samples {
    @MainActor static func install(in library: Library) {
        let sets: [(String, [(String, String)])] = [
            (L("Hauptstädte"), [(L("Portugal"), L("Lissabon")), (L("Norwegen"), L("Oslo")), (L("Kanada"), L("Ottawa")), (L("Australien"), L("Canberra")), (L("Türkei"), L("Ankara")),
                             (L("Marokko"), L("Rabat")), (L("Neuseeland"), L("Wellington")), (L("Brasilien"), L("Brasília"))]),
            (L("Mathematik"), [(L("Ableitung von \\(\\ln x\\)"), "\\(\\dfrac{1}{x}\\)"), ("\\(\\displaystyle\\int x^n\\,dx\\)", "\\(\\dfrac{x^{n+1}}{n+1}+C\\)"),
                            (L("Eulersche Identität"), "\\(e^{i\\pi}+1=0\\)"), (L("Satz des Pythagoras"), "\\(a^2+b^2=c^2\\)")]),
        ]
        library.change(L("Beispiel geladen")) { core in
            for (name, cards) in sets { try core.addPlainNotes(cards.map { [$0.0, $0.1] }, deck: try core.addDeck(path: name)) }
        }
    }
}
