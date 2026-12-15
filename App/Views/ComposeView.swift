import AnkiCore
import SwiftUI

/// Angefangene Karte. Liegt im Store, damit beim Wechseln der Seite nichts verloren geht.
struct NoteDraft: Equatable {
    var deck: Int64 = 0
    var type: Int64 = 0
    var fields: [String] = []
    var tags: [String] = []
    var isEmpty: Bool { fields.allSatisfy { $0.plain.isEmpty && !$0.contains("<img") && !$0.contains("[sound:") } }
}

/// Neue Karte als eigene Seite, damit der Agent daneben offen bleiben kann.
struct ComposeView: View {
    @Environment(Library.self) private var library
    @State private var type: Anki_Notetypes_Notetype?
    @State private var controller: FieldEditorController?
    @State private var round = 0
    @State private var added = 0
    @State private var problem: String?
    @State private var editing = false
    @AppStorage("composePreview") private var showsPreview = true

    private var isCloze: Bool { type?.config.kind == .cloze }

    var body: some View {
        @Bindable var library = library
        let draft = library.draft
        VStack(spacing: 0) {
            PageBar(title: L("Neue Karte"), detail: added > 0 ? L("\(added) hinzugefügt") : "") { IconButton(.back, L("Zurück"), keys: "Esc") { library.back() } } actions: {
                IconButton(.eye, showsPreview ? L("Vorschau ausblenden") : L("Vorschau zeigen"), selected: showsPreview) { showsPreview.toggle() }
                Button("Hinzufügen") { add() }.buttonStyle(PrimaryButtonStyle()).disabled(draft.isEmpty).keyboardShortcut(.return).tip("Hinzufügen", "⌘⏎").padding(.horizontal, 4)
            }
            GeometryReader { box in
                let beside = showsPreview && !draft.isEmpty && box.size.width > 820
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 4) {
                            DeckMenuButton(deck: $library.draft.deck, strong: true)
                            ChoiceButton(title: type?.name ?? L("Typ")) { for item in library.noteTypes { MenuEntry.item(item.name, checked: item.id == draft.type) { choose(item.id) } } }
                            Spacer(minLength: 8)
                            if let controller { FormatBar(controller: controller, cloze: isCloze).opacity(editing || !draft.isEmpty ? 1 : 0.35) }
                        }
                        .padding(.horizontal, 16).padding(.top, 20).padding(.bottom, 14)
                        if let controller { FieldEditor(controller: controller) }
                        VStack(alignment: .leading, spacing: 10) {
                            if let problem { HStack(spacing: 8) { Icon(.warning, size: 16).foregroundStyle(Theme.warning); Text(problem).font(.system(size: 13)) } }
                            HStack {
                                TagField(tags: $library.draft.tags)
                                Spacer()
                                Button("Mit Agent schreiben") { library.agent.draft = L("Erstelle 10 Karten zu "); library.showAgent = true; library.composing += 1 }.buttonStyle(QuietButtonStyle())
                            }
                        }
                        .padding(.horizontal, 24).padding(.vertical, 16)
                    }
                    .frame(maxWidth: 760).frame(maxWidth: .infinity)
                    if beside {
                        Hairline(vertical: true)
                        NotePreview(type: type, fields: draft.fields, tags: draft.tags).frame(width: min(460, box.size.width * 0.42))
                    }
                }
            }
        }
        .onAppear(perform: start)
        // Typ und damit auch die Vorschau richten sich nach dem gewählten Stapel.
        .onChange(of: library.draft.deck) { if controller != nil, let id = library.usualType(in: library.draft.deck) { choose(id) } }
        .background { if !library.keysBusy, library.marked.isEmpty { Button("") { library.back() }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) } }
    }

    private func start() {
        let editor = FieldEditorController(library: library, large: true)
        editor.onChange = { library.draft.fields = $0; problem = nil; editing = true }
        controller = editor
        let defaults = try? library.client.defaultsForAdding(.init())
        if library.deck(library.draft.deck)?.filtered != false { library.draft.deck = defaults.map(\.deckID).flatMap { library.deck($0)?.id } ?? library.flatDecks.first { !$0.filtered }?.id ?? 1 }
        // Eine angefangene Karte behält ihren Typ, sonst richtet er sich nach dem Stapel.
        let known = !library.draft.isEmpty && library.noteTypes.contains { $0.id == library.draft.type }
        choose(known ? library.draft.type : library.usualType(in: library.draft.deck) ?? defaults?.notetypeID ?? library.noteTypes.first?.id ?? 0)
    }
    private func choose(_ id: Int64) {
        library.draft.type = id; type = library.noteType(id); show(library.draft.fields)
    }
    private func show(_ values: [String]) {
        guard let type else { return }
        round += 1
        library.draft.fields = type.fields.indices.map { values[safe: $0] ?? "" }
        controller?.load(names: type.fields.map(\.name), values: library.draft.fields, key: "\(type.id)-\(round)")
    }
    private func add() {
        guard let type, !library.draft.isEmpty else { return }
        var note = Anki_Notes_Note()
        do {
            var id = Anki_Notetypes_NotetypeId(); id.ntid = type.id
            note = try library.client.newNote(id)
            note.fields = library.draft.fields; note.tags = library.draft.tags
            switch try library.client.noteFieldsCheck(note).state {
            case .empty: problem = L("Das erste Feld ist leer"); return
            case .missingCloze: problem = L("Es fehlt eine Lücke"); return
            case .notetypeNotCloze: problem = L("Dieser Typ hat keine Lücken"); return
            default: break
            }
        } catch { problem = error.localizedDescription; return }
        var request = Anki_Notes_AddNoteRequest()
        request.note = note; request.deckID = library.draft.deck
        if library.perform(L("Hinzugefügt"), { try $0.addNote(request) }) != nil {
            added += 1; editing = false
            show(type.fields.enumerated().map { $1.config.sticky ? library.draft.fields[$0] : "" })
        }
    }
}

extension Library {
    /// Der Typ, den die neuesten Karten eines Stapels meistens haben. Leere Stapel schauen beim Oberstapel nach, danach gilt der einfache Typ.
    func usualType(in deck: Int64) -> Int64? {
        guard var path = self.deck(deck)?.path else { return nil }
        while true {
            let cards = ((try? search("deck:" + quoted(path), sort: "noteCrt", reverse: true)) ?? []).prefix(20)
            let counts = Dictionary(grouping: cards.compactMap { card($0).flatMap { note($0.noteID)?.notetypeID } }) { $0 }
            if let best = counts.max(by: { $0.value.count < $1.value.count }) { return best.key }
            guard let cut = path.range(of: "::", options: .backwards) else { return noteTypes.first { ["Einfach", "Basic"].contains($0.name) }?.id }
            path = String(path[..<cut.lowerBound])
        }
    }
}
