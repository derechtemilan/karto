import AnkiCore
import SwiftUI

/// Kartenliste als native Tabelle. SwiftUIs List fasst bei jeder Änderung alle Zeilen an und steht bei Tausenden Karten sekundenlang.
/// Hier entstehen nur die sichtbaren Zeilen.
struct CardTable: NSViewRepresentable {
    let library: Library
    let ids: [Int64]
    let revision: Int
    let selection: Set<Int64>
    let showsDeck: Bool
    let select: (Set<Int64>) -> Void
    let open: () -> Void
    let delete: () -> Void
    let menu: () -> [MenuEntry]

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSScrollView { context.coordinator.build() }
    func updateNSView(_ view: NSScrollView, context: Context) { context.coordinator.update(self) }

    struct Line { var title = "", deck = "", due = "", flag = 0, dim = false }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        private var parent: CardTable
        private let table = Table()
        private var rows: [Int64: Int] = [:]
        private var lines: [Int64: Line] = [:]
        private var today: Int?
        private var applying = false
        private var filled = false

        init(_ parent: CardTable) { self.parent = parent }

        func build() -> NSScrollView {
            let column = NSTableColumn(identifier: .init("karte")); column.resizingMask = .autoresizingMask
            table.addTableColumn(column)
            table.headerView = nil; table.style = .plain; table.rowHeight = 36; table.usesAutomaticRowHeights = false; table.intercellSpacing = .zero
            table.backgroundColor = .clear; table.focusRingType = .none; table.allowsMultipleSelection = true; table.allowsEmptySelection = true
            table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
            table.dataSource = self; table.delegate = self
            table.target = self; table.doubleAction = #selector(doubleClick)
            table.onOpen = { [weak self] in self?.parent.open() }
            table.onDelete = { [weak self] in self?.parent.delete() }
            table.setAccessibilityLabel(L("Karten"))
            table.resting = { [weak self] in self?.parent.library.keysBusy == true }
            let scroll = Scroll()
            scroll.documentView = table; scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
            scroll.automaticallyAdjustsContentInsets = false; scroll.contentInsets = .init(top: 10, left: 0, bottom: 10, right: 0)
            scroll.area.open = { [weak self] in self?.rightClick($0) }
            scroll.addSubview(scroll.area)
            return scroll
        }

        func update(_ new: CardTable) {
            let old = parent; parent = new
            let changed = !filled || old.ids != new.ids, stale = old.revision != new.revision
            if stale { lines = [:]; today = nil }
            applying = true; defer { applying = false }
            if changed {
                filled = true
                rows = Dictionary(uniqueKeysWithValues: new.ids.enumerated().map { ($1, $0) })
                table.reloadData()
            } else if stale || old.showsDeck != new.showsDeck { refresh() }
            let wanted = IndexSet(new.selection.compactMap { rows[$0] })
            if wanted != table.selectedRowIndexes {
                table.selectRowIndexes(wanted, byExtendingSelection: false)
                if let first = wanted.first { table.scrollRowToVisible(first) }
            }
        }
        private func refresh() {
            let visible = table.rows(in: table.visibleRect)
            table.reloadData(forRowIndexes: IndexSet(integersIn: Range(visible) ?? 0..<0), columnIndexes: [0])
        }

        func numberOfRows(in tableView: NSTableView) -> Int { parent.ids.count }
        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { Row() }
        func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
            let name = NSUserInterfaceItemIdentifier("zeile"), cell = tableView.makeView(withIdentifier: name, owner: nil) as? Cell ?? Cell()
            cell.identifier = name; cell.show(line(parent.ids[row]), showsDeck: parent.showsDeck)
            return cell
        }
        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !applying else { return }
            parent.select(Set(table.selectedRowIndexes.compactMap { parent.ids[safe: $0] }))
        }
        @objc private func doubleClick() { if table.clickedRow >= 0 { parent.open() } }

        private func rightClick(_ point: CGPoint) {
            guard let content = table.window?.contentView else { return }
            let row = table.row(at: table.convert(content.isFlipped ? point : CGPoint(x: point.x, y: content.bounds.height - point.y), from: content))
            guard row >= 0 else { return }
            if !table.selectedRowIndexes.contains(row) { table.selectRowIndexes([row], byExtendingSelection: false) }
            Menus.shared.show(parent.menu(), at: CGRect(origin: point, size: .zero), owner: UUID())
        }

        private func line(_ id: Int64) -> Line {
            if let known = lines[id] { return known }
            guard let card = parent.library.card(id), let note = parent.library.note(card.noteID) else { return Line() }
            let line = Line(title: CardText.title(note), deck: parent.library.deck(card.deckID)?.name ?? "", due: due(card), flag: Int(card.flags & 7), dim: card.queue < 0)
            lines[id] = line
            return line
        }
        private func due(_ card: Anki_Cards_Card) -> String {
            if card.queue == -1 { return L("Ausgesetzt") }
            if card.queue < -1 { return L("Morgen") }
            if card.ctype == 0 { return L("Neu") }
            if card.queue == 1 { return L("Heute") }
            if today == nil { today = (try? parent.library.client.schedTimingToday()).map { Int($0.daysElapsed) } }
            guard let today else { return "" }
            let days = Int(card.originalDeckID != 0 ? card.originalDue : card.due) - today
            if days <= 0 { return L("Heute") }
            if days == 1 { return L("Morgen") }
            let date = Calendar.current.date(byAdding: .day, value: days, to: .now)!
            return date.formatted(days < 300 ? .dateTime.day().month(.abbreviated) : .dateTime.month(.abbreviated).year())
        }
    }

    private final class Scroll: NSScrollView {
        let area = RightClickArea()
        override func tile() { super.tile(); area.frame = bounds }
    }

    private final class Table: NSTableView {
        var onOpen: () -> Void = {}, onDelete: () -> Void = {}
        /// true, solange ein Dialog oder Menü offen ist. Dessen Tasten gehören dann nicht der Tabelle.
        var resting: () -> Bool = { false }
        override func keyDown(with event: NSEvent) {
            guard !resting() else { nextResponder?.keyDown(with: event); return }
            switch event.keyCode {
            case 51 where !selectedRowIndexes.isEmpty, 117 where !selectedRowIndexes.isEmpty: onDelete()
            case 36 where !selectedRowIndexes.isEmpty, 76 where !selectedRowIndexes.isEmpty: onOpen()
            default: super.keyDown(with: event)
            }
        }
    }

    private final class Row: NSTableRowView {
        private static let line = NSColor(named: "Line", bundle: .karto) ?? .separatorColor
        override var isNextRowSelected: Bool { didSet { needsDisplay = true } }
        override var isSelected: Bool { didSet { needsDisplay = true } }
        override func drawBackground(in dirtyRect: NSRect) {
            if isSelected {
                NSColor.unemphasizedSelectedContentBackgroundColor.setFill()
                NSBezierPath(roundedRect: bounds.insetBy(dx: 10, dy: 0), xRadius: 8, yRadius: 8).fill()
            } else if !isNextRowSelected {
                Self.line.setFill(); NSRect(x: 18, y: bounds.maxY - 1, width: bounds.width - 36, height: 1).fill()
            }
        }
        override func drawSelection(in dirtyRect: NSRect) {}
        override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
    }

    private final class Cell: NSTableCellView {
        private let title = label(13, .labelColor), deck = label(12.5, .secondaryLabelColor), due = label(12.5, .secondaryLabelColor), flag = NSImageView()
        private var showsDeck = false
        private static let image = { let image = Bundle.karto.image(forResource: Glyph.flag.name(filled: true)); image?.isTemplate = true; return image }()
        private static func label(_ size: CGFloat, _ color: NSColor) -> NSTextField {
            let field = NSTextField(labelWithString: ""); field.font = .systemFont(ofSize: size); field.textColor = color
            field.lineBreakMode = .byTruncatingTail; field.cell?.usesSingleLineMode = true
            return field
        }
        override init(frame: NSRect) {
            super.init(frame: frame)
            due.alignment = .right; flag.image = Self.image; flag.imageScaling = .scaleProportionallyUpOrDown
            for view in [title, deck, due, flag] { addSubview(view) }
        }
        required init?(coder: NSCoder) { fatalError() }
        func show(_ line: Line, showsDeck: Bool) {
            title.stringValue = line.title; title.alphaValue = line.dim ? 0.55 : 1
            deck.stringValue = line.deck; deck.isHidden = !showsDeck; due.stringValue = line.due
            flag.isHidden = line.flag == 0; if line.flag > 0 { flag.contentTintColor = NSColor(Theme.flags[line.flag]) }
            self.showsDeck = showsDeck; needsLayout = true
        }
        override func layout() {
            super.layout()
            func place(_ view: NSView, _ x: CGFloat, _ width: CGFloat) { let h = view.fittingSize.height; view.frame = NSRect(x: x, y: ((bounds.height - h) / 2).rounded(), width: max(0, width), height: h) }
            let end = bounds.width - 18, last = max(showsDeck ? 76 : 0, ceil(due.fittingSize.width))
            place(due, end - last, last)
            var right = end - last - 8
            if showsDeck { place(deck, right - 120, 120); right -= 128 }
            var left: CGFloat = 16
            if !flag.isHidden { flag.frame = NSRect(x: left + 2, y: (bounds.height - 13) / 2, width: 13, height: 13); left += 21 }
            place(title, left, right - left)
        }
    }
}
