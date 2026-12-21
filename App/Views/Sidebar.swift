import SwiftUI

/// Linke Spalte. Wie ein Chatverlauf, nur mit den eigenen Stapeln.
struct Sidebar: View {
    @Environment(Library.self) private var library
    @AppStorage("openDecks") private var openIDs = ""
    @AppStorage("decksOpen") private var decksOpen = true
    @AppStorage("tagsOpen") private var tagsOpen = false
    @AppStorage("archiveOpen") private var archiveOpen = false

    private var open: Set<Int64> { Set(openIDs.split(separator: ",").compactMap { Int64($0) }) }
    private func set(_ id: Int64, open isOpen: Bool) {
        var ids = open
        if isOpen { ids.insert(id) } else { ids.remove(id) }
        openIDs = ids.sorted().map(String.init).joined(separator: ",")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                IconButton(.sidebar, L("Seitenleiste ausblenden"), keys: "⌃⌘S", size: 18) { library.sidebarOpen = false }
            }
            .padding(.horizontal, 12).frame(height: Theme.bar).background { WindowDrag() }

            switch library.route {
            case .settings where library.session == nil: settings
            case .options(let id) where library.session == nil: options(id)
            default: main
            }
        }
        // Reicht unter die Trennlinie am Rand.
        .background { SideBackground().overlay(Theme.sideShade).padding(.trailing, -1) }
        .onChange(of: library.route, initial: true) { reveal() }
        .background { if !library.marked.isEmpty, !library.keysBusy { Button("") { library.clearMarks() }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) } }
    }

    /// Klappt die Oberstapel auf, wenn ein Unterstapel von anderswo geöffnet wird.
    private func reveal() {
        if let id = library.currentDeckID { reveal(id) }
    }
    private func reveal(_ id: Int64) {
        guard let deck = library.deck(id) else { return }
        for parent in library.flatDecks where deck.path.hasPrefix(parent.path + "::") && !open.contains(parent.id) { set(parent.id, open: true) }
    }

    // MARK: Stapel

    @ViewBuilder private var main: some View {
        VStack(spacing: 2) {
            SideRow(glyph: .today, title: L("Heute"), keys: "⌘1", selected: shows(.today)) { library.go(.today) }
            SideRow(glyph: .cards, title: L("Alle Karten"), keys: "⌘2", selected: shows(.cards)) { library.go(.cards) }
            SideRow(glyph: .stats, title: L("Analyse"), keys: "⌘3", selected: shows(.stats)) { library.go(.stats) }
            SideRow(glyph: .add, title: L("Neue Karte"), keys: "⌘N", selected: shows(.compose)) { library.compose(in: library.currentDeckID) }.padding(.top, 10)
            SideRow(glyph: .search, title: L("Suchen"), keys: "⌘K") { library.showPalette = true }
            SideRow(glyph: .importFile, title: L("Importieren"), keys: "⇧⌘I", selected: shows(.anki)) { library.startImport() }
        }
        .padding(.horizontal, 8)

        ScrollViewReader { scroll in ScrollView {
            LazyVStack(spacing: 2) {
                SectionHead(title: Word.decks, open: $decksOpen) {
                    IconButton(.add, L("Neuer Stapel"), keys: "⇧⌘N", size: 15) { library.sheet = .newDeck(parent: nil) }
                }
                if decksOpen {
                    ForEach(visible) { deck in
                        if library.renaming == deck.id {
                            DeckNameField(deck: deck)
                        } else {
                            DeckRow(deck: deck, isOpen: open.contains(deck.id), selected: shown(deck), rows: { visible.map(\.id) },
                                    toggle: { set(deck.id, open: !open.contains(deck.id)) })
                        }
                    }
                }
                if !library.tags.isEmpty {
                    SectionHead(title: L("Tags"), open: $tagsOpen) { EmptyView() }
                    if tagsOpen {
                        ForEach(library.tags, id: \.self) { tag in
                            SideRow(glyph: .tag, title: tag.replacingOccurrences(of: "::", with: " / "), selected: shows(.tag(tag))) { library.go(.tag(tag)) }
                        }
                    }
                }
                if !library.archive.isEmpty {
                    SectionHead(title: L("Archiv"), open: $archiveOpen) { EmptyView() }
                    if archiveOpen { ForEach(library.archive) { ArchiveRow(deck: $0, selected: shown($0), rows: { library.archive.map(\.id) }) } }
                }
            }
            .padding(.horizontal, 8).padding(.bottom, 12)
        }
        .scrollIndicators(.never)
        .onChange(of: library.renaming, initial: true) { _, id in
            guard let id else { return }
            decksOpen = true; reveal(id)
            Task { scroll.scrollTo(id) }
        } }

        UpdateBanner().padding(.horizontal, 8).padding(.bottom, 8)
        Hairline(onSide: true)
        HStack(spacing: 4) {
            ProfileRow()
            if Account.shared.session == nil { Button("Anmelden") { library.sheet = .login }.buttonStyle(QuietButtonStyle()).fixedSize() }
        }
        .padding(8)
        .task { await Account.shared.check() }
    }

    /// Solange mehrere markiert sind, zeigt die Liste nur die Auswahl.
    private func shown(_ deck: Deck) -> Bool { library.marked.isEmpty ? library.currentDeckID == deck.id : library.marked.contains(deck.id) }
    private func shows(_ route: Route) -> Bool { library.session == nil && library.route == route }

    private var visible: [Deck] {
        let open = open
        func walk(_ decks: [Deck]) -> [Deck] { decks.flatMap { [$0] + (open.contains($0.id) ? walk($0.children ?? []) : []) } }
        return walk(library.decks)
    }

    // MARK: Einstellungen

    private var settings: some View {
        VStack(spacing: 2) {
            SideRow(glyph: .back, title: L("Zurück"), keys: "Esc") { library.back() }.padding(.bottom, 10)
            ForEach(SettingsPage.allCases) { page in
                SideRow(glyph: page.glyph, title: page.name, selected: library.settingsPage == page) { library.settingsPage = page }
            }
            Spacer()
            VersionRow()
        }
        .padding(.horizontal, 8).padding(.bottom, 8)
    }
}

extension Sidebar {
    /// Sprungmarken der Stapeloptionen.
    fileprivate func options(_ id: Int64) -> some View {
        let fsrs = library.value(of: .fsrs) == "true"
        return VStack(spacing: 2) {
            SideRow(glyph: .back, title: L("Zurück"), keys: "Esc") { library.back() }.padding(.bottom, 10)
            ForEach(Setting.Section.allCases.filter { $0 != .general && !($0 == .advanced && fsrs) }) { section in
                SideRow(glyph: section.glyph, title: section.name) { library.optionsJump = section }
            }
            Spacer()
        }
        .padding(.horizontal, 8)
    }
}

/// Laufende Version, unten in den Einstellungen. Ein Klick sucht nach Updates oder zeigt das gefundene.
private struct VersionRow: View {
    private let updater = Updater.shared
    var body: some View {
        Button { updater.open() } label: {
            Text("Version \(Updater.current)").font(.system(size: 12)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).frame(height: 28).contentShape(.rect)
        }
        .buttonStyle(WashButtonStyle(radius: 8, onSide: true)).disabled(updater.phase == .checking).tip(updater.title)
    }
}

/// Profil unten links. Öffnet ein Menü mit allem, was die App betrifft.
private struct ProfileRow: View {
    @Environment(Library.self) private var library
    private let account = Account.shared
    private let updater = Updater.shared
    @AppStorage("profileName") private var name = ""
    @AppStorage("appearance") private var appearance = "system"
    var body: some View {
        MenuButton(radius: 10) {
            MenuEntry.item(L("Profil"), glyph: .user) { library.sheet = .profile }
            MenuEntry.item(L("Einstellungen"), keys: ",", opensPage: true, glyph: .settings) { library.go(.settings) }
            MenuEntry.menu(L("Darstellung"), glyph: .palette) {
                for (value, title) in [("system", L("System")), ("light", L("Hell")), ("dark", L("Dunkel"))] { MenuEntry.item(title, checked: appearance == value) { appearance = value } }
            }
            MenuEntry.divider
            MenuEntry.item(L("Anki übernehmen"), glyph: .importFile) { library.go(.anki) }
            MenuEntry.item(L("Jetzt sichern"), glyph: .storage) { do { try library.backup(); library.toast = L("Gesichert") } catch { library.errorMessage = error.localizedDescription } }
            MenuEntry.item(updater.title, enabled: updater.phase != .checking, glyph: .retry) { updater.open() }
            MenuEntry.divider
            if account.session == nil {
                MenuEntry.item(L("Anmelden"), glyph: .login) { library.sheet = .login }
            } else {
                MenuEntry.item(L("Abmelden"), glyph: .login) { Task { await account.signOut(); library.toast = L("Abgemeldet") } }
            }
        } label: {
            HStack(spacing: 10) {
                Avatar(size: 26)
                VStack(alignment: .leading, spacing: 0) {
                    Text(Profile.name(name)).font(.system(size: 14)).foregroundStyle(Theme.ink).lineLimit(1)
                    if let email = account.session?.user.email { Text(email).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
                }
                Spacer(minLength: 4)
                Icon(.unfolded, size: 11).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8).frame(height: 42)
        }
        .accessibilityLabel("Profil und Einstellungen")
    }
}

enum Profile {
    static func name(_ own: String) -> String { own.isEmpty ? NSFullUserName().components(separatedBy: " ").first ?? L("Profil") : own }
    static var picture: URL { Home.folder.appending(path: "profil.jpg") }
}

struct Avatar: View {
    var size: CGFloat = 26
    @AppStorage("profileName") private var name = ""
    @AppStorage("profilePicture") private var picture = 0
    var body: some View {
        Group {
            if picture > 0, let image = NSImage(contentsOf: Profile.picture) { Image(nsImage: image).resizable().scaledToFill() } else {
                Text(Profile.name(name).prefix(1).uppercased()).font(.system(size: size * 0.48, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: size, height: size).background(LinearGradient(colors: [Color(red: 0.27, green: 0.83, blue: 0.52), Color(red: 0.02, green: 0.56, blue: 0.63)], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        }
        .frame(width: size, height: size).clipShape(.circle).id(picture)
    }
}

struct ProfileSheet: View {
    @Environment(Library.self) private var library
    @Environment(\.closeSheet) private var close
    @AppStorage("profileName") private var name = ""
    @AppStorage("profilePicture") private var picture = 0
    @State private var text = ""
    var body: some View {
        SheetFrame(title: L("Profil"), width: 380) {
            VStack(spacing: 16) {
                Avatar(size: 72)
                HStack(spacing: 8) {
                    Button("Bild wählen") { choose() }.buttonStyle(QuietButtonStyle())
                    if picture > 0 { Button("Entfernen") { picture = 0 }.buttonStyle(QuietButtonStyle()) }
                }
                TextField("Name", text: $text).field()
            }
            .frame(maxWidth: .infinity).padding(.horizontal, 22)
        } footer: {
            Button("Abbrechen") { close() }.buttonStyle(QuietButtonStyle())
            Button("Sichern") { name = text.trimmingCharacters(in: .whitespaces); close() }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
        }
        .onAppear { text = Profile.name(name) }
    }
    private func choose() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            guard let data = try Attachment(url).image else { return }
            try data.write(to: Profile.picture); picture += 1
        } catch { library.errorMessage = error.localizedDescription }
    }
}

private struct SideRow: View {
    let glyph: Glyph
    let title: String
    var keys = ""
    var selected = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Icon(glyph, size: 18)
                Text(title).font(.system(size: 14)).lineLimit(1)
                Spacer(minLength: 4)
                if hover, !keys.isEmpty { Text(keys).font(.system(size: 12)).foregroundStyle(.tertiary) }
            }
            .foregroundStyle(Theme.ink).padding(.horizontal, 10).frame(height: 32)
        }
        .buttonStyle(WashButtonStyle(selected: selected, radius: 8, onSide: true))
        .onHover { hover = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct SectionHead<Action: View>: View {
    let title: String
    @Binding var open: Bool
    @ViewBuilder var action: Action
    @State private var hover = false
    var body: some View {
        HStack(spacing: 0) {
            Button { open.toggle() } label: {
                HStack(spacing: 6) {
                    Text(title).font(.system(size: 12))
                    Icon(.unfolded, size: 11).rotationEffect(.degrees(open ? 0 : -90))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.secondary).frame(height: 30).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityLabel(title).accessibilityValue(open ? "Aufgeklappt" : "Zugeklappt")
            action.opacity(hover ? 1 : 0)
        }
        .padding(.leading, 10).padding(.top, 20)
        .contentShape(.rect).onHover { hover = $0 }
    }
}

/// Die Zeile eines Stapels, während sein Name bearbeitet wird. Return oder ein Klick daneben sichert, Esc verwirft.
private struct DeckNameField: View {
    @Environment(Library.self) private var library
    let deck: Deck
    @State private var name: String
    @State private var frame = CGRect.zero
    @State private var monitor: Any?
    @FocusState private var focused: Bool

    init(deck: Deck) { self.deck = deck; _name = State(initialValue: deck.name) }

    var body: some View {
        TextField("Name", text: $name).textFieldStyle(.plain).font(.system(size: 14)).foregroundStyle(Theme.ink).focused($focused)
            .padding(.leading, 10 + CGFloat(deck.level - 1) * 14).padding(.trailing, 10).frame(height: 32)
            .background(Theme.sideWash(selected: true), in: .rect(cornerRadius: 8))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
            .onSubmit(save).onExitCommand(perform: stop)
            .onAppear {
                // Erst wenn das Menü zu ist, nimmt das Feld den Fokus an und markiert den Namen.
                Task { focused = true }
                monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
                    if let height = event.window?.contentView?.bounds.height, !frame.contains(CGPoint(x: event.locationInWindow.x, y: height - event.locationInWindow.y)) { save() }
                    return event
                }
            }
            .onDisappear { if let monitor { NSEvent.removeMonitor(monitor) }; stop() }
            .accessibilityLabel("Name von \(deck.name)")
    }
    private func save() { guard library.renaming == deck.id else { return }; stop(); library.renameDeck(deck.id, title: name) }
    private func stop() { if library.renaming == deck.id { library.renaming = nil } }
}

private struct DeckRow: View {
    @Environment(Library.self) private var library
    let deck: Deck
    let isOpen: Bool
    let selected: Bool
    /// Alle sichtbaren Zeilen, für die Auswahl mit der Umschalttaste.
    let rows: () -> [Int64]
    let toggle: () -> Void
    @State private var hover = false
    @State private var dropping = false

    private var hasChildren: Bool { deck.children != nil }
    /// Kapitel zusammen haben oft mehr Karten, als das Limit des Oberstapels zulässt.
    private var below: Int { (deck.children ?? []).reduce(0) { $0 + $1.ready } }
    private var limited: Bool { below > deck.ready }

    var body: some View {
        HStack(spacing: 2) {
            Text(deck.name).font(.system(size: 14)).foregroundStyle(Theme.ink).lineLimit(1)
            if hasChildren {
                Button(action: toggle) {
                    Icon(.folded, size: 10).foregroundStyle(.secondary).rotationEffect(.degrees(isOpen ? 90 : 0)).frame(width: 18, height: 24).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityLabel(isOpen ? "Zuklappen" : "Aufklappen")
            }
            Spacer(minLength: 4)
            ZStack(alignment: .trailing) {
                if deck.ready > 0 {
                    Text(deck.ready, format: .number).font(.system(size: 12).monospacedDigit()).foregroundStyle(.tertiary)
                        .opacity(hover ? 0 : 1).accessibilityLabel("\(deck.ready) bereit")
                }
                MenuButton { library.rowMenu(for: deck) } label: { Icon(.more, size: 16).frame(width: 26, height: 24) }
                    .opacity(hover ? 1 : 0).accessibilityLabel("Aktionen für \(deck.name)")
                    .padding(.trailing, -4)
            }
        }
        .padding(.leading, 10 + CGFloat(deck.level - 1) * 14).padding(.trailing, 10).frame(height: 32)
        .background(Theme.sideWash(hover: hover, selected: selected || dropping), in: .rect(cornerRadius: 8))
        .contentShape(.rect)
        .onHover { hover = $0 }
        .onTapGesture(perform: open)
        .marking(deck.id, rows)
        .cardMenu { library.rowMenu(for: deck) }
        // Eine markierte Zeile nimmt beim Ziehen die anderen mit.
        .draggable((library.marked.contains(deck.id) ? library.markedDecks.map(\.id) : [deck.id]).map(String.init).joined(separator: ","))
        .dropDestination(for: String.self) { items, _ in
            let decks = (items.first ?? "").split(separator: ",").compactMap { Int64($0) }.compactMap { library.deck($0) }
            guard !decks.isEmpty, decks.map(\.id) != [deck.id] else { return false }
            library.moveDecks(decks, under: deck.id); return true
        } isTargeted: { dropping = $0 }
        .tipIf(limited ? L("Das Tageslimit lässt heute \(deck.ready) von \(below) zu") : "")
        .focusable(interactions: .activate)
        .onKeyPress(keys: [.return, .space]) { _ in open(); return .handled }
        .accessibilityElement(children: .contain).accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityLabel(deck.name).accessibilityAction { open() }
    }

    /// Öffnet die Übersicht und klappt die Kapitel auf. Ein weiterer Klick klappt sie wieder zu.
    private func open() {
        library.markAnchor = deck.id
        if !library.marked.isEmpty { library.clearMarks(); library.markAnchor = deck.id } else if selected, library.session == nil, library.route == .deck(deck.id) { if hasChildren { toggle() }; return }
        library.open(deck); library.markAnchor = deck.id
        if hasChildren, !isOpen { toggle() }
    }
}

private struct ArchiveRow: View {
    @Environment(Library.self) private var library
    let deck: Deck
    let selected: Bool
    let rows: () -> [Int64]
    @State private var hover = false
    var body: some View {
        HStack(spacing: 2) {
            Text(deck.name).font(.system(size: 14)).foregroundStyle(hover || selected ? AnyShapeStyle(Theme.ink) : AnyShapeStyle(.secondary)).lineLimit(1)
            Spacer(minLength: 4)
            if hover { IconButton(.undo, L("Wiederherstellen"), size: 15) { library.unarchive(deck) }.padding(.trailing, -6) }
        }
        .padding(.horizontal, 10).frame(height: 32)
        .background(Theme.sideWash(hover: hover, selected: selected), in: .rect(cornerRadius: 8)).contentShape(.rect)
        .onHover { hover = $0 }
        .onTapGesture { library.open(deck); library.markAnchor = deck.id }
        .marking(deck.id, rows)
        .cardMenu { library.rowMenu(for: deck) }
        .accessibilityElement(children: .contain).accessibilityLabel(deck.name).accessibilityAddTraits(.isButton).accessibilityAction { library.open(deck) }
    }
}

private struct Marking: ViewModifier {
    @Environment(Library.self) private var library
    let id: Int64
    let rows: () -> [Int64]
    func body(content: Content) -> some View {
        content
            .highPriorityGesture(TapGesture().modifiers(.shift).onEnded { library.mark(to: id, in: rows()) })
            .highPriorityGesture(TapGesture().modifiers(.command).onEnded { library.toggleMark(id, in: rows()) })
    }
}
private extension View {
    /// Umschalttaste markiert bis hier, Befehlstaste einzeln.
    func marking(_ id: Int64, _ rows: @escaping () -> [Int64]) -> some View { modifier(Marking(id: id, rows: rows)) }
}

extension Library {
    /// Auf einer markierten Zeile gilt das Menü für alle markierten, sonst nur für diese eine.
    func rowMenu(for deck: Deck) -> [MenuEntry] {
        if marked.count > 1, marked.contains(deck.id) { return menuForMarked() }
        clearMarks()
        return menu(for: deck)
    }
    func menu(for deck: Deck) -> [MenuEntry] { isArchived(deck) ? archiveMenu(for: deck) : activeMenu(for: deck) }

    @MenuBuilder private func archiveMenu(for deck: Deck) -> [MenuEntry] {
        MenuEntry.item(L("Wiederherstellen"), keys: "W", glyph: .undo) { self.unarchive(deck) }
        MenuEntry.item(L("Karten verwalten"), keys: "K", glyph: .manage) { self.go(.manage(deck.id)) }
        MenuEntry.item(L("Exportieren"), keys: "E", glyph: .exportFile) { self.sheet = .export(deck: deck.id) }
        MenuEntry.divider
        deletion(of: deck)
    }
    private func deletion(of deck: Deck) -> MenuEntry {
        .item(L("Löschen"), keys: "⌫", destructive: true, glyph: .delete) {
            self.confirmation = .init(title: L("\(deck.name) löschen?"), detail: L("\(deck.total.asCards) werden mit gelöscht. Mit ⌘Z lässt sich das widerrufen."), button: L("Löschen")) { self.deleteDeck(deck.id) }
        }
    }

    @MenuBuilder private func activeMenu(for deck: Deck) -> [MenuEntry] {
        MenuEntry.item(L("Jetzt lernen"), keys: "L", enabled: deck.ready > 0, glyph: .play) { self.study(deck.id) }
        MenuEntry.item(L("Mehr lernen"), keys: "M", enabled: deck.total > 0, glyph: .flash) { self.sheet = .customStudy(deck.id) }
        MenuEntry.item(L("Karten verwalten"), keys: "K", glyph: .manage) { self.go(.manage(deck.id)) }
        MenuEntry.divider
        if deck.filtered {
            MenuEntry.item(L("Neu aufbauen"), glyph: .retry) { self.change { try $0.refill(deck.id) } }
            MenuEntry.item(L("Leeren"), glyph: .broom) { self.change { try $0.empty(deck.id) } }
        } else {
            MenuEntry.item(L("Neue Karte"), keys: "N", glyph: .add) { self.compose(in: deck.id) }
            MenuEntry.item(L("Neuer Unterstapel"), keys: "U", glyph: .newDeck) { self.sheet = .newDeck(parent: deck.id) }
            MenuEntry.item(L("Prüfung"), keys: "P", enabled: deck.total > 0, glyph: .calendar) { self.sheet = .exam(self.examCovering(deck)?.deck ?? deck.id) }
            MenuEntry.item(L("Stapeloptionen"), keys: "O", glyph: .settings) { self.go(.options(deck.id)) }
            let agent = pip.chatAgent(deck.id)
            MenuEntry.item(pip.rule(agent).value.settingsTitle, glyph: .chat) { self.sheet = .pip(agent) }
        }
        MenuEntry.divider
        MenuEntry.item(L("Umbenennen"), keys: "R", glyph: .edit) { self.sidebarOpen = true; self.renaming = deck.id }
        if !deck.filtered { MenuEntry.item(L("Beschreibung"), keys: "B", glyph: .list) { self.sheet = .deckText(deck.id) } }
        if deck.level > 1 { MenuEntry.item(L("Auf oberste Ebene"), glyph: .up) { self.moveDeck(deck.id, under: 0) } }
        MenuEntry.item(L("Exportieren"), keys: "E", glyph: .exportFile) { self.sheet = .export(deck: deck.id) }
        MenuEntry.divider
        if !deck.filtered { MenuEntry.item(L("Archivieren"), keys: "A", glyph: .archive) { self.archive(deck) } }
        deletion(of: deck)
    }
}
