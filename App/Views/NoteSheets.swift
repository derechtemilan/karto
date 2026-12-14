import AnkiCore
import SwiftUI

struct TagField: View {
    @Environment(Library.self) private var library
    @Binding var tags: [String]
    @State private var draft = ""
    private var matches: [String] {
        draft.isEmpty ? [] : library.tags.filter { $0.localizedCaseInsensitiveContains(draft) && !tags.contains($0) }.prefix(4).map { $0 }
    }
    var body: some View {
        HStack(spacing: 6) {
            Icon(.tag, size: 16).foregroundStyle(.secondary)
            ForEach(tags, id: \.self) { tag in
                Button { tags.removeAll { $0 == tag } } label: {
                    HStack(spacing: 4) { Text(tag); Icon(.close, size: 11) }
                        .font(.callout).padding(.horizontal, 8).frame(height: 24).background(.primary.opacity(0.07), in: .capsule)
                }.buttonStyle(.plain).accessibilityLabel("\(tag) entfernen")
            }
            TextField("Tag", text: $draft).textFieldStyle(.plain).frame(minWidth: 80)
                .onSubmit { add(draft) }
                .onChange(of: draft) { if draft.hasSuffix(" ") || draft.hasSuffix(",") { add(draft) } }
            ForEach(matches, id: \.self) { tag in Button(tag) { add(tag) }.buttonStyle(.link) }
        }
        .frame(height: 30)
    }
    private func add(_ text: String) {
        let clean = text.trimmingCharacters(in: .init(charactersIn: " ,"))
        if !clean.isEmpty, !tags.contains(clean) { tags.append(clean) }
        draft = ""
    }
}

struct DeckPicker: View {
    @Environment(Library.self) private var library
    @Binding var deck: Int64
    var body: some View {
        Picker("Stapel", selection: $deck) {
            ForEach(library.flatDecks.filter { !$0.filtered }) { Text($0.path.replacingOccurrences(of: "::", with: " / ")).tag($0.id) }
        }
    }
}

struct AddNoteSheet: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    let initialDeck: Int64?
    @State private var deck: Int64 = 1
    @State private var type: Anki_Notetypes_Notetype?
    @State private var typeID: Int64 = 0
    @State private var fields: [String] = []
    @State private var tags: [String] = []
    @State private var controller: FieldEditorController?
    @State private var round = 0
    @State private var added = 0
    @State private var problem: String?

    var body: some View {
        SheetFrame(title: "Neue Karte", width: 860) {
            HStack(spacing: 16) {
                DeckPicker(deck: $deck)
                Picker("Typ", selection: $typeID) {
                    ForEach(library.noteTypes) { Text($0.name).tag($0.id) }
                }
                Spacer(minLength: 0)
                if let controller { FormatBar(controller: controller, cloze: isCloze) }
            }
            .padding(.horizontal, 24).padding(.bottom, 14)
            HStack(spacing: 0) {
                if let controller { FieldEditor(controller: controller) }
                NotePreview(type: type, fields: fields, tags: tags)
                    .frame(width: 340).padding(.trailing, 24)
            }
            .frame(height: 360)
            TagField(tags: $tags).padding(.horizontal, 24).padding(.top, 12)
        } footer: {
            if let problem { Text(problem).foregroundStyle(Theme.learn) }
            else if added > 0 { Text("\(added) hinzugefügt").foregroundStyle(.secondary) }
            Button("Schließen") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(QuietButtonStyle())
            Button("Hinzufügen") { add() }.keyboardShortcut(.return).buttonStyle(PrimaryButtonStyle())
                .disabled(fields.allSatisfy { $0.plain.isEmpty && !$0.contains("<img") })
        }
        .onAppear(perform: start)
        .onChange(of: typeID) { _, id in
            let old = fields
            type = library.noteType(id)
            reset(keeping: old)
        }
    }

    private var isCloze: Bool { type?.config.kind == .cloze }

    private func start() {
        let editor = FieldEditorController(library: library)
        editor.onChange = { fields = $0; problem = nil }
        controller = editor
        let defaults = try? library.client.defaultsForAdding(.init())
        deck = initialDeck.flatMap { library.deck($0)?.filtered == false ? $0 : nil } ?? defaults?.deckID ?? library.flatDecks.first?.id ?? 1
        typeID = defaults?.notetypeID ?? library.noteTypes.first?.id ?? 0
    }
    private func reset(keeping old: [String] = []) {
        guard let type else { return }
        round += 1
        fields = type.fields.indices.map { old[safe: $0] ?? "" }
        controller?.load(names: type.fields.map(\.name), values: fields, key: "\(typeID)-\(round)")
    }
    private func add() {
        guard let type else { return }
        var note = Anki_Notes_Note()
        do {
            var id = Anki_Notetypes_NotetypeId(); id.ntid = type.id
            note = try library.client.newNote(id)
            note.fields = fields; note.tags = tags
            switch try library.client.noteFieldsCheck(note).state {
            case .empty: problem = "Das erste Feld ist leer"; return
            case .missingCloze: problem = "Es fehlt eine Lücke"; return
            case .notetypeNotCloze: problem = "Dieser Typ hat keine Lücken"; return
            default: break
            }
        } catch { problem = error.localizedDescription; return }
        var request = Anki_Notes_AddNoteRequest()
        request.note = note; request.deckID = deck
        if library.perform(nil, { try $0.addNote(request) }) != nil {
            added += 1
            let sticky = type.fields.enumerated().map { $1.config.sticky ? fields[$0] : "" }
            reset(keeping: sticky)
        }
    }
}

struct NotePreview: View {
    @Environment(Library.self) private var library
    let type: Anki_Notetypes_Notetype?
    let fields: [String]
    let tags: [String]
    @State private var ordinal = 0

    private var note: Anki_Notes_Note {
        var note = Anki_Notes_Note(); note.notetypeID = type?.id ?? 0; note.fields = fields; note.tags = tags
        return note
    }
    private var ordinals: [(Int, String)] {
        guard let type else { return [] }
        if type.config.kind == .cloze {
            let numbers = (try? library.client.clozeNumbersInNote(note).numbers.sorted()) ?? []
            return numbers.map { (Int($0) - 1, "\($0)") }
        }
        return type.templates.enumerated().map { ($0, $1.name) }
    }
    var body: some View {
        let options = ordinals
        let current = options.contains { $0.0 == ordinal } ? ordinal : options.first?.0 ?? 0
        VStack(spacing: 10) {
            if options.count > 1 {
                Picker("Karte", selection: Binding(get: { current }, set: { ordinal = $0 })) {
                    ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
                }.labelsHidden().pickerStyle(.segmented)
            }
            Group {
                if let type, fields.contains(where: { !$0.isEmpty }), let card = try? CardRenderer.render(note: note, ordinal: current, type: type, library: library) {
                    CardPreview(card: card)
                } else { Text("Vorschau").font(.system(size: 13)).foregroundStyle(.tertiary).frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
            .background(Theme.surface).clipShape(.rect(cornerRadius: Theme.radius))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.line))
        }
    }
}

/// Bearbeitet eine bestehende Notiz und speichert beim Verlassen.
struct NoteEditor: View {
    @Environment(Library.self) private var library
    let noteID: Int64
    @State private var note = Anki_Notes_Note()
    @State private var saved = Anki_Notes_Note()
    @State private var type: Anki_Notetypes_Notetype?
    @State private var controller: FieldEditorController?
    @State private var pending: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 10) {
            if let controller {
                HStack { FormatBar(controller: controller, cloze: type?.config.kind == .cloze); Spacer() }.padding(.horizontal, 20)
                FieldEditor(controller: controller)
            }
            TagField(tags: $note.tags).padding(.horizontal, 24).padding(.bottom, 12)
        }
        .onAppear {
            let editor = FieldEditorController(library: library)
            editor.onChange = { note.fields = $0 }
            controller = editor
            load()
        }
        .onChange(of: noteID) { old, _ in save(old); load() }
        .onChange(of: note) {
            pending?.cancel()
            guard note != saved else { return }
            pending = Task { try? await Task.sleep(for: .seconds(0.8)); if !Task.isCancelled { save(note.id) } }
        }
        .onDisappear { save(note.id) }
    }
    private func load() {
        guard let fresh = library.note(noteID), let type = library.noteType(fresh.notetypeID) else { return }
        note = fresh; saved = fresh; self.type = type
        controller?.load(names: type.fields.map(\.name), values: fresh.fields, key: "\(noteID)-\(UUID())")
    }
    private func save(_ id: Int64) {
        pending?.cancel()
        guard note.id == id, note != saved, id != 0 else { return }
        var request = Anki_Notes_UpdateNotesRequest(); request.notes = [note]
        if library.perform(nil, { try $0.updateNotes(request) }) != nil { saved = note }
    }
}

struct EditNoteSheet: View {
    @Environment(\.dismiss) private var dismiss
    let noteID: Int64
    let done: () -> Void
    var body: some View {
        SheetFrame(title: "Karte bearbeiten", width: 620) {
            NoteEditor(noteID: noteID).frame(height: 420)
        } footer: {
            Button("Fertig") { dismiss() }.keyboardShortcut(.defaultAction).buttonStyle(PrimaryButtonStyle())
        }
        .onDisappear { done() }
    }
}
