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
    @State private var type: NoteType?
    @State private var controller: FieldEditorController?
    @State private var round = 0
    @State private var added = 0
    @State private var problem: String?
    @State private var editing = false
    @AppStorage("composePreview") private var showsPreview = true

    private var isCloze: Bool { type?.cloze == true }
    /// Bevorzugter Lückentext-Typ für den automatischen Wechsel beim Anlegen einer Lücke.
    private var clozeTypeID: Int64? {
        let grouped = library.groupedNoteTypes
        return (grouped.standard + grouped.custom).first { library.noteType($0.id)?.cloze == true }?.id
    }
    /// Anzahl der Lücken und daraus entstehender Karten.
    private var clozeSummary: (gaps: Int, cards: Int) {
        var gaps = 0, numbers = Set<Int>()
        for field in library.draft.fields {
            for match in field.matches(of: /\{\{c(\d+)::/) {
                if let n = Int(match.1), n > 0 { gaps += 1; numbers.insert(n) }
            }
        }
        return (gaps, numbers.count)
    }
    private func clozeLabel(_ gaps: Int, _ cards: Int) -> String {
        switch (gaps, cards) {
        case (1, 1): L("1 Lücke · 1 Karte")
        case (_, 1): L("\(gaps) Lücken · 1 Karte")
        default: L("\(gaps) Lücken · \(cards) Karten")
        }
    }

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
                            ChoiceButton(title: type?.name ?? L("Typ")) {
                                let grouped = library.groupedNoteTypes
                                for item in grouped.standard { typeEntry(item, selected: draft.type) }
                                if !grouped.standard.isEmpty && !grouped.custom.isEmpty { MenuEntry.divider }
                                for item in grouped.custom { typeEntry(item, selected: draft.type) }
                                MenuEntry.divider
                                MenuEntry.item(L("Notiztypen verwalten"), opensPage: true) { library.sheet = .noteTypes(draft.type) }
                            }
                            Spacer(minLength: 8)
                            if let controller { FormatBar(controller: controller, cloze: isCloze || clozeTypeID != nil).opacity(editing || !draft.isEmpty ? 1 : 0.35) }
                        }
                        .padding(.horizontal, 16).padding(.top, 20).padding(.bottom, 14)
                        if let controller { FieldEditor(controller: controller) }
                        VStack(alignment: .leading, spacing: 10) {
                            if let problem { HStack(spacing: 8) { Icon(.warning, size: 16).foregroundStyle(Theme.warning); Text(problem).font(.system(size: 13)) } }
                            if isCloze {
                                let info = clozeSummary
                                if info.gaps > 0 {
                                    HStack(spacing: 6) {
                                        Icon(.cloze, size: 14).foregroundStyle(.secondary)
                                        Text(clozeLabel(info.gaps, info.cards)).font(.system(size: 12.5)).foregroundStyle(.secondary).monospacedDigit()
                                    }
                                } else if !draft.isEmpty {
                                    Text(L("Markiere ein Wort für eine Lücke")).font(.system(size: 12.5)).foregroundStyle(.tertiary)
                                }
                            }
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
        .onChange(of: library.sheet == nil) { _, closed in
            guard closed, controller != nil else { return }
            let id = library.noteTypes.contains { $0.id == library.draft.type } ? library.draft.type : (library.groupedNoteTypes.standard.first?.id ?? library.noteTypes.first?.id ?? 0)
            choose(id)
        }
        .background { if !library.keysBusy, library.marked.isEmpty { Button("") { library.back() }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) } }
    }

    private func typeEntry(_ item: NoteTypeInfo, selected: Int64) -> MenuEntry {
        MenuEntry.item(item.name, checked: item.id == selected, extras: [
            .item(L("Bearbeiten"), glyph: .edit) { library.sheet = .noteTypes(item.id) },
            .item(L("Kopieren"), glyph: .copy) {
                if let copyID = library.duplicateNoteType(item.id) { choose(copyID) }
            },
            .divider,
            .item(L("Löschen"), destructive: true, enabled: library.noteTypes.count > 1, glyph: .delete) {
                library.askDeleteNoteType(item.id) {
                    if library.draft.type == item.id, let fallback = library.groupedNoteTypes.standard.first?.id ?? library.noteTypes.first?.id { choose(fallback) }
                }
            },
        ]) { choose(item.id) }
    }

    private func start() {
        let editor = FieldEditorController(library: library, large: true)
        editor.onChange = { library.draft.fields = $0; problem = nil; editing = true }
        editor.onRequestCloze = {
            guard !isCloze, let target = clozeTypeID else { return }
            choose(target)
            library.toast = L("Auf Lückentext gewechselt")
        }
        controller = editor
        let defaults = try? library.core.addingDefaults()
        if library.deck(library.draft.deck)?.filtered != false { library.draft.deck = (defaults?.deck).flatMap { library.deck($0)?.id } ?? library.flatDecks.first { !$0.filtered }?.id ?? 1 }
        // Eine angefangene Karte behält ihren Typ, sonst richtet er sich nach dem Stapel.
        let known = !library.draft.isEmpty && library.noteTypes.contains { $0.id == library.draft.type }
        choose(known ? library.draft.type : library.usualType(in: library.draft.deck) ?? defaults?.type ?? library.noteTypes.first?.id ?? 0)
    }
    private func choose(_ id: Int64) {
        library.draft.type = id; type = library.noteType(id); show(library.draft.fields)
    }
    private func show(_ values: [String]) {
        guard let type else { return }
        round += 1
        library.draft.fields = type.fields.indices.map { values[safe: $0] ?? "" }
        controller?.load(names: type.fields.map(\.name), values: library.draft.fields, key: "\(type.id)-\(round)", cloze: type.cloze, canSwitchToCloze: !type.cloze && clozeTypeID != nil)
    }
    private func add() {
        guard let type, !library.draft.isEmpty else { return }
        let draft = library.draft
        do {
            switch try library.core.problem(in: Note(typeID: type.id, tags: draft.tags, fields: draft.fields)) {
            case .empty: problem = L("Das erste Feld ist leer"); return
            case .missingGap: problem = L("Es fehlt eine Lücke"); return
            case .typeWithoutGap: problem = L("Dieser Typ hat keine Lücken"); return
            default: break
            }
        } catch { problem = error.localizedDescription; return }
        if library.change(L("Hinzugefügt"), { try $0.addNotes([NewNote(typeID: type.id, deckID: draft.deck, fields: draft.fields, tags: draft.tags)]) }) != nil {
            added += 1; editing = false
            show(type.fields.enumerated().map { $1.sticky ? library.draft.fields[$0] : "" })
        }
    }
}

extension Library {
    /// Der Typ, den die neuesten Karten eines Stapels meistens haben. Leere Stapel schauen beim Oberstapel nach, danach gilt der einfache Typ.
    func usualType(in deck: Int64) -> Int64? {
        guard var path = self.deck(deck)?.path else { return nil }
        while true {
            let counts = Dictionary(grouping: (try? core.recentTypes("deck:" + quoted(path), limit: 20)) ?? []) { $0 }
            if let best = counts.max(by: { $0.value.count < $1.value.count }) { return best.key }
            guard let cut = path.range(of: "::", options: .backwards) else { return noteTypes.first { ["Einfach", "Basic"].contains($0.name) }?.id }
            path = String(path[..<cut.lowerBound])
        }
    }
}
