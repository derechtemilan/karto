import SwiftUI
import UniformTypeIdentifiers

/// Rechte Spalte. Kommt überall dazu und kennt immer, was offen ist.
struct AgentPanel: View {
    @Environment(Library.self) private var library
    @State private var atEnd = true
    // Auf „Heute“ gibt es keinen ausgewählten Stapel. Den geöffneten Chat deshalb
    // unabhängig von den noch offenen Vorschlägen halten.
    @State private var activePipDeck: Int64?
    private var reviewing: Bool { activePipDeck != nil }
    private var deck: Int64? { library.pipDeck(focus) }
    private var pipEntry: Int64? {
        if let deck { return library.pip.chatAgent(deck) }
        let state = library.pip.state
        if let next = state.proposals.first?.deck ?? library.currentDeckID { return library.pip.chatAgent(next) }
        if let recent = state.lastConversation, library.flatDecks.contains(where: { $0.id == recent }) { return library.pip.chatAgent(recent) }
        return library.flatDecks.first { state.threads?[$0.id]?.isEmpty == false || state.rules[$0.id]?.enabled == true }.map { library.pip.chatAgent($0.id) }
    }
    private func openPip() {
        guard let id = pipEntry else { return }
        if library.pip.rule(id).value.enabled || !library.pipProposals(for: id).isEmpty || !library.pip.lines(id).isEmpty {
            activePipDeck = id
        } else { library.sheet = .pip(id) }
    }
    private var store: AgentStore { library.agent }
    private var focus: AgentFocus { store.chosen ?? library.agentFocus }

    var body: some View {
        VStack(spacing: 0) {
            if !reviewing { header }
            if let activePipDeck {
                PipReview(deck: activePipDeck, headerHeight: PipHeading.height).id(activePipDeck)
                PipComposer(deck: activePipDeck).id(activePipDeck)
            } else if store.chat.entries.isEmpty { start } else {
                conversation
                PipRow(deck: deck, review: openPip).padding(.horizontal, 12)
            }
            if !reviewing { Composer(focus: focus) }
        }
        .background(Theme.side)
        .overlay(alignment: .top) { if reviewing { header } }
        .environment(\.openURL, OpenURLAction { url in
            guard url.scheme == "karto-ablage" else { return .systemAction }
            if let spot = ShelfSource.spot(url, library.shelf) { library.sheet = .shelf(file: spot.file.nr, page: spot.page) }
            return .handled
        })
        .onChange(of: library.agentFocus) { store.chosen = nil }
        .onChange(of: deck) {
            guard activePipDeck != nil, activePipDeck != pipEntry else { return }
            if let id = pipEntry, deck != nil, library.pip.rule(id).value.enabled {
                activePipDeck = id
            } else { activePipDeck = nil }
        }
        .onChange(of: library.pip.requestedChat, initial: true) {
            guard let id = library.pip.requestedChat else { return }
            activePipDeck = id
            library.pip.requestedChat = nil
        }
        .onChange(of: store.chat.id) { activePipDeck = nil }
        // Auch bei bereits sichtbarer Seitenleiste gehört ein vorbereiteter Auftrag zum normalen Agenten.
        .onChange(of: library.composing) { activePipDeck = nil }

        .task { if store.status.isEmpty { await store.check() } }
    }

    private var header: some View {
        HStack(spacing: 2) {
            if reviewing { IconButton(.back, L("Zurück")) { activePipDeck = nil } }
            if !reviewing { Text(store.chat.title.isEmpty ? L("Agent") : store.chat.title).font(.system(size: 14, weight: .medium)).lineLimit(1).padding(.leading, 8) }
            Spacer(minLength: 8)
            if !reviewing, pipEntry != nil {
                Button(action: openPip) { PipImage(size: 24).frame(width: 30, height: 30) }
                .buttonStyle(WashButtonStyle()).accessibilityLabel("Pip").tip("Pip")
            }
            if !reviewing {
                if !store.chats.isEmpty {
                    IconMenu(.history, L("Verlauf")) {
                        for chat in store.chats { MenuEntry.item(chat.title, checked: chat.id == store.chat.id) { store.open(chat.id) } }
                        if store.chats.contains(where: { $0.id == store.chat.id }) {
                            MenuEntry.divider
                            MenuEntry.item(L("Diesen Chat löschen"), keys: "⌫", destructive: true) { store.delete(store.chat.id) }
                        }
                    }
                    .disabled(store.running)
                }
                IconButton(.add, L("Neuer Chat"), keys: "⇧⌘J") { store.newChat() }.disabled(store.running || store.chat.entries.isEmpty)
            }
            IconButton(.panel, L("Agent ausblenden"), keys: "⌘J", size: 18) { library.showAgent = false }
        }
        .padding(.horizontal, 12).frame(height: Theme.bar)
        .frame(height: reviewing ? PipHeading.height : Theme.bar, alignment: .top)
        .overlay {
            if let pipDeck = activePipDeck {
                PipHeading(working: library.pip.running.map { library.pipScope(pipDeck, includes: $0.file.deck) } ?? false) { library.sheet = .pip(pipDeck) }
            }
        }
        .background { WindowDrag() }
        .background { if !reviewing { Theme.side } }
        .overlay(alignment: .bottom) { if !reviewing { Hairline() } }
        .zIndex(1)
    }

    // MARK: Start

    private var start: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            PipRow(deck: deck, review: openPip).padding(.horizontal, 12)
            if store.available.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text(store.checking ? "Anbieter werden geprüft" : "Kein Anbieter bereit").font(.system(size: 14, weight: .medium))
                    if !store.checking { Button("Anbieter einrichten") { library.settingsPage = .agent; library.go(.settings) }.buttonStyle(QuietButtonStyle()) }
                }
                .padding(.horizontal, 22)
            } else {
                VStack(spacing: 1) {
                    ForEach(focus.suggestions(library)) { item in
                        Button { use(item) } label: {
                            HStack(spacing: 11) { Icon(item.glyph, size: 18).foregroundStyle(.secondary); Text(item.title).font(.system(size: 14)); Spacer(minLength: 0) }
                                .padding(.horizontal, 11).frame(height: 38)
                        }
                        .buttonStyle(WashButtonStyle(radius: 10))
                    }
                }
                .padding(.horizontal, 12)
            }
        }
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
    private func use(_ item: Suggestion) {
        if item.sends { Task { await store.send(item.prompt, library: library) } } else { store.draft = item.prompt; library.composing += 1 }
    }

    // MARK: Unterhaltung

    private var conversation: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    ForEach(store.chat.entries) { EntryView(entry: $0, last: $0.id == store.chat.entries.last?.id) }
                    if store.running { live }
                    Color.clear.frame(height: 1).id("ende")
                }
                .padding(.horizontal, 22).padding(.top, 22).padding(.bottom, 6)
            }
            .defaultScrollAnchor(.bottom)
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.containerSize.height >= $0.contentSize.height - 60 } action: { atEnd = $1 }
            .overlay(alignment: .bottom) {
                if !atEnd {
                    Button { withAnimation(.snappy) { scroll.scrollTo("ende", anchor: .bottom) } } label: { Icon(.jump, size: 17).frame(width: 34, height: 34).background(Theme.menu, in: .circle).overlay(Circle().strokeBorder(.primary.opacity(0.1))) }
                        .buttonStyle(.plain).shadow(color: .black.opacity(0.2), radius: 8, y: 3).padding(.bottom, 10).accessibilityLabel("Zum Ende").tip("Zum Ende")
                }
            }
        }
    }
    private var live: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !store.live.isEmpty { Markdown(text: ShelfSource.linked(store.live, library.shelf)) }
            HStack(spacing: 9) {
                ProviderLogo(provider: store.provider, size: 16).symbolPulse()
                Text(store.liveChanges > 0 ? "\(store.liveChanges) \(store.liveChanges == 1 ? L("Änderung") : L("Änderungen"))" : store.live.isEmpty ? "Denkt nach" : "Schreibt").font(.system(size: 13.5)).foregroundStyle(.secondary).contentTransition(.numericText())
            }
        }
    }
}

private struct Pulse: ViewModifier {
    @State private var on = false
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View { content.opacity(on ? 0.35 : 1).onAppear { if !still { withAnimation(.easeInOut(duration: 0.8).repeatForever()) { on = true } } } }
}
private extension View { func symbolPulse() -> some View { modifier(Pulse()) } }

/// Bricht Elemente in Zeilen um.
struct Flow: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, arrange(subviews, width: bounds.width)) { view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: .init(frame.size)) }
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

private struct EntryView: View {
    @Environment(Library.self) private var library
    let entry: AgentEntry
    let last: Bool
    @State private var hover = false

    var body: some View {
        switch entry.role {
        case .user:
            VStack(alignment: .trailing, spacing: 6) {
                if !entry.files.isEmpty { Text(entry.files.joined(separator: ", ")).font(.system(size: 12.5)).foregroundStyle(.secondary).lineLimit(2) }
                Text(entry.text).font(.system(size: 14.5)).lineSpacing(3).textSelection(.enabled).padding(.horizontal, 16).padding(.vertical, 11).background(.primary.opacity(0.075), in: .rect(cornerRadius: 18))
            }
            .padding(.leading, 40).frame(maxWidth: .infinity, alignment: .trailing)
        case .failure:
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 9) { Icon(.warning).foregroundStyle(Theme.warning); Text(entry.text).font(.system(size: 14.5)).lineSpacing(3).textSelection(.enabled) }
                if last { Button("Noch einmal") { Task { await library.agent.retry(library: library) } }.buttonStyle(QuietButtonStyle()) }
            }
        case .agent:
            VStack(alignment: .leading, spacing: 14) {
                if !entry.text.isEmpty { Markdown(text: ShelfSource.linked(entry.text, library.shelf)) }
                if let filled = entry.filled {
                    HStack(spacing: 10) {
                        if filled.undone { Text("Zurückgenommen") } else {
                            HStack(spacing: 6) { Icon(.check, size: 16).foregroundStyle(Theme.due); Text("In die Karte eingetragen") }
                            Button("Rückgängig") { library.agent.unfill(entry.id, library: library) }.buttonStyle(QuietButtonStyle())
                        }
                    }.font(.system(size: 13.5)).foregroundStyle(.secondary)
                }
                if let changes = entry.changes { ChangesView(entry: entry, changes: changes) }
                // Nur das Logo bleibt stehen, alles andere kommt beim Hover.
                HStack(spacing: 0) {
                    if let provider = Provider.all.first(where: { $0.id == entry.provider }) { ProviderLogo(provider: provider, size: 15).frame(width: 24, height: 28).tip(L("\(entry.model), \(entry.tokens.formatted()) Tokens")) }
                    Group {
                        if let deck = entry.workspace, !entry.text.isEmpty, let connection = library.pip.connection(deck), connection.folder.writable {
                            let folder = connection.folder
                            IconButton(.exportFile, L("Im Ordner ablegen"), size: 15) {
                                library.question = .init(title: L("In „\(folder.url.lastPathComponent)“ ablegen"), placeholder: L("Dateiname"), text: L("Lernzettel")) { name in
                                    do {
                                        let target = try library.pip.export(ShelfSource.readable(entry.text, library.shelf), name: name, deck: connection.owner)
                                        library.toast = L("„\(target.lastPathComponent)“ abgelegt")
                                    } catch { library.errorMessage = error.localizedDescription }
                                }
                            }
                        }
                        IconButton(.copy, L("Kopieren"), size: 15) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(ShelfSource.readable(entry.text, library.shelf), forType: .string); library.toast = L("Kopiert") }
                        if last { IconButton(.retry, L("Noch einmal"), size: 15) { Task { await library.agent.retry(library: library) } } }
                    }
                    .opacity(hover ? 1 : 0)
                    Spacer()
                }
                .padding(.leading, -4).padding(.top, -8)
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
    @State private var expanded: Set<String> = []
    @State private var initialized = false
    private var store: AgentStore { library.agent }

    var body: some View {
        let batches = groups
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(batches.enumerated()), id: \.offset) { _, group in
                let expandable = group.rows.compactMap { $0.card != nil ? $0.id : nil }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(group.title).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        if expandable.count > 1 {
                            let openCount = expandable.filter { expanded.contains($0) }.count
                            let collapse = openCount == expandable.count || (openCount > 0 && expandable.count > 12)
                            if collapse || expandable.count <= 12 {
                                Button {
                                    withAnimation(.snappy(duration: 0.24, extraBounce: 0)) {
                                        if collapse { expanded.subtract(expandable) } else { expanded.formUnion(expandable) }
                                    }
                                } label: {
                                    Text(collapse ? L("Alle zuklappen") : L("Alle aufklappen"))
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 6).frame(height: 22)
                                }
                                .buttonStyle(WashButtonStyle(radius: 6))
                                .padding(.trailing, -6)
                            }
                        }
                    }
                    Panel(radius: 16) {
                        VStack(spacing: 0) {
                            ForEach(Array(group.rows.enumerated()), id: \.element.id) { i, row in
                                if i > 0 { Hairline() }
                                ChangeRow(
                                    row: row,
                                    accepted: !entry.rejected.contains(row.id),
                                    open: entry.status == .open,
                                    single: changes.count == 1,
                                    expanded: expanded.contains(row.id),
                                    toggleAccept: { store.toggle(row.id, in: entry.id) },
                                    toggleExpand: {
                                        withAnimation(.snappy(duration: 0.24, extraBounce: 0)) {
                                            if !expanded.insert(row.id).inserted { expanded.remove(row.id) }
                                        }
                                    }
                                )
                            }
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
                HStack(spacing: 10) {
                    HStack(spacing: 6) { Icon(.check, size: 16).foregroundStyle(Theme.due); Text("Übernommen") }.font(.system(size: 13.5)).foregroundStyle(.secondary)
                    if entry.before != nil { Button("Rückgängig") { store.restore(entry.id, library: library) }.buttonStyle(QuietButtonStyle()) }
                    if !entry.previous.isEmpty { Button("Zurücksetzen") { store.revert(entry.id, library: library) }.buttonStyle(QuietButtonStyle()) }
                }
            case .discarded: Text(entry.changes?.update.isEmpty == false && entry.before == nil ? "Nicht übernommen" : "Verworfen").font(.system(size: 13.5)).foregroundStyle(.secondary)
            }
        }
        .onAppear {
            guard !initialized else { return }
            initialized = true
            if changes.create.count + changes.update.count <= 2 {
                expanded = Set(batches.flatMap(\.rows).compactMap { $0.card != nil ? $0.id : nil })
            }
        }
    }

    struct Batch { let title: String; var rows: [Row] }
    struct Face { let type: String, fields: [String], tags: [String] }
    struct Row: Identifiable { let id: String; var title = ""; var detail = ""; var struck = false; var value: (old: String, new: String)?; var card: Face?; var old: Face? }

    private var groups: [Batch] {
        var result: [Batch] = []
        func name(_ path: String) -> String { path.replacingOccurrences(of: "::", with: " / ") }
        func add(_ title: String, _ row: Row) { if let i = result.firstIndex(where: { $0.title == title }) { result[i].rows.append(row) } else { result.append(.init(title: title, rows: [row])) } }
        func texts(_ fields: [String]) -> [String] { fields.map(CardText.summary).filter { !$0.isEmpty } }
        for (i, item) in changes.create.enumerated() {
            let lines = texts(item.fields)
            add(L("Neu in \(name(item.deck))"), .init(id: "c\(i)", title: lines.first ?? "", detail: lines.dropFirst().first ?? "", card: .init(type: item.notetype, fields: item.fields, tags: item.tags)))
        }
        for (i, item) in changes.update.enumerated() {
            let note = Int64(item.note_id).flatMap { library.note($0) }, lines = texts(item.fields)
            let type = note.flatMap { n in library.noteTypes.first { $0.id == n.typeID }?.name } ?? ""
            var row = Row(id: "u\(i)", title: lines.first ?? "", detail: lines.dropFirst().first ?? "", card: .init(type: type, fields: item.fields, tags: item.tags))
            if entry.status == .open, let note { row.old = .init(type: type, fields: note.fields, tags: note.tags) } else if let before = entry.before?.first(where: { String($0.id) == item.note_id }) { row.old = .init(type: type, fields: before.fields, tags: before.tags) }
            if let old = row.old, old.fields == item.fields { row.detail = L("Tags: ") + item.tags.joined(separator: ", ") }
            add(changes.update.count == 1 ? L("Geänderte Karte") : L("Geänderte Karten"), row)
        }
        for (i, item) in changes.move.enumerated() { add(L("Nach \(name(item.deck))"), .init(id: "m\(i)", title: title(item.note_id))) }
        for (i, item) in changes.delete.enumerated() { add(L("Wird gelöscht"), .init(id: "d\(i)", title: title(item), struck: true)) }
        for (i, item) in changes.settings.enumerated() {
            let setting = Setting(rawValue: item.key)
            let old = entry.previous.first { $0.key == item.key && $0.deck == item.deck }?.value ?? (entry.status == .open ? (try? store.resolve(item, library: library)).map { library.value(of: $0.0, deck: $0.1) } : nil)
            let new = setting?.normalize(item.value) ?? item.value
            add(L("Einstellungen\(item.deck.isEmpty ? "" : scope(item.deck))"), .init(id: "s\(i)", title: setting?.name ?? item.key, value: (old.map { setting?.display($0) ?? $0 } ?? "", setting?.display(new) ?? new)))
        }
        return result
    }
    /// Ein Profil kann mehrere Stapel betreffen, das gehört vor die Freigabe.
    private func scope(_ path: String) -> String {
        guard let deck = library.flatDecks.first(where: { $0.path == path }), let preset = library.preset(for: deck.id) else { return "" }
        return preset.uses > 1 ? L(" für \(preset.uses) Stapel mit Profil \(preset.config.name)") : L(" für \(deck.name)")
    }
    private func title(_ id: String) -> String { Int64(id).flatMap { library.note($0) }.map(CardText.title) ?? L("Karte") }
}

private struct ChangeRow: View {
    @Environment(Library.self) private var library
    let row: ChangesView.Row
    let accepted: Bool, open: Bool, single: Bool, expanded: Bool
    let toggleAccept: () -> Void
    let toggleExpand: () -> Void
    @State private var hover = false
    @State private var showsOld = false

    private var canExpand: Bool { row.card != nil }
    private var interactive: Bool { canExpand || (open && !single) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                if open, !single {
                    Button(action: toggleAccept) {
                        Icon(accepted ? .done : .empty, size: 17)
                            .foregroundStyle(accepted ? .primary : .tertiary)
                            .frame(width: 22, height: 22)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, -2).padding(.top, -2)
                    .accessibilityLabel(accepted ? "Nicht übernehmen" : "Übernehmen")
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.title)
                        .font(.system(size: 13.5, weight: .medium))
                        .strikethrough(row.struck)
                        .lineLimit(expanded ? 1 : 2)
                    if !row.detail.isEmpty, !expanded {
                        Text(row.detail)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 4)
                if let value = row.value {
                    HStack(spacing: 8) {
                        if !value.old.isEmpty, value.old != value.new { Text(value.old).strikethrough().foregroundStyle(.secondary) }
                        Text(value.new).fontWeight(.medium)
                    }.font(.system(size: 13.5)).fixedSize()
                }
                if canExpand {
                    Icon(.down, size: 15)
                        .foregroundStyle(hover || expanded ? .secondary : .tertiary)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                        .padding(.top, 1)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .background(Theme.wash(hover: hover && interactive))
            .contentShape(.rect)
            .onHover { hover = $0 }
            .onTapGesture {
                if canExpand { toggleExpand() } else if open, !single { toggleAccept() }
            }
            if expanded, let card = showsOld ? row.old : row.card, let rendered = render(card) {
                VStack(alignment: .leading, spacing: 8) {
                    if row.old != nil {
                        HStack {
                            Switcher(options: [(false, L("Neu")), (true, L("Vorher"))], selection: $showsOld)
                            Spacer()
                        }
                    }
                    CardSnippet(card: rendered)
                }
                .padding(.horizontal, 12).padding(.bottom, 12).padding(.top, 2)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .clipped()
        .opacity(accepted ? 1 : 0.45)
    }
    private func render(_ face: ChangesView.Face) -> RenderedCard? {
        guard let type = library.noteTypes.first(where: { $0.name == face.type }).flatMap({ library.noteType($0.id) }) else { return nil }
        let note = Note(typeID: type.id, tags: face.tags, fields: Array((face.fields + Array(repeating: "", count: type.fields.count)).prefix(type.fields.count)))
        return try? CardRenderer.render(note: note, ordinal: 0, type: type, library: library)
    }
}

// MARK: Eingabe

private struct Composer: View {
    @Environment(Library.self) private var library
    let focus: AgentFocus
    private var store: AgentStore { library.agent }

    var body: some View {
        @Bindable var store = store
        VStack(spacing: 6) {
            AgentInput(draft: $store.draft, files: $store.files, placeholder: L("Frag oder gib einen Auftrag"),
                       available: !store.available.isEmpty, running: store.running,
                       imageProvider: store.provider, stop: store.stop, submitText: send)
            modelRow
        }
        .padding(.horizontal, 14).padding(.bottom, 10).padding(.top, 4)
    }

    private var scope: some View {
        MenuButton(radius: 9) {
            let automatic = library.agentFocus
            MenuEntry.item(automatic.title(library), checked: store.chosen == nil) { store.chosen = nil }
            MenuEntry.divider
            if automatic != .all { MenuEntry.item(L("Alle Stapel"), checked: store.chosen == .all) { store.chosen = .all } }
            let chosen: Int64 = if case .deck(let id) = store.chosen { id } else { -1 }
            MenuEntry.item(L("Anderer Stapel"), checked: chosen > 0) { Menus.shared.chooseDeck(selected: chosen) { store.chosen = .deck($0) } }
            if automatic != .settings { MenuEntry.item(L("Einstellungen"), checked: store.chosen == .settings) { store.chosen = .settings } }
        } label: {
            HStack(spacing: 6) {
                Text(focus.title(library)).font(.system(size: 13)).lineLimit(1); Icon(.unfolded, size: 10)
            }
            .foregroundStyle(.secondary).padding(.horizontal, 8).frame(height: 28)
        }
        .tip(L("Darauf bezieht sich der Agent"))
    }

    private var modelRow: some View {
        let provider = store.provider, model = store.model(for: provider)
        return HStack(spacing: 2) {
            scope
            Spacer(minLength: 4)
            Button { store.popup = store.popup == .model ? nil : .model } label: {
                AgentModelLabel(provider: provider, model: model, effort: store.effort).fixedSize()
            }
            .buttonStyle(WashButtonStyle(selected: store.popup == .model, radius: 9)).disabled(store.running)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { store.popupAnchors[.model] = $0 }
            .tip(L("Modell und Denkaufwand"))
            AgentUsageButton(provider: provider, model: model)
        }
    }

    private func send() {
        let text = store.draft
        guard !store.running, !store.available.isEmpty else { return }
        if !store.available.contains(store.provider), let first = store.available.first { store.provider = first }
        Task { await store.send(text, library: library) }
    }
}

/// Identisches Eingabefeld für Agent und Pip, mit getrennten Entwürfen und Versandwegen.
struct AgentInput: View {
    @Environment(Library.self) private var library
    @Binding var draft: String
    @Binding var files: [Attachment]
    let placeholder: String
    let available: Bool
    var sendColor = Theme.send
    var running = false
    var imageProvider: Provider?
    var stop: (() -> Void)?
    let submitText: () -> Void
    @FocusState private var focused: Bool
    @State private var dropping = false
    @State private var width: CGFloat = 0
    @State private var dictation = Dictation()

    /// Platz für die Knöpfe rechts.
    private var tail: CGFloat { dictation.listening ? 130 : 68 }
    /// Passt der Text neben die Knöpfe, bleibt das Feld eine Zeile hoch. Sonst rückt er darüber.
    private var tall: Bool {
        !files.isEmpty || draft.contains("\n") || (draft as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 14)]).width > width - 36 - tail - 8
    }

    var body: some View {
        let ready = !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && available
        VStack(alignment: .leading, spacing: 8) {
            if !files.isEmpty {
                Flow(spacing: 6) {
                    ForEach(files) { file in
                        Button { files.removeAll { $0.id == file.id } } label: {
                            if let image = file.image.flatMap(NSImage.init(data:)) {
                                Image(nsImage: image).resizable().scaledToFill().frame(width: 84, height: 56).clipShape(.rect(cornerRadius: 9))
                                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.1)))
                                    .overlay(alignment: .topTrailing) { Icon(.close, size: 11).foregroundStyle(.white).frame(width: 18, height: 18).background(.black.opacity(0.55), in: .circle).padding(4) }
                            } else {
                                HStack(spacing: 6) { FileIcon(ext: (file.name as NSString).pathExtension, size: 17); Text(file.name).lineLimit(1).frame(maxWidth: 180); Icon(.close, size: 12) }.font(.system(size: 12.5)).padding(.horizontal, 9).frame(height: 28)
                            }
                        }
                        .buttonStyle(WashButtonStyle(selected: file.image == nil, radius: 9)).tip(file.name).accessibilityLabel("\(file.name) entfernen")
                    }
                }
            }
            ZStack(alignment: .bottom) {
                TextField(placeholder, text: $draft, axis: .vertical)
                    .textFieldStyle(.plain).font(.system(size: 14)).foregroundStyle(Theme.ink).lineLimit(1...10).focused($focused)
                    .onSubmit(send)
                    .onKeyPress(.return, phases: .down) { press in guard press.modifiers.contains(.shift) else { return .ignored }; draft += "\n"; return .handled }
                    .onExitCommand { if dictation.listening { dictation.finish() } else { focused = false } }
                    .padding(.leading, tall ? 7 : 36).padding(.trailing, tall ? 7 : tail).padding(.top, tall ? 5 : 0).padding(.bottom, tall ? 38 : 0).frame(minHeight: 30)
                HStack(spacing: 2) {
                    IconButton(.add, L("Datei anhängen")) { pick() }
                    Spacer(minLength: 4)
                    if dictation.listening { Waveform(levels: dictation.levels).padding(.trailing, 4) }
                    if !running {
                        IconButton(.mic, dictation.listening ? L("Fertig") : L("Diktieren"), keys: "⇧⌘D", filled: dictation.listening, selected: dictation.listening, action: dictate)
                            .keyboardShortcut("d", modifiers: [.command, .shift]).disabled(!available)
                    }
                    if running || ready { submit }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
        .padding(8)
        .background { RoundedRectangle(cornerRadius: 16).fill(Theme.field).shadow(color: Theme.fieldShadow, radius: 8, y: 2) }
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(dropping ? 0.4 : 0.09)))
        .onTapGesture { focused = true }
        .dropDestination(for: URL.self) { urls, _ in urls.forEach(attach); return true } isTargeted: { dropping = $0 }
        .onChange(of: focused) { library.typing = focused }
        .onChange(of: library.composing) { focused = true }
        .onAppear { if library.session == nil { focused = true } }
        .onChange(of: draft) { _, draft in dictation.edited(draft) }
        .onDisappear { library.typing = false; dictation.cancel() }
    }

    private var submit: some View {
        Button { if running { stop?() } else { send() } } label: {
            Icon(running ? .stop : .send, size: running ? 13 : 17, filled: running).foregroundStyle(running ? Theme.field : .white).frame(width: 30, height: 30).background(running ? Theme.ink : sendColor, in: .rect(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(running ? "Stoppen" : "Senden").tip(running ? "Stoppen" : "Senden", running ? "⌘." : "⏎")
        .keyboardShortcut(running ? KeyboardShortcut(".") : nil)
    }

    private func send() {
        guard !running, available, !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        dictation.cancel()
        submitText()
    }
    private func dictate() {
        if dictation.listening { return dictation.finish() }
        focused = true
        // Stapelnamen helfen beim Erkennen von Fachwörtern.
        dictation.start(draft, words: library.flatDecks.prefix(80).map(\.name)) { draft = $0 } failed: { library.errorMessage = $0 }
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
            if file.image != nil, let imageProvider, !imageProvider.images { throw AgentError.failed(L("\(imageProvider.name) kann hier keine Bilder lesen. Claude und Codex können es.")) }
            files.append(file)
        } catch { library.errorMessage = error.localizedDescription }
    }
}
