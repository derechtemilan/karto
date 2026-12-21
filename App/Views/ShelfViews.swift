import PDFKit
import SwiftUI

/// Unterlagen eines Stapels. Der Agent liest sie mit.
struct ShelfSection: View {
    @Environment(Library.self) private var library
    let deck: Deck
    @State private var dropping = false
    @State private var showsAll = false
    /// So viele Dateien stehen da, ohne dass man nach mehr fragt.
    static let short = 10

    var body: some View {
        // Eigene zuerst, dann die des Oberstapels, dann die aus den Kapiteln in deren Reihenfolge.
        let places = Dictionary(uniqueKeysWithValues: library.flatDecks.enumerated().map { ($1.id, $0) })
        let files = library.shelfFiles(for: deck.id, chapters: true).sorted { a, b in
            (a.deck == deck.id ? -1 : places[a.deck] ?? 0, a.nr) < (b.deck == deck.id ? -1 : places[b.deck] ?? 0, b.nr)
        }
        let shown = showsAll ? files : Array(files.prefix(Self.short))
        let reading = library.shelf.reading.filter { $0.deck == deck.id || library.deck($0.deck)?.path.hasPrefix(deck.path + "::") == true }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Ablage").font(.system(size: 14, weight: .medium))
                if let folder = library.pip.connection(deck.id)?.folder {
                    HStack(spacing: 5) {
                        Image(systemName: "link").font(.system(size: 11, weight: .medium))
                        Text(folder.url.lastPathComponent).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                    }
                    .foregroundStyle(.secondary).layoutPriority(-1).help(folder.url.path(percentEncoded: false))
                }
                Spacer()
                if !files.isEmpty { IconButton(.makeCards, L("Karten aus allen Dokumenten erstellen")) { createFromAll() } }
                PipFolderButton(deck: deck.id)
                IconButton(.add, L("Datei ablegen")) { library.pickForShelf(deck: deck.id) }
            }
            if files.isEmpty, reading.isEmpty {
                Button { library.pickForShelf(deck: deck.id) } label: {
                    HStack(spacing: 10) { Icon(.file, size: 18); Text("Folien oder Skripte hierher ziehen").font(.system(size: 13.5)) }
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity).frame(height: 64)
                }
                .buttonStyle(WashButtonStyle(radius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(dropping ? 0.45 : 0.16), style: .init(lineWidth: 1, dash: [5, 4])).allowsHitTesting(false) }
            } else {
                Panel(radius: 14) {
                    VStack(spacing: 0) {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { i, file in
                            if i > 0 { Hairline() }
                            ShelfRow(file: file, origin: file.deck == deck.id ? nil : library.deck(file.deck)?.name)
                        }
                        if files.count > Self.short {
                            Hairline()
                            Button { showsAll.toggle() } label: {
                                HStack(spacing: 12) {
                                    Icon(.unfolded, size: 12).rotationEffect(.degrees(showsAll ? 180 : 0)).frame(width: 20)
                                    Text(showsAll ? "Weniger anzeigen" : "\(files.count - Self.short) weitere anzeigen").font(.system(size: 13.5))
                                    Spacer()
                                }
                                .foregroundStyle(.secondary).padding(.horizontal, 16).frame(height: 44)
                            }
                            .buttonStyle(WashButtonStyle(radius: 0))
                        }
                        ForEach(reading) { item in
                            if !files.isEmpty || item.id != reading.first?.id { Hairline() }
                            HStack(spacing: 12) {
                                ProgressView().controlSize(.small).frame(width: 20)
                                Text(item.name).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Text("Wird gelesen").foregroundStyle(.secondary)
                            }
                            .font(.system(size: 13.5)).padding(.horizontal, 16).frame(height: 44)
                        }
                    }
                }
                .overlay { if dropping { RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.45)).allowsHitTesting(false) } }
            }
        }
        .dropDestination(for: URL.self) { urls, _ in library.addToShelf(urls, deck: deck.id); return true } isTargeted: { dropping = $0 }
    }
    /// Füllt den Auftrag nur aus, damit man Anzahl und Schwerpunkt noch ändern kann.
    private func createFromAll() {
        library.agent.draft = L("Erstelle 20 Karten zu den wichtigsten Punkten aus allen Unterlagen") + (deck.children == nil ? "" : L(" und sortiere sie in die passenden Kapitel"))
        library.showAgent = true; library.composing += 1
    }
}

private struct ShelfRow: View {
    @Environment(Library.self) private var library
    let file: ShelfFile
    /// Oberstapel oder Kapitel, in dem die Datei liegt.
    let origin: String?
    var body: some View {
        Button { library.sheet = .shelf(file: file.nr, page: 1) } label: {
            HStack(spacing: 12) {
                FileIcon(ext: file.ext).frame(width: 20)
                Text(file.title).font(.system(size: 13.5)).lineLimit(1).truncationMode(.middle)
                if let origin { Text(origin).font(.system(size: 12.5)).foregroundStyle(.secondary).lineLimit(1) }
                Spacer(minLength: 8)
                Text(file.detail).font(.system(size: 12.5).monospacedDigit()).foregroundStyle(.secondary).fixedSize()
                Color.clear.frame(width: 30, height: 30)
            }
            .padding(.leading, 16).padding(.trailing, 8).frame(height: 44)
        }
        .buttonStyle(WashButtonStyle(radius: 0))
        .overlay(alignment: .trailing) { IconMenu(.more, L("Mehr")) { menu() }.padding(.trailing, 8) }
        .cardMenu { menu() }
    }
    @MenuBuilder private func menu() -> [MenuEntry] {
        MenuEntry.item(L("Karten daraus erstellen"), keys: "K", glyph: .makeCards) {
            library.agent.draft = L("Erstelle 10 Karten zu den wichtigsten Punkten aus „\(file.title)“"); library.showAgent = true; library.composing += 1
        }
        MenuEntry.item(L("Ansehen"), keys: "A", glyph: .eye) { library.sheet = .shelf(file: file.nr, page: 1) }
        MenuEntry.item(L("In anderem Programm öffnen"), keys: "O", glyph: .link) { NSWorkspace.shared.open(library.shelf.original(file)) }
        MenuEntry.divider
        MenuEntry.item(L("Entfernen"), keys: "⌫", destructive: true, glyph: .delete) { library.removeFromShelf(file) }
    }
}

/// Zeigt eine Unterlage an der genannten Stelle.
struct ShelfPageSheet: View {
    @Environment(Library.self) private var library
    @Environment(\.closeSheet) private var dismiss
    let nr: Int
    let start: Int
    @State private var page = 1

    var body: some View {
        if let file = library.shelf.file(nr: nr) {
            SheetFrame(title: file.title, width: 780) {
                content(file).frame(maxWidth: .infinity).frame(height: 500).background(.primary.opacity(0.04), in: .rect(cornerRadius: 12)).clipShape(.rect(cornerRadius: 12)).padding(.horizontal, 22)
            } footer: {
                if !file.isImage, file.pages > 1 {
                    IconButton(.back, L("Zurück")) { page -= 1 }.disabled(page <= 1).keyboardShortcut(.leftArrow, modifiers: [])
                    Text("\(file.unit.one) \(page) von \(file.pages)").font(.system(size: 13).monospacedDigit()).foregroundStyle(.secondary)
                    IconButton(.back, String(localized: "seite.weiter", defaultValue: "Weiter")) { page += 1 }.scaleEffect(x: -1).disabled(page >= file.pages).keyboardShortcut(.rightArrow, modifiers: [])
                    Spacer()
                }
                Button("Öffnen") { NSWorkspace.shared.open(library.shelf.original(file)) }.buttonStyle(QuietButtonStyle())
                Button("Fertig") { dismiss() }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            }
            .onAppear { page = min(max(1, start), max(1, file.pages)) }
        }
    }
    @ViewBuilder private func content(_ file: ShelfFile) -> some View {
        if file.ext == "pdf" { PDFPageView(url: library.shelf.original(file), page: page) }
        else if file.isImage, let image = NSImage(contentsOf: library.shelf.original(file)) { Image(nsImage: image).resizable().scaledToFit().padding(12) }
        else {
            ScrollView {
                Text(library.shelf.pages(of: file)[safe: page - 1] ?? "").font(.system(size: 14)).lineSpacing(4).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(22)
            }
            .id(page)
        }
    }
}

private struct PDFPageView: NSViewRepresentable {
    let url: URL
    let page: Int
    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.displayMode = .singlePage; view.autoScales = true; view.backgroundColor = .clear; view.pageShadowsEnabled = false
        view.document = PDFDocument(url: url)
        return view
    }
    func updateNSView(_ view: PDFView, context: Context) {
        if let target = view.document?.page(at: page - 1), view.currentPage != target { view.go(to: target) }
    }
}
