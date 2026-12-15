import AnkiCore
import SwiftUI

struct CustomStudySheet: View {
    @Environment(Library.self) private var library
    @Environment(\.closeSheet) private var dismiss
    let deckID: Int64
    @State private var mode: StudyMode = .new
    @State private var amount = 10
    var body: some View {
        SheetFrame(title: L("Mehr lernen"), width: 400) {
            VStack(spacing: 14) {
                OptionList(options: StudyMode.allCases.map { ($0, $0.name) }, selection: $mode).padding(.horizontal, -8).onChange(of: mode) { amount = mode.start }
                HStack(spacing: 10) {
                    Text(mode.question).font(.system(size: 13.5)).foregroundStyle(.secondary)
                    Spacer()
                    NumberField(name: L("Anzahl"), value: $amount)
                    Text(mode.unit(for: amount)).font(.system(size: 13.5)).frame(width: 46, alignment: .leading)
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
        guard let target = library.prepare(mode, amount: amount, deck: deckID) else { return }
        dismiss()
        library.study(target)
    }
}

struct DeckTextSheet: View {
    @Environment(Library.self) private var library
    @Environment(\.closeSheet) private var dismiss
    let deckID: Int64
    @State private var text = ""
    var body: some View {
        SheetFrame(title: L("Beschreibung"), width: 460) {
            TextEditor(text: $text).font(.system(size: 13.5)).scrollContentBackground(.hidden).padding(10).frame(height: 130)
                .background(.primary.opacity(0.05), in: .rect(cornerRadius: 10)).padding(.horizontal, 22)
        } footer: {
            Button("Abbrechen") { dismiss() }.buttonStyle(QuietButtonStyle())
            Button("Sichern") { library.describe(deckID, text); dismiss() }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.return)
        }
        .onAppear { text = library.description(of: deckID) ?? "" }
    }
}
