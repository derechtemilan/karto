import SwiftUI

struct NoteTypesSheet: View {
    var initial: Int64?
    @Environment(Library.self) private var library
    @Environment(\.closeSheet) private var dismiss
    @State private var selected: Int64?
    @State private var type: NoteType?
    @State private var original: NoteType?
    @State private var tab = 0
    @State private var template = 0

    var body: some View {
        let grouped = library.groupedNoteTypes
        SheetFrame(title: L("Notiztypen"), width: 980) {
            HStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 1) {
                        ForEach(grouped.standard) { item in row(item) }
                        if !grouped.standard.isEmpty && !grouped.custom.isEmpty {
                            Hairline().padding(.horizontal, 10).padding(.vertical, 6)
                        }
                        ForEach(grouped.custom) { item in row(item) }
                    }.padding(8)
                }.frame(width: 230)
                Hairline(vertical: true)
                if type != nil { editor } else { Color.clear }
            }
            .frame(height: 500).overlay(alignment: .top) { Hairline() }.overlay(alignment: .bottom) { Hairline() }
        } footer: {
            Button("Kopieren") { duplicate() }.buttonStyle(QuietButtonStyle()).disabled(type == nil)
            Button("Löschen") { askDelete() }.buttonStyle(QuietButtonStyle()).disabled(type == nil || library.noteTypes.count < 2)
            Button("Schließen") { dismiss() }.buttonStyle(QuietButtonStyle())
            Button("Sichern") { save() }.buttonStyle(PrimaryButtonStyle()).disabled(type == original || type == nil)
        }
        .onAppear { selected = initial ?? grouped.standard.first?.id ?? library.noteTypes.first?.id }
        .onChange(of: selected) { load() }
    }

    private func row(_ item: NoteTypeInfo) -> some View {
        Button { selected = item.id } label: {
            HStack { Text(item.name).font(.system(size: 13)).lineLimit(1); Spacer(); Text(item.count, format: .number).font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit() }.padding(.horizontal, 10).frame(height: 32)
        }.buttonStyle(WashButtonStyle(selected: item.id == selected, radius: 8))
    }

    private func askDelete() {
        guard let id = selected else { return }
        library.askDeleteNoteType(id) {
            selected = library.groupedNoteTypes.standard.first?.id ?? library.noteTypes.first?.id
        }
    }

    private var bound: Binding<NoteType> { Binding(get: { type ?? .init() }, set: { type = $0 }) }

    private var editor: some View {
        VStack(spacing: 12) {
            HStack {
                TextField("Name", text: bound.name).field().frame(width: 220)
                Spacer()
                Switcher(options: [(0, L("Felder")), (1, L("Vorderseite")), (2, L("Rückseite")), (3, L("Stil"))], selection: $tab)
            }
            if tab == 0 { fields } else {
                HStack(spacing: 14) {
                    VStack(spacing: 8) {
                        if tab < 3, bound.wrappedValue.templates.count > 1 {
                            HStack { ChoiceButton(title: bound.wrappedValue.templates[template].name, filled: true) { for (i, item) in bound.wrappedValue.templates.enumerated() { MenuEntry.item(item.name, checked: i == template) { template = i } } }; Spacer() }
                        }
                        CodeEditor(text: tab == 3 ? bound.css : tab == 1 ? bound.templates[template].front : bound.templates[template].back)
                    }
                    preview.frame(width: 300)
                }
            }
        }
        .padding(16)
    }

    private var fields: some View {
        List {
            ForEach(Array(bound.wrappedValue.fields.enumerated()), id: \.offset) { i, _ in
                HStack {
                    TextField("Feld", text: bound.fields[i].name).textFieldStyle(.plain)
                    Toggle(String(localized: "feld.behalten", defaultValue: "Behalten"), isOn: bound.fields[i].sticky).toggleStyle(.checkbox)
                    IconButton(.close, L("Feld entfernen"), size: 14) { type?.fields.remove(at: i) }
                        .disabled(bound.wrappedValue.fields.count < 2 || bound.wrappedValue.fields[i].locked).accessibilityLabel("Entfernen")
                }.frame(height: 28)
            }
            .onMove { type?.fields.move(fromOffsets: $0, toOffset: $1) }
            Button("Feld hinzufügen") {
                type?.fields.append(.init(name: L("Feld \(bound.wrappedValue.fields.count + 1)")))
            }.buttonStyle(QuietButtonStyle())
        }
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder private var preview: some View {
        if let type {
            // Bis zum Sichern nennen die Vorlagen noch die alten Feldnamen.
            let shown: NoteType = { var shown = type; shown.fields = (original ?? type).fields; return shown }()
            let note = Note(typeID: type.id, fields: shown.fields.map { type.cloze ? "{{c1::\($0.name)}}" : $0.name })
            if let card = try? CardRenderer.render(note: note, ordinal: type.cloze ? 0 : template, type: shown, library: library) {
                CardPreview(card: card, answer: tab != 1)
                    .background(Theme.surface).clipShape(.rect(cornerRadius: Theme.radius))
                    .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.line))
            }
        }
    }

    private func load() {
        template = 0
        type = selected.flatMap { library.noteType($0) }; original = type
    }
    private func save() {
        guard let type, let original else { return }
        func store() { if library.change(L("Gesichert"), { try $0.saveNoteType(type) }) != nil { load() } }
        if type.rebuilds(original) { library.rebuild(store) } else { store() }
    }
    private func duplicate() {
        guard let id = selected, let copyID = library.duplicateNoteType(id) else { return }
        selected = copyID
    }
}

private struct CodeEditor: View {
    @Binding var text: String
    var body: some View {
        TextEditor(text: $text).font(.system(size: 12.5, design: .monospaced)).scrollContentBackground(.hidden).padding(8)
            .background(Theme.surface, in: .rect(cornerRadius: Theme.radius))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.line))
    }
}
