import AnkiCore
import SwiftUI
import UniformTypeIdentifiers

/// Rechte Spalte. Kommt überall dazu und kennt immer, was offen ist.
struct AgentPanel: View {
    @Environment(Library.self) private var library
    private var store: AgentStore { library.agent }
    private var focus: AgentFocus { store.chosen ?? library.agentFocus }

    var body: some View {
        VStack(spacing: 0) {
            header
            if store.chat.entries.isEmpty { start } else { conversation }
            Composer(focus: focus)
        }
        .background(Theme.side)
        .onChange(of: library.agentFocus) { store.chosen = nil }
        .task { if store.status.isEmpty { await store.check() } }
    }

    private var header: some View {
        HStack(spacing: 2) {
            Text(store.chat.title.isEmpty ? "Agent" : store.chat.title).font(.system(size: 13.5, weight: .medium)).lineLimit(1).padding(.leading, 4)
            Spacer(minLength: 8)
            if !store.chats.isEmpty {
                IconMenu(.history, "Verlauf") {
                    for chat in store.chats { MenuEntry.item(chat.title, checked: chat.id == store.chat.id) { store.open(chat.id) } }
                    if store.chats.contains(where: { $0.id == store.chat.id }) {
                        MenuEntry.divider
                        MenuEntry.item("Diesen Chat löschen", keys: "⌫", destructive: true) { store.delete(store.chat.id) }
                    }
                }
                .disabled(store.running)
            }
            IconButton(.add, "Neuer Chat", keys: "⇧⌘J") { store.newChat() }.disabled(store.running || store.chat.entries.isEmpty)
            IconButton(.panel, "Agent ausblenden", keys: "⌘J") { library.showAgent = false }
        }
        .padding(.horizontal, 12).frame(height: Theme.bar)
        .background { WindowDrag() }
        .background(Theme.side)
        .overlay(alignment: .bottom) { Hairline() }
        .zIndex(1)
    }

    // MARK: Start

    private var start: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            if store.available.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text(store.checking ? "Anbieter werden geprüft" : "Kein Anbieter bereit").font(.system(size: 13, weight: .medium))
                    if !store.checking { Button("Anbieter einrichten") { library.settingsPage = .agent; library.go(.settings) }.buttonStyle(QuietButtonStyle()) }
                }
                .padding(.horizontal, 20)
            } else {
                VStack(spacing: 1) {
                    ForEach(focus.suggestions(library)) { item in
                        Button { use(item) } label: {
                            HStack(spacing: 10) {
                                Icon(item.glyph).foregroundStyle(.secondary)
                                Text(item.title).font(.system(size: 13))
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10).frame(height: 36)
                        }
                        .buttonStyle(WashButtonStyle(radius: 8))
                    }
                }
                .padding(.horizontal, 10)
            }
        }
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func use(_ item: Suggestion) {
        if item.sends { Task { await store.send(item.prompt, library: library) } }
        else { store.draft = item.prompt; library.composing += 1 }
    }

    // MARK: Unterhaltung

    private var conversation: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(store.chat.entries) { EntryView(entry: $0, last: $0.id == store.chat.entries.last?.id) }
                if store.running {
                    VStack(alignment: .leading, spacing: 10) {
                        if !store.live.isEmpty { Markdown(text: store.live) }
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(store.liveChanges > 0 ? "\(store.liveChanges) \(store.liveChanges == 1 ? "Änderung" : "Änderungen")" : store.live.isEmpty ? "Denkt nach" : "Schreibt")
                                .font(.system(size: 12.5)).foregroundStyle(.secondary).contentTransition(.numericText())
                        }
                    }
                } else if store.chat.entries.last?.changes == nil || store.chat.entries.last?.status != .open {
                    chips
                }
            }
            .padding(16)
        }
        .defaultScrollAnchor(.bottom)
    }

    /// Vorschläge bleiben auch mitten im Chat da, weil sich der Bezug ändern kann.
    private var chips: some View {
        Flow(spacing: 6) {
            ForEach(focus.suggestions(library)) { item in
                Button { use(item) } label: {
                    HStack(spacing: 6) { Icon(item.glyph, size: 14).foregroundStyle(.secondary); Text(item.title).font(.system(size: 12)) }
                        .padding(.horizontal, 10).frame(height: 28)
                }
                .buttonStyle(WashButtonStyle(radius: 14))
                .overlay(Capsule().strokeBorder(Theme.line))
            }
        }
        .padding(.top, 2)
    }
}

/// Bricht Elemente in Zeilen um.
struct Flow: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, arrange(subviews, width: bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: .init(frame.size))
        }
    }
    private func arrange(_ subviews: Subviews, width: CGFloat) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        return subviews.map { view in
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += row + spacing; row = 0 }
            defer { x += size.width + spacing; row = max(row, size.height) }
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
    }
}

struct Markdown: View {
    let text: String
    var body: some View {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        let lines = text.replacingOccurrences(of: #"(?m)^[-*] "#, with: "•  ", options: .regularExpression)
        Text((try? AttributedString(markdown: lines, options: options)) ?? AttributedString(lines))
            .font(.system(size: 13)).lineSpacing(3).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct EntryView: View {
    @Environment(Library.self) private var library
    let entry: AgentEntry
    let last: Bool
    @State private var hover = false

    var body: some View {
        switch entry.role {
        case .user:
            VStack(alignment: .trailing, spacing: 6) {
                if !entry.files.isEmpty { Text(entry.files.joined(separator: ", ")).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2) }
                Text(entry.text).font(.system(size: 13)).lineSpacing(2).textSelection(.enabled)
                    .padding(.horizontal, 13).padding(.vertical, 9).background(.primary.opacity(0.07), in: .rect(cornerRadius: 14))
            }
            .padding(.leading, 36).frame(maxWidth: .infinity, alignment: .trailing)
        case .failure:
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) { Icon(.warning, size: 16).foregroundStyle(Theme.warning); Text(entry.text).font(.system(size: 13)).textSelection(.enabled) }
                if last { Button("Wiederholen") { Task { await library.agent.retry(library: library) } }.buttonStyle(QuietButtonStyle()) }
            }
        case .agent:
            VStack(alignment: .leading, spacing: 12) {
                if !entry.text.isEmpty { Markdown(text: entry.text) }
                if let changes = entry.changes { ChangesView(entry: entry, changes: changes) }
                HStack(spacing: 2) {
                    // Das Anbieter-Symbol bleibt immer stehen, die Aktionen kommen beim Hover dazu.
                    if let provider = Provider.all.first(where: { $0.id == entry.provider }) {
                        Icon(provider.glyph, size: 14).foregroundStyle(.secondary).frame(width: 28, height: 30).tip("\(provider.name), \(entry.model)")
                    }
                    Group {
                        IconButton(.copy, "Kopieren", size: 15) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(entry.text, forType: .string) }
                        if last { IconButton(.retry, "Wiederholen", size: 15) { Task { await library.agent.retry(library: library) } } }
                        if entry.tokens > 0 { Text("\(entry.tokens.formatted()) Tokens").font(.system(size: 11.5)).foregroundStyle(.tertiary).padding(.leading, 4).tip("\(library.agent.chat.tokens.formatted()) Tokens in diesem Chat") }
                    }
                    .opacity(hover || last ? 1 : 0)
                    Spacer()
                }
                .padding(.leading, -7).padding(.top, -6)
            }
            .contentShape(.rect).onHover { hover = $0 }
        }
    }
}

// MARK: Vorschlag

private struct ChangesView: View {
    @Environment(Library.self) private var library
    let entry: AgentEntry
    let changes: Changeset
    private var store: AgentStore { library.agent }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Panel {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(groups.enumerated()), id: \.offset) { i, group in
                        if i > 0 { Hairline() }
                        HStack(spacing: 8) {
                            Icon(group.glyph, size: 15).foregroundStyle(.secondary)
                            Text(group.title).font(.system(size: 12.5, weight: .medium)).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8).frame(minHeight: 34)
                        ForEach(group.rows) { row in
                            Hairline().padding(.leading, 12)
                            ChangeRow(row: row, accepted: !entry.rejected.contains(row.id), open: entry.status == .open) { store.toggle(row.id, in: entry.id) }
                        }
                    }
                }
            }
            switch entry.status {
            case .open:
                let n = changes.count - entry.rejected.count
                HStack(spacing: 8) {
                    Button(n == changes.count ? "Übernehmen" : "\(n) übernehmen") { store.apply(entry.id, library: library) }.buttonStyle(PrimaryButtonStyle()).disabled(n == 0)
                    Button("Verwerfen") { store.discard(entry.id) }.buttonStyle(QuietButtonStyle())
                }
            case .applied:
                HStack(spacing: 8) {
                    HStack(spacing: 6) { Icon(.check, size: 15); Text("Übernommen") }.font(.system(size: 12.5)).foregroundStyle(.secondary)
                    if !entry.previous.isEmpty { Button("Zurücksetzen") { store.revert(entry.id, library: library) }.buttonStyle(QuietButtonStyle()) }
                }
            case .discarded: Text("Verworfen").font(.system(size: 12.5)).foregroundStyle(.secondary)
            }
        }
    }

    struct Batch { let glyph: Glyph, title: String; var rows: [Row] }
    struct Row: Identifiable { let id: String; var old: [String] = []; var new: [String] = []; var value: (old: String, new: String)?; var card: (type: String, fields: [String], tags: [String])? }

    private var groups: [Batch] {
        var result: [Batch] = []
        func name(_ path: String) -> String { path.replacingOccurrences(of: "::", with: " / ") }
        func add(_ glyph: Glyph, _ title: String, _ row: Row) {
            if let i = result.firstIndex(where: { $0.title == title }) { result[i].rows.append(row) } else { result.append(.init(glyph: glyph, title: title, rows: [row])) }
        }
        for (i, item) in changes.create.enumerated() {
            add(.add, "Neu in \(name(item.deck))", .init(id: "c\(i)", new: item.fields.map(\.plain.readableMath).filter { !$0.isEmpty }, card: (item.notetype, item.fields, item.tags)))
        }
        for (i, item) in changes.update.enumerated() {
            let old = Int64(item.note_id).flatMap { library.note($0) }
            var row = Row(id: "u\(i)")
            // Nach dem Übernehmen ist die alte Fassung nicht mehr da, dann steht nur die neue.
            for (j, new) in item.fields.enumerated() where entry.status != .open || old?.fields[safe: j] != new {
                if entry.status == .open, let before = old?.fields[safe: j]?.plain, !before.isEmpty, before != new.plain { row.old.append(before.readableMath) }
                if !new.plain.isEmpty { row.new.append(new.plain.readableMath) }
            }
            if let old, entry.status == .open, Set(old.tags) != Set(item.tags) { row.new.append("Tags: " + item.tags.joined(separator: ", ")) }
            row.card = (old.flatMap { note in library.noteTypes.first { $0.id == note.notetypeID }?.name } ?? "", item.fields, item.tags)
            add(.edit, "Geändert", row)
        }
        for (i, item) in changes.move.enumerated() { add(.move, "Nach \(name(item.deck))", .init(id: "m\(i)", new: [title(item.note_id)])) }
        for (i, item) in changes.delete.enumerated() { add(.delete, "Löschen", .init(id: "d\(i)", old: [title(item)])) }
        for (i, item) in changes.settings.enumerated() {
            let setting = Setting(rawValue: item.key)
            let old = entry.previous.first { $0.key == item.key && $0.deck == item.deck }?.value
                ?? (entry.status == .open ? (try? store.resolve(item, library: library)).map { library.value(of: $0.0, deck: $0.1) } : nil)
            let where_ = item.deck.isEmpty ? "" : scope(item.deck)
            add(.settings, "Einstellungen\(where_)", .init(id: "s\(i)", new: [setting?.name ?? item.key], value: (old.map { setting?.display($0) ?? $0 } ?? "", setting?.display(item.value) ?? item.value)))
        }
        return result
    }
    /// Ein Profil kann mehrere Stapel betreffen, das gehört vor die Freigabe.
    private func scope(_ path: String) -> String {
        guard let deck = library.flatDecks.first(where: { $0.path == path }), let preset = library.preset(for: deck.id) else { return "" }
        return preset.uses > 1 ? " für \(preset.uses) Stapel mit Profil \(preset.config.name)" : " für \(deck.name)"
    }
    private func title(_ id: String) -> String { Int64(id).flatMap { library.note($0) }.map(CardText.title) ?? "Karte" }
}

private struct ChangeRow: View {
    @Environment(Library.self) private var library
    let row: ChangesView.Row
    let accepted: Bool
    let open: Bool
    let toggle: () -> Void
    @State private var hover = false
    @State private var preview = false

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            if open { Icon(accepted ? .done : .empty, size: 16).foregroundStyle(accepted ? .primary : .tertiary).padding(.top, 1) }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(row.old.enumerated()), id: \.offset) { Text($1).strikethrough().foregroundStyle(.secondary).lineLimit(4) }
                ForEach(Array(row.new.enumerated()), id: \.offset) { i, text in
                    Text(text).foregroundStyle(i == 0 ? .primary : .secondary).lineLimit(8)
                }
            }
            .font(.system(size: 12.5)).lineSpacing(1.5).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if let value = row.value {
                HStack(spacing: 7) {
                    if !value.old.isEmpty, value.old != value.new { Text(value.old).strikethrough().foregroundStyle(.secondary) }
                    Text(value.new).fontWeight(.medium)
                }
                .font(.system(size: 12.5)).fixedSize()
            }
        }
        .padding(.leading, 12).padding(.trailing, row.card == nil ? 12 : 36).padding(.vertical, 9)
        .background(Theme.wash(hover: hover && open))
        .opacity(accepted ? 1 : 0.45)
        .contentShape(.rect)
        .onTapGesture { if open { toggle() } }
        .overlay(alignment: .topTrailing) {
            if let card = row.card, hover || preview {
                IconButton(.eye, "Als Karte ansehen", size: 15) { preview = true }.padding(3)
                    .popover(isPresented: $preview, arrowEdge: .leading) { ProposalPreview(card: card).environment(library).environment(\.inSheet, true) }
            }
        }
        .onHover { hover = $0 }
        .accessibilityElement(children: .combine).accessibilityAddTraits(open ? (accepted ? [.isButton, .isSelected] : .isButton) : [])
        .accessibilityAction { if open { toggle() } }
    }
}

private struct ProposalPreview: View {
    @Environment(Library.self) private var library
    let card: (type: String, fields: [String], tags: [String])
    var body: some View {
        let type = library.noteTypes.first { $0.name == card.type }.flatMap { library.noteType($0.id) }
        NotePreview(type: type, fields: card.fields, tags: card.tags).frame(width: 440, height: 360)
    }
}

// MARK: Eingabe

private struct Composer: View {
    @Environment(Library.self) private var library
    let focus: AgentFocus
    @FocusState private var focused: Bool
    @State private var dropping = false
    private var store: AgentStore { library.agent }

    var body: some View {
        @Bindable var store = store
        let ready = !store.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !store.available.isEmpty
        VStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 8) {
                if !store.files.isEmpty {
                    Flow(spacing: 6) {
                        ForEach(store.files) { file in
                            Button { store.files.removeAll { $0.id == file.id } } label: {
                                HStack(spacing: 5) { Icon(file.image == nil ? .file : .picture, size: 14); Text(file.name).lineLimit(1).frame(maxWidth: 180); Icon(.close, size: 12) }
                                    .font(.system(size: 12)).padding(.horizontal, 8).frame(height: 26)
                            }
                            .buttonStyle(WashButtonStyle(selected: true)).accessibilityLabel("\(file.name) entfernen")
                        }
                    }
                }
                TextField("Auftrag", text: $store.draft, axis: .vertical)
                    .textFieldStyle(.plain).font(.system(size: 13.5)).lineLimit(1...8).focused($focused)
                    .padding(.horizontal, 4).padding(.top, 3)
                    .onSubmit(send)
                    .onKeyPress(.return, phases: .down) { press in
                        guard press.modifiers.contains(.shift) else { return .ignored }
                        store.draft += "\n"; return .handled
                    }
                    .onExitCommand { focused = false }
                HStack(spacing: 2) {
                    IconButton(.attach, "Datei anhängen", size: 16) { pick() }.padding(.leading, -5)
                    scope
                    Spacer(minLength: 4)
                    Button { store.running ? store.stop() : send() } label: {
                        Icon(store.running ? .stop : .send, size: store.running ? 13 : 16, filled: store.running).foregroundStyle(Theme.surface)
                            .frame(width: 28, height: 28).background(.primary.opacity(store.running || ready ? 0.92 : 0.2), in: .circle)
                    }
                    .buttonStyle(.plain).disabled(!store.running && !ready)
                    .accessibilityLabel(store.running ? "Stoppen" : "Senden").tip(store.running ? "Stoppen" : "Senden", store.running ? "⌘." : "⏎")
                    .keyboardShortcut(store.running ? KeyboardShortcut(".") : nil)
                }
            }
            .padding(10)
            .background(Theme.surface, in: .rect(cornerRadius: Theme.large))
            .overlay(RoundedRectangle(cornerRadius: Theme.large).strokeBorder(dropping ? Color.primary.opacity(0.5) : focused ? Color.primary.opacity(0.2) : Theme.line))
            .onTapGesture { focused = true }
            .dropDestination(for: URL.self) { urls, _ in urls.forEach(attach); return true } isTargeted: { dropping = $0 }
            modelRow
        }
        .padding(.horizontal, 12).padding(.bottom, 8)
        .onChange(of: focused) { library.typing = focused }
        .onChange(of: library.composing) { focused = true }
        .onAppear { if library.session == nil { focused = true } }
        .onDisappear { library.typing = false }
    }

    private var scope: some View {
        MenuButton {
            let automatic = library.agentFocus
            MenuEntry.item(automatic.title(library), checked: store.chosen == nil, glyph: automatic.glyph) { store.chosen = nil }
            MenuEntry.divider
            if automatic != .all { MenuEntry.item("Alle Stapel", checked: store.chosen == .all, glyph: .cards) { store.chosen = .all } }
            MenuEntry.menu("Stapel", glyph: .deck) {
                for deck in library.flatDecks where !deck.filtered {
                    MenuEntry.item(deck.path.replacingOccurrences(of: "::", with: " / "), checked: store.chosen == .deck(deck.id)) { store.chosen = .deck(deck.id) }
                }
            }
            if automatic != .settings { MenuEntry.item("Einstellungen", checked: store.chosen == .settings, glyph: .settings) { store.chosen = .settings } }
        } label: {
            HStack(spacing: 6) { Icon(focus.glyph, size: 15).foregroundStyle(.secondary); Text(focus.title(library)).font(.system(size: 12.5)).lineLimit(1) }
                .padding(.horizontal, 8).frame(height: 28)
        }
        .tip("Darauf bezieht sich der Agent")
    }

    private var modelRow: some View {
        let provider = store.provider
        return HStack(spacing: 2) {
            Spacer()
            MenuButton {
                for option in store.available {
                    MenuEntry.header(option.name)
                    for model in option.models {
                        MenuEntry.item(model.name, checked: provider.id == option.id && store.model(for: option).id == model.id, glyph: option.glyph) { store.provider = option; store.set(model, for: option) }
                    }
                }
                MenuEntry.divider
                MenuEntry.item("Anbieter einrichten") { library.settingsPage = .agent; library.go(.settings) }
            } label: { label(store.model(for: provider).name, strong: true, glyph: provider.glyph) }.tip("Modell")
            MenuButton {
                for effort in provider.efforts { MenuEntry.item(effort.name, checked: store.effort == effort) { store.effort = effort } }
            } label: { label(store.effort.name, strong: false) }.tip("Denkaufwand")
        }
        .disabled(store.running)
    }
    private func label(_ text: String, strong: Bool, glyph: Glyph? = nil) -> some View {
        HStack(spacing: 6) { if let glyph { Icon(glyph, size: 14) }; Text(text).font(.system(size: 12)) }.foregroundStyle(strong ? .primary : .secondary).padding(.horizontal, 7).frame(height: 24)
    }

    private func send() {
        let text = store.draft
        guard !store.running, !store.available.isEmpty else { return }
        Task { await store.send(text, library: library) }
    }
    private func pick() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image, .pdf, .plainText, .commaSeparatedText, .html] + ["md", "tex"].compactMap { UTType(filenameExtension: $0) }
        if panel.runModal() == .OK { panel.urls.forEach(attach) }
    }
    private func attach(_ url: URL) {
        do {
            let file = try Attachment(url)
            if file.image != nil, !store.provider.images { throw AgentError.failed("\(store.provider.name) kann keine Bilder lesen") }
            store.files.append(file)
        } catch { library.errorMessage = error.localizedDescription }
    }
}
