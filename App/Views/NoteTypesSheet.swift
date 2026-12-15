import AnkiCore
import SwiftUI

struct NoteTypesSheet: View {
    @Environment(Library.self) private var library
    @Environment(\.closeSheet) private var dismiss
    @State private var selected: Int64?
    @State private var type: Anki_Notetypes_Notetype?
    @State private var original: Anki_Notetypes_Notetype?
    @State private var tab = 0
    @State private var template = 0

    var body: some View {
        SheetFrame(title: L("Notiztypen"), width: 980) {
            HStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 1) {
                        ForEach(library.noteTypes) { item in
                            Button { selected = item.id } label: {
                                HStack { Text(item.name).font(.system(size: 13)).lineLimit(1); Spacer(); Text(item.count, format: .number).font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit() }.padding(.horizontal, 10).frame(height: 32)
                            }.buttonStyle(WashButtonStyle(selected: item.id == selected, radius: 8))
                        }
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
        .onAppear { selected = library.noteTypes.first?.id }
        .onChange(of: selected) { load() }
    }

    private func askDelete() {
        guard let type, let id = selected else { return }
        library.confirmation = .init(title: L("\(type.name) löschen?"), detail: L("Alle Karten mit diesem Notiztyp werden mit gelöscht."), button: L("Löschen")) {
            library.perform(L("Gelöscht")) { var r = Anki_Notetypes_NotetypeId(); r.ntid = id; _ = try $0.removeNotetype(r) }
            selected = library.noteTypes.first?.id
        }
    }

    private var bound: Binding<Anki_Notetypes_Notetype> { Binding(get: { type ?? .init() }, set: { type = $0 }) }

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
                        CodeEditor(text: tab == 3 ? bound.config.css : tab == 1 ? bound.templates[template].config.qFormat : bound.templates[template].config.aFormat)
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
                    Toggle(String(localized: "feld.behalten", defaultValue: "Behalten"), isOn: bound.fields[i].config.sticky).toggleStyle(.checkbox)
                    IconButton(.close, L("Feld entfernen"), size: 14) { type?.fields.remove(at: i) }
                        .disabled(bound.wrappedValue.fields.count < 2 || bound.wrappedValue.fields[i].config.preventDeletion).accessibilityLabel("Entfernen")
                }.frame(height: 28)
            }
            .onMove { type?.fields.move(fromOffsets: $0, toOffset: $1) }
            Button("Feld hinzufügen") {
                var field = Anki_Notetypes_Notetype.Field()
                field.name = L("Feld \(bound.wrappedValue.fields.count + 1)")
                field.config.fontName = "Arial"; field.config.fontSize = 20
                type?.fields.append(field)
            }.buttonStyle(QuietButtonStyle())
        }
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder private var preview: some View {
        if let type {
            let cloze = type.config.kind == .cloze
            let note: Anki_Notes_Note = {
                var n = Anki_Notes_Note(); n.notetypeID = type.id
                n.fields = (original ?? type).fields.map { cloze ? "{{c1::\($0.name)}}" : $0.name }
                return n
            }()
            if var card = try? CardRenderer.render(note: note, ordinal: cloze ? 0 : template, type: type, library: library) {
                let _ = card.css = type.config.css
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
        guard let type else { return }
        if library.perform(L("Gesichert"), { try $0.updateNotetype(type) }) != nil { load() }
    }
    private func duplicate() {
        guard var copy = type else { return }
        copy.id = 0; copy.name += L(" Kopie")
        for i in copy.fields.indices { copy.fields[i].clearOrd() }
        for i in copy.templates.indices { copy.templates[i].clearOrd() }
        if let id = library.perform(nil, { try $0.addNotetype(copy).id }) { selected = id }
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
