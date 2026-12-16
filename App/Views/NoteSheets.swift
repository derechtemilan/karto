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
            TextField(Word.tag, text: $draft).textFieldStyle(.plain).frame(minWidth: 80)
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
    @Binding var deck: Int64
    var body: some View { DeckMenuButton(deck: $deck, filled: true) }
}

struct NotePreview: View {
    @Environment(Library.self) private var library
    let type: NoteType?
    let fields: [String]
    let tags: [String]
    var focus: FieldEditorController.FocusedCard?
    @State private var ordinal = 0
    @State private var sideOverride: Bool?

    private var note: Note { Note(typeID: type?.id ?? 0, tags: tags, fields: fields) }
    private var ordinals: [(Int, String)] {
        guard let type else { return [] }
        if type.cloze {
            return ((try? library.core.gapNumbers(in: fields)) ?? []).map { ($0 - 1, "\($0)") }
        }
        return type.templates.enumerated().map { ($0, $1.name) }
    }
    /// Bei Lückentext und Bildverdeckung startet die Vorschau auf der Vorderseite (mit […] bzw. grünen Verdeckungen).
    private var defaultAnswer: Bool { type?.cloze != true && type?.occlusion != true }
    /// Was eine Karte abfragt, für den Satz unter der Vorschau.
    private func asked(_ number: Int) -> String {
        var texts: [String] = []
        for field in fields {
            for match in field.matches(of: /\{\{c(\d+)::(.*?)(?:::.*?)?\}\}/) where Int(match.1) == number {
                texts.append(String(String(match.2).plain.prefix(30)))
            }
        }
        return texts.joined(separator: ", ")
    }
    private var showAnswer: Bool { sideOverride ?? defaultAnswer }

    var body: some View {
        let options = ordinals
        let current = options.contains { $0.0 == ordinal } ? ordinal : options.first?.0 ?? 0
        let rendered: RenderedCard? = type.flatMap { t in
            guard fields.contains(where: { !$0.isEmpty }) else { return nil }
            return try? CardRenderer.render(note: note, ordinal: current, type: t, library: library)
        }
        VStack(spacing: 0) {
            if rendered != nil {
                HStack(spacing: 8) {
                    if options.count > 1 {
                        if type?.cloze == true { Text(L("Karte")).font(.system(size: 12.5)).foregroundStyle(.secondary).lineLimit(1).fixedSize() }
                        Switcher(options: options, selection: Binding(get: { current }, set: { ordinal = $0 }))
                    }
                    Spacer(minLength: 8)
                    Switcher(
                        options: [(false, L("Vorderseite")), (true, L("Rückseite"))],
                        selection: Binding(get: { showAnswer }, set: { sideOverride = $0 })
                    )
                }
                .padding(.horizontal, 14).frame(height: 48)
            }
            Group {
                if let card = rendered {
                    CardPreview(card: card, answer: showAnswer)
                    if options.count > 1, type?.cloze == true, type?.occlusion != true {
                        Text(L("Diese Karte fragt „\(asked(current + 1))“ ab. Die anderen Lücken haben eigene Karten."))
                            .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 24).padding(.vertical, 16)
                    }
                } else {
                    Text("Vorschau").font(.system(size: 13)).foregroundStyle(.tertiary).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .onChange(of: focus) { _, card in if let card { ordinal = card.number - 1 } }
        .onChange(of: type?.id) { _, _ in sideOverride = nil; ordinal = 0 }
    }
}

/// Bearbeitet eine bestehende Notiz und speichert beim Verlassen.
struct NoteEditor: View {
    @Environment(Library.self) private var library
    let noteID: Int64
    @State private var note = Note()
    @State private var saved = Note()
    @State private var type: NoteType?
    @State private var controller: FieldEditorController?
    @State private var pending: Task<Void, Never>?

    private var isTextCloze: Bool { type?.cloze == true && type?.occlusion != true }

    var body: some View {
        VStack(spacing: 10) {
            if let controller {
                HStack { FormatBar(controller: controller, cloze: isTextCloze); Spacer() }.padding(.horizontal, 20)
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
        guard let fresh = library.note(noteID), let type = library.noteType(fresh.typeID) else { return }
        note = fresh; saved = fresh; self.type = type
        controller?.load(names: type.fields.map(\.name), values: fresh.fields, key: "\(noteID)-\(UUID())", cloze: type.cloze && !type.occlusion)
    }
    private func save(_ id: Int64) {
        pending?.cancel()
        guard note.id == id, note != saved, id != 0 else { return }
        if library.change(nil, { try $0.updateNotes([note]) }) != nil { saved = note }
    }
}

struct EditNoteSheet: View {
    @Environment(\.closeSheet) private var dismiss
    let noteID: Int64
    var body: some View {
        SheetFrame(title: L("Karte bearbeiten"), width: 640) {
            NoteEditor(noteID: noteID).frame(height: 440)
        } footer: {
            Button("Fertig") { dismiss() }.keyboardShortcut(.return).buttonStyle(PrimaryButtonStyle()).tip("Fertig", "⌘⏎")
        }
    }
}
