import AnkiCore
import SwiftUI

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

struct CustomStudySheet: View {
    @Environment(Library.self) private var library
    @Environment(\.closeSheet) private var dismiss
    let deckID: Int64
    enum Mode: String, CaseIterable {
        case new = "Mehr neue Karten", review = "Mehr Wiederholungen", forgot = "Vergessene Karten", ahead = "Vorauslernen", all = "Alle Karten üben"
        var unit: String { switch self { case .new, .review, .all: "Karten"; case .forgot, .ahead: "Tage" } }
        var question: String { switch self { case .new, .review: "Heute zusätzlich"; case .forgot: "Aus den letzten"; case .ahead: "Fällig in den nächsten"; case .all: "Höchstens" } }
        var start: Int { switch self { case .new: 10; case .review: 50; case .all: 100; case .forgot, .ahead: 1 } }
    }
    @State private var mode: Mode = .new
    @State private var amount = 10
    var body: some View {
        SheetFrame(title: "Mehr lernen", width: 400) {
            VStack(spacing: 14) {
                OptionList(options: Mode.allCases.map { ($0, $0.rawValue) }, selection: $mode).padding(.horizontal, -8).onChange(of: mode) { amount = mode.start }
                HStack(spacing: 10) {
                    Text(mode.question).font(.system(size: 13.5)).foregroundStyle(.secondary)
                    Spacer()
                    NumberField(name: "Anzahl", value: $amount)
                    Text(amount == 1 ? (mode.unit == "Tage" ? "Tag" : "Karte") : mode.unit).font(.system(size: 13.5)).frame(width: 46, alignment: .leading)
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, 22)
        } footer: {
            Button("Abbrechen") { dismiss() }.buttonStyle(QuietButtonStyle())
            Button("Lernen") { start() }.keyboardShortcut(.defaultAction).buttonStyle(PrimaryButtonStyle())
        }
    }
    private func start() {
        var request = Anki_Scheduler_CustomStudyRequest()
        request.deckID = deckID
        let n = max(1, amount)
        switch mode {
        case .new: request.newLimitDelta = Int32(n)
        case .review: request.reviewLimitDelta = Int32(n)
        case .forgot: request.forgotDays = UInt32(n)
        case .ahead: request.reviewAheadDays = UInt32(n)
        case .all: request.cram.kind = .all; request.cram.cardLimit = UInt32(n)
        }
        let before = Set(library.flatDecks.map(\.id))
        guard library.perform(nil, { try $0.customStudy(request) }) != nil else { return }
        dismiss()
        let filtered = library.flatDecks.first { !before.contains($0.id) } ?? library.flatDecks.first { $0.filtered && $0.ready > 0 }
        let usesFiltered = ![.new, .review].contains(mode)
        library.study(usesFiltered ? filtered?.id ?? deckID : deckID)
    }
}

struct DeckTextSheet: View {
    @Environment(Library.self) private var library
    @Environment(\.closeSheet) private var dismiss
    let deckID: Int64
    @State private var text = ""
    var body: some View {
        SheetFrame(title: "Beschreibung", width: 460) {
            TextEditor(text: $text).font(.system(size: 13.5)).scrollContentBackground(.hidden).padding(10).frame(height: 130)
                .background(.primary.opacity(0.05), in: .rect(cornerRadius: 10)).padding(.horizontal, 22)
        } footer: {
            Button("Abbrechen") { dismiss() }.buttonStyle(QuietButtonStyle())
            Button("Sichern") { library.describe(deckID, text); dismiss() }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.return)
        }
        .onAppear { text = library.description(of: deckID) ?? "" }
    }
}
