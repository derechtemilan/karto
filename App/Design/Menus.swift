import AppKit
import SwiftUI

/// Ein Eintrag in Kartos eigenen Menüs.
struct MenuEntry: Identifiable {
    enum Kind { case item, divider, header }
    let id = UUID()
    var kind = Kind.item
    var title = ""
    /// Anzeige rechts. Bei einem einzelnen Buchstaben löst die Taste den Eintrag aus, solange das Menü offen ist.
    var keys = ""
    /// Zeigt rechts einen Pfeil statt der Taste, für Einträge, die eine Seite öffnen.
    var opensPage = false
    var checked = false
    var destructive = false
    var enabled = true
    var glyph: Glyph?
    var tint: Color?
    var children: [MenuEntry] = []
    /// Zusätzliche Aktionen hinter einem dezenten „…“-Knopf beim Hovern, während ein Klick auf die Zeile normal auswählt.
    var extras: [MenuEntry] = []
    var action: @MainActor () -> Void = {}

    static var divider: MenuEntry { .init(kind: .divider) }
    static func header(_ title: String) -> MenuEntry { .init(kind: .header, title: title) }
    static func item(_ title: String, keys: String = "", opensPage: Bool = false, checked: Bool = false, destructive: Bool = false, enabled: Bool = true, glyph: Glyph? = nil, tint: Color? = nil, extras: [MenuEntry] = [], action: @escaping @MainActor () -> Void) -> MenuEntry {
        .init(title: title, keys: keys, opensPage: opensPage, checked: checked, destructive: destructive, enabled: enabled, glyph: glyph, tint: tint, extras: extras, action: action)
    }
    static func menu(_ title: String, glyph: Glyph? = nil, @MenuBuilder _ children: () -> [MenuEntry]) -> MenuEntry {
        let items = children()
        return .init(title: title, enabled: !items.isEmpty, glyph: glyph, children: items)
    }
    var submenu: [MenuEntry] { children.isEmpty ? extras : children }
    var selectable: Bool { kind == .item && enabled }
}

@resultBuilder enum MenuBuilder {
    static func buildExpression(_ entry: MenuEntry) -> [MenuEntry] { [entry] }
    static func buildExpression(_ entries: [MenuEntry]) -> [MenuEntry] { entries }
    static func buildBlock(_ parts: [MenuEntry]...) -> [MenuEntry] { parts.flatMap { $0 } }
    static func buildOptional(_ part: [MenuEntry]?) -> [MenuEntry] { part ?? [] }
    static func buildEither(first: [MenuEntry]) -> [MenuEntry] { first }
    static func buildEither(second: [MenuEntry]) -> [MenuEntry] { second }
    static func buildArray(_ parts: [[MenuEntry]]) -> [MenuEntry] { parts.flatMap { $0 } }
}

/// Das offene Menü. Liegt als Ebene im Fenster, ragt also nie darüber hinaus.
@MainActor @Observable
final class Menus {
    static let shared = Menus()
    private(set) var entries: [MenuEntry] = []
    private(set) var anchor = CGRect.zero
    private(set) var owner: UUID?
    struct DeckRequest { var selected: Int64; var all: String?; let pick: @MainActor (Int64) -> Void }
    private(set) var decks: DeckRequest?
    var row: Int?
    /// Zeile, deren Untermenü offen ist.
    var open: Int?
    var subrow: Int?
    /// Flächen der offenen Menüs, in Fensterkoordinaten von oben links.
    @ObservationIgnored var frames: [CGRect] = []
    /// true, solange ein Dialog offen ist. Rechtsklicks darunter zählen dann nicht.
    @ObservationIgnored var suspended = false
    @ObservationIgnored private var monitor: Any?

    func show(_ entries: [MenuEntry], at anchor: CGRect, owner: UUID) {
        guard !entries.isEmpty else { return }
        close(); Tips.shared.clear()
        self.entries = entries; self.anchor = anchor; self.owner = owner
        watch()
    }
    private func watch() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]) { event in
            MainActor.assumeIsolated { event.type == .keyDown ? Menus.shared.handle(event) : Menus.shared.handleMouse(event) } ? nil : event
        }
    }
    /// Stapelauswahl. Ohne eigene Stelle erscheint sie dort, wo zuletzt ein Menü aufging.
    func chooseDeck(selected: Int64 = -1, all: String? = nil, at place: CGRect? = nil, owner: UUID = UUID(), pick: @escaping @MainActor (Int64) -> Void) {
        let place = place ?? anchor
        close(); Tips.shared.clear()
        anchor = place; self.owner = owner; decks = .init(selected: selected, all: all, pick: pick); watch()
    }
    func close() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil; entries = []; decks = nil; frames = []; owner = nil; row = nil; open = nil; subrow = nil
    }
    /// SwiftUI meldet den Zeiger manchmal noch, wenn das Menü schon zu ist. Dann gibt es die Zeile nicht mehr.
    func hover(_ index: Int) {
        guard let entry = entries[safe: index] else { return }
        row = index; subrow = nil
        if open != index { open = entry.children.isEmpty ? nil : index }
    }
    func toggleExtras(_ index: Int) {
        guard let entry = entries[safe: index], !entry.extras.isEmpty else { return }
        row = index; subrow = nil
        open = open == index ? nil : index
    }
    func hover(sub index: Int) {
        guard let open, entries[safe: open]?.submenu.indices.contains(index) == true else { return }
        subrow = index
    }
    func run(_ entry: MenuEntry) {
        guard entry.selectable, entry.children.isEmpty else { return }
        close(); entry.action()
    }

    /// Der erste Klick daneben schließt, ebenso Scrollen außerhalb. true, wenn das Ereignis damit erledigt ist.
    func handleMouse(_ event: NSEvent) -> Bool {
        guard owner != nil else { return false }
        if let content = event.window?.contentView {
            let p = content.convert(event.locationInWindow, from: nil), point = CGPoint(x: p.x, y: content.isFlipped ? p.y : content.bounds.height - p.y)
            if frames.contains(where: { $0.contains(point) }) { return false }
        }
        close()
        return event.type == .leftMouseDown && !event.modifierFlags.contains(.control)
    }

    /// true, wenn das Menü die Taste verbraucht hat.
    func handle(_ event: NSEvent) -> Bool {
        guard owner != nil else { return false }
        if event.modifierFlags.contains(.command) { close(); return false }
        // In der Stapelauswahl wird getippt, nur Esc gehört dem Menü.
        if decks != nil { if event.keyCode == 53 { close(); return true }; return false }
        let sub = subrow == nil ? nil : open.flatMap { entries[safe: $0]?.submenu }, inSub = sub != nil
        let list = sub ?? entries, current = inSub ? subrow : row
        func step(_ by: Int) {
            var i = current ?? (by > 0 ? -1 : list.count)
            repeat { i += by } while list.indices.contains(i) && !list[i].selectable
            guard list.indices.contains(i) else { return }
            if inSub { subrow = i } else { row = i; open = nil }
        }
        switch event.keyCode {
        case 53: if inSub { subrow = nil; open = nil } else { close() }
        case 125: step(1)
        case 126: step(-1)
        case 123: subrow = nil; open = nil
        case 124: enter(current, list)
        case 36, 76, 49: if let current, list.indices.contains(current) { list[current].children.isEmpty ? run(list[current]) : enter(current, list) }
        default:
            let key = event.keyCode == 51 ? "⌫" : (event.charactersIgnoringModifiers ?? "").uppercased()
            if let entry = list.first(where: { $0.keys == key && $0.selectable }) { run(entry) }
        }
        return true
    }
    private func enter(_ index: Int?, _ list: [MenuEntry]) {
        guard let index, list.indices.contains(index), !list[index].submenu.isEmpty, open == nil || subrow == nil else { return }
        open = index; subrow = list[index].submenu.firstIndex(where: \.selectable)
    }
}

// MARK: Auslöser

/// Knopf, der ein Menü öffnet.
struct MenuButton<Label: View>: View {
    var selected = false
    var radius = Theme.small
    @MenuBuilder let entries: () -> [MenuEntry]
    @ViewBuilder let label: Label
    @State private var id = UUID()
    @State private var frame = CGRect.zero

    var body: some View {
        Button { Menus.shared.owner == id ? Menus.shared.close() : Menus.shared.show(entries(), at: frame, owner: id) } label: { label }
            .buttonStyle(WashButtonStyle(selected: selected || Menus.shared.owner == id, radius: radius))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
    }
}

extension View {
    /// Rechtsklickmenü. Ruht, solange ein Dialog offen ist.
    func cardMenu(_ prepare: @escaping () -> Void = {}, @MenuBuilder _ entries: @escaping () -> [MenuEntry]) -> some View {
        overlay { RightClick { point in prepare(); Menus.shared.show(entries(), at: CGRect(origin: point, size: .zero), owner: UUID()) }.allowsHitTesting(false) }
    }
}

/// Merkt sich nur, wo ein Rechtsklick gilt. Nimmt selbst keine Klicks an, damit darunter alles bedienbar bleibt.
private struct RightClick: NSViewRepresentable {
    let open: (CGPoint) -> Void
    func makeNSView(context: Context) -> RightClickArea { RightClickArea() }
    func updateNSView(_ view: RightClickArea, context: Context) { view.open = open }
}

final class RightClickArea: NSView {
    var open: (CGPoint) -> Void = { _ in }
    private static let areas = NSHashTable<RightClickArea>.weakObjects()
    private static var monitor: Any?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidMoveToWindow() {
        guard window != nil else { Self.areas.remove(self); return }
        Self.areas.add(self)
        if Self.monitor == nil {
            Self.monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { RightClickArea.handle($0) ? nil : $0 }
        }
    }

    /// true, wenn an dieser Stelle ein Menü aufging.
    static func handle(_ event: NSEvent) -> Bool {
        guard let content = event.window?.contentView else { return false }
        func top(_ view: NSView) -> CGPoint {
            let p = view.convert(event.locationInWindow, from: nil)
            return CGPoint(x: p.x, y: view.isFlipped ? p.y : view.bounds.height - p.y)
        }
        guard event.type == .rightMouseDown || event.modifierFlags.contains(.control), !Menus.shared.suspended,
              let area = areas.allObjects.filter({ $0.window === event.window && $0.visibleRect.intersection($0.bounds).contains($0.convert(event.locationInWindow, from: nil)) }).min(by: { $0.bounds.height < $1.bounds.height }) else { return false }
        area.open(top(content))
        return true
    }
}

// MARK: Ebene

struct MenuLayer: View {
    @State private var size = CGSize.zero
    @State private var subsize = CGSize.zero
    private var menus: Menus { .shared }

    var body: some View {
        GeometryReader { box in
            if menus.owner != nil {
                let shift = box.frame(in: .global).origin
                let anchor = menus.anchor.offsetBy(dx: -shift.x, dy: -shift.y)
                let origin = place(anchor, in: box.size)
                ZStack(alignment: .topLeading) {
                    Color.clear.contentShape(.rect)
                    Group {
                        if let decks = menus.decks { DeckTreePanel(request: decks, limit: box.size.height - 16) }
                        else { MenuPanel(entries: menus.entries, row: menus.row, open: menus.open, limit: box.size.height - 16) { menus.hover($0) } run: { if let entry = menus.entries[safe: $0] { menus.run(entry) } } more: { menus.toggleExtras($0) } }
                    }
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                        .offset(x: origin.x, y: origin.y)
                        .onChange(of: CGRect(origin: CGPoint(x: origin.x + shift.x, y: origin.y + shift.y), size: size), initial: true) { menus.frames = [$1] + menus.frames.dropFirst() }
                        .opacity(size == .zero ? 0 : 1)
                    if let open = menus.open, let children = menus.entries[safe: open]?.submenu, !children.isEmpty, size != .zero {
                        let right = origin.x + size.width - 3, fits = right + subsize.width < box.size.width - 8
                        let y = origin.y + MenuPanel.offset(of: open, in: menus.entries)
                        MenuPanel(entries: children, row: menus.subrow, open: nil, limit: box.size.height - 16) { menus.hover(sub: $0) } run: { if let entry = children[safe: $0] { menus.run(entry) } } more: { _ in }
                            .onGeometryChange(for: CGSize.self) { $0.size } action: { subsize = $0 }
                            .offset(x: fits ? right : max(8, origin.x - subsize.width + 3), y: max(8, min(y, box.size.height - subsize.height - 8)))
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { _ in
                                let x = fits ? right : max(8, origin.x - subsize.width + 3)
                                menus.frames = menus.frames.prefix(1) + [CGRect(x: x + shift.x, y: max(8, min(y, box.size.height - subsize.height - 8)) + shift.y, width: subsize.width, height: subsize.height)]
                            }
                            .opacity(subsize == .zero ? 0 : 1)
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in menus.close() }
        // Nur die eigene Größe zählt. macOS ändert beim Tippen auch unsichtbare Hilfsfenster.
        .onGeometryChange(for: CGSize.self) { $0.size } action: { old, new in if old != new, old != .zero, menus.owner != nil { menus.close() } }
    }

    /// Unter dem Auslöser, an dem Rand ausgerichtet, an dem Platz ist.
    private func place(_ anchor: CGRect, in box: CGSize) -> CGPoint {
        let left = anchor.minX + size.width < box.width - 8
        let x = max(8, left ? anchor.minX : anchor.maxX - size.width)
        let gap: CGFloat = anchor.height == 0 ? 2 : 5
        let below = anchor.maxY + gap + size.height < box.height - 8
        return CGPoint(x: x, y: max(8, below ? anchor.maxY + gap : min(anchor.minY - gap - size.height, box.height - size.height - 8)))
    }
}

private struct MenuPanel: View {
    let entries: [MenuEntry]
    let row: Int?
    let open: Int?
    let limit: CGFloat
    let hover: (Int) -> Void
    let run: (Int) -> Void
    let more: (Int) -> Void

    private static func height(_ entry: MenuEntry) -> CGFloat { entry.kind == .divider ? 13 : entry.kind == .header ? 28 : 32 }
    static func offset(of index: Int, in entries: [MenuEntry]) -> CGFloat { entries.prefix(index).reduce(0) { $0 + height($1) } }
    private var content: CGFloat { Self.offset(of: entries.count, in: entries) }
    /// Platz für Haken oder Symbole nur, wenn es welche gibt.
    private var icons: Bool { entries.contains { $0.glyph != nil } }
    private var hasExtras: Bool { entries.contains { !$0.extras.isEmpty } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { i, entry in line(i, entry) }
            }
        }
        .scrollIndicators(.automatic).scrollBounceBehavior(.basedOnSize)
        .frame(height: min(content, limit - 10))
        .padding(5)
        .frame(minWidth: 190, maxWidth: 340).fixedSize(horizontal: true, vertical: false)
        .background(Theme.menu).clipShape(.rect(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(.primary.opacity(0.1)))
        .shadow(color: .black.opacity(0.28), radius: 18, y: 8)
    }

    @ViewBuilder private func line(_ i: Int, _ entry: MenuEntry) -> some View {
        switch entry.kind {
        case .divider: Color.primary.opacity(0.1).frame(height: 1).padding(.horizontal, 10).frame(height: 13)
        case .header: Text(entry.title).font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 10).frame(height: 28)
        case .item:
            let active = row == i || open == i
            HStack(spacing: 4) {
                Button { run(i) } label: {
                    HStack(spacing: 10) {
                        if icons { ZStack { if let glyph = entry.glyph { Icon(glyph, size: 16, filled: entry.tint != nil).foregroundStyle(entry.tint ?? (entry.destructive ? Theme.danger : .primary)) } }.frame(width: 16) }
                        Text(entry.title).font(.system(size: 13)).lineLimit(1)
                        Spacer(minLength: 16)
                        if !entry.children.isEmpty || entry.opensPage {
                            Icon(.right, size: 16).foregroundStyle(.secondary).frame(width: hasExtras && entry.extras.isEmpty ? 24 : nil, height: 24)
                        } else if entry.checked {
                            Icon(.check, size: 15)
                        } else if !entry.keys.isEmpty {
                            Text(entry.keys).font(.system(size: 12.5)).foregroundStyle(entry.destructive ? Theme.danger : .secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 32, maxHeight: 32)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain).disabled(!entry.enabled)
                if hasExtras && !entry.extras.isEmpty {
                    if active {
                        MoreButton(active: open == i) { more(i) }
                    } else {
                        Color.clear.frame(width: 24, height: 24)
                    }
                }
            }
            .foregroundStyle(entry.destructive ? Theme.danger : .primary)
            .padding(.leading, 10).padding(.trailing, hasExtras ? 4 : 10).frame(height: 32)
            .background(active ? (entry.destructive ? Theme.danger.opacity(0.18) : .primary.opacity(0.09)) : .clear, in: .rect(cornerRadius: 10))
            .opacity(entry.enabled ? 1 : 0.4)
            .onHover { if $0, entry.enabled { hover(i) } }
            .accessibilityAddTraits(entry.checked ? .isSelected : [])
        }
    }
}

private struct MoreButton: View {
    let active: Bool
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            Icon(.more, size: 15)
                .foregroundStyle(hovering || active ? .primary : .secondary)
                .frame(width: 24, height: 24)
                .background(active ? Color.primary.opacity(0.14) : hovering ? Color.primary.opacity(0.11) : .clear, in: .rect(cornerRadius: 7))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(L("Mehr"))
    }
}
