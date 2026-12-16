import AppKit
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

    // Zustand für „Bildverdeckung“ direkt in „Neue Karte“
    @State private var occlusionURL: URL?
    @State private var occlusionImage: NSImage?
    @State private var occlusionMasks: [CGRect] = []
    @State private var occlusionHeader = ""
    @State private var occlusionHideAll = true
    @State private var occlusionDataURL = ""

    private var isOcclusion: Bool { type?.occlusion == true }
    private var isCloze: Bool { type?.cloze == true && type?.occlusion != true }
    /// Bevorzugter Lückentext-Typ für den automatischen Wechsel beim Anlegen einer Lücke.
    private var clozeTypeID: Int64? {
        let grouped = library.groupedNoteTypes
        return (grouped.standard + grouped.custom).first {
            guard let t = library.noteType($0.id) else { return false }
            return t.cloze && !t.occlusion
        }?.id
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
    private var canAdd: Bool {
        isOcclusion ? (occlusionURL != nil && !occlusionMasks.isEmpty) : !library.draft.isEmpty
    }
    private var hasPreviewContent: Bool {
        isOcclusion ? !occlusionDataURL.isEmpty : !library.draft.isEmpty
    }
    private var previewFields: [String] {
        guard isOcclusion else { return library.draft.fields }
        let shapes = Library.occlusionText(masks: occlusionMasks, hideAll: occlusionHideAll)
        let img = occlusionDataURL.isEmpty ? "" : "<img src=\"\(occlusionDataURL)\">"
        let count = max(3, type?.fields.count ?? 5)
        var values = Array(repeating: "", count: count)
        values[0] = shapes
        values[1] = img
        values[2] = occlusionHeader
        return values
    }

    var body: some View {
        @Bindable var library = library
        let draft = library.draft
        VStack(spacing: 0) {
            PageBar(title: L("Neue Karte"), detail: added > 0 ? L("\(added) hinzugefügt") : "") { IconButton(.back, L("Zurück"), keys: "Esc") { library.back() } } actions: {
                IconButton(.eye, showsPreview ? L("Vorschau ausblenden") : L("Vorschau zeigen"), selected: showsPreview) { showsPreview.toggle() }
                Button("Hinzufügen") { add() }.buttonStyle(PrimaryButtonStyle()).disabled(!canAdd).keyboardShortcut(.return).tip("Hinzufügen", "⌘⏎").padding(.horizontal, 4)
            }
            GeometryReader { box in
                let beside = showsPreview && hasPreviewContent && box.size.width > 820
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
                            if !isOcclusion, let controller {
                                FormatBar(controller: controller, cloze: isCloze || clozeTypeID != nil).opacity(editing || !draft.isEmpty ? 1 : 0.35)
                            }
                        }
                        .padding(.horizontal, 16).padding(.top, 20).padding(.bottom, 14)

                        if isOcclusion {
                            occlusionArea
                        } else if let controller {
                            FieldEditor(controller: controller)
                        }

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
                                if !isOcclusion { TagField(tags: $library.draft.tags) }
                                Spacer()
                                Button("Mit Agent schreiben") { library.agent.draft = L("Erstelle 10 Karten zu "); library.showAgent = true; library.composing += 1 }.buttonStyle(QuietButtonStyle())
                            }
                        }
                        .padding(.horizontal, 24).padding(.vertical, 16)
                    }
                    .frame(maxWidth: 760).frame(maxWidth: .infinity)
                    if beside {
                        Hairline(vertical: true)
                        NotePreview(type: type, fields: previewFields, tags: draft.tags).frame(width: min(460, box.size.width * 0.42))
                    }
                }
            }
        }
        .onAppear(perform: start)
        .onChange(of: occlusionURL) { _, url in updateOcclusionPreview(url) }
        // Typ und damit auch die Vorschau richten sich nach dem gewählten Stapel.
        .onChange(of: library.draft.deck) { if controller != nil, let id = library.usualType(in: library.draft.deck) { choose(id) } }
        .onChange(of: library.sheet == nil) { _, closed in
            guard closed, controller != nil else { return }
            let id = library.noteTypes.contains { $0.id == library.draft.type } ? library.draft.type : (library.groupedNoteTypes.standard.first?.id ?? library.noteTypes.first?.id ?? 0)
            choose(id)
        }
        .background { if !library.keysBusy, library.marked.isEmpty, controller?.activeCloze == nil { Button("") { library.back() }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) } }
    }

    private var occlusionArea: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                OcclusionCanvas(url: $occlusionURL, image: $occlusionImage, masks: $occlusionMasks, height: 340)
                if occlusionImage != nil {
                    HStack(spacing: 12) {
                        Text(occlusionMasks.isEmpty ? L("Ziehe Kästen über die Bereiche, die du abdecken willst") : occlusionMasks.count == 1 ? L("1 Bereich · 1 Karte") : L("\(occlusionMasks.count) Bereiche · \(occlusionMasks.count) Karten"))
                            .font(.system(size: 12.5)).foregroundStyle(.secondary).monospacedDigit()
                        Spacer()
                        if !occlusionMasks.isEmpty {
                            Button(L("Letzte entfernen")) { occlusionMasks.removeLast() }.buttonStyle(QuietButtonStyle())
                        }
                        Button(L("Anderes Bild")) {
                            occlusionURL = nil; occlusionImage = nil; occlusionMasks = []; occlusionDataURL = ""
                        }.buttonStyle(QuietButtonStyle())
                    }
                }
                HStack(spacing: 14) {
                    TextField(L("Titel"), text: $occlusionHeader).field()
                    Toggle(L("Alle verdecken"), isOn: $occlusionHideAll).toggleStyle(.switch).controlSize(.small).tint(Theme.accent).font(.system(size: 13))
                }
            }
            .padding(.horizontal, 24).padding(.top, 4).padding(.bottom, 8)
        }
    }

    private func updateOcclusionPreview(_ url: URL?) {
        guard let url else { occlusionDataURL = ""; return }
        let ext = url.pathExtension.lowercased()
        let webMime: String? = switch ext {
        case "png": "image/png"
        case "jpg", "jpeg": "image/jpeg"
        case "webp": "image/webp"
        case "gif": "image/gif"
        case "svg": "image/svg+xml"
        default: nil
        }
        if let mime = webMime, let data = try? Data(contentsOf: url) {
            occlusionDataURL = "data:\(mime);base64,\(data.base64EncodedString())"
        } else if let img = occlusionImage,
                  let tiff = img.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) {
            occlusionDataURL = "data:image/png;base64,\(png.base64EncodedString())"
        } else {
            occlusionDataURL = ""
        }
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
        library.draft.type = id; type = library.noteType(id); problem = nil
        if type?.occlusion != true { show(library.draft.fields) }
    }
    private func show(_ values: [String]) {
        guard let type else { return }
        round += 1
        library.draft.fields = type.fields.indices.map { values[safe: $0] ?? "" }
        let textCloze = type.cloze && !type.occlusion
        controller?.load(names: type.fields.map(\.name), values: library.draft.fields, key: "\(type.id)-\(round)", cloze: textCloze, canSwitchToCloze: !textCloze && !type.occlusion && clozeTypeID != nil)
    }
    private func add() {
        guard let type else { return }
        let draft = library.draft
        if type.occlusion {
            guard let url = occlusionURL, !occlusionMasks.isEmpty else { return }
            let count = occlusionMasks.count
            if library.addOcclusion(image: url, masks: occlusionMasks, hideAll: occlusionHideAll, header: occlusionHeader, deck: draft.deck) != nil {
                added += count
                occlusionURL = nil; occlusionImage = nil; occlusionMasks = []; occlusionHeader = ""; occlusionDataURL = ""
            }
            return
        }
        guard !draft.isEmpty else { return }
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
