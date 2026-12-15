import AppKit
import SwiftUI

// MARK: Hinweise

/// Hinweise beim Hover. Sie liegen in einer Ebene über dem ganzen Fenster und werden nie abgeschnitten.
@MainActor @Observable
final class Tips {
    static let shared = Tips()
    struct Tip: Equatable { let id: UUID; let text: String; let keys: String; let frame: CGRect }
    private(set) var current: Tip?
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var hiddenAt = Date.distantPast

    func show(_ tip: Tip, now: Bool = false) {
        pending?.cancel()
        // Direkt nach einem anderen Hinweis erscheint der nächste ohne Wartezeit.
        if now || current != nil || Date.now.timeIntervalSince(hiddenAt) < 0.4 { current = tip; return }
        pending = Task { try? await Task.sleep(for: .seconds(0.45)); if !Task.isCancelled { current = tip } }
    }
    func hide(_ id: UUID) {
        pending?.cancel()
        if current?.id == id { current = nil; hiddenAt = .now }
    }
    func clear() { pending?.cancel(); current = nil }
}

extension EnvironmentValues {
    @Entry var inSheet = false
    /// Deckender Grund der Kopfzeile, damit gescrollter Inhalt dahinter verschwindet.
    @Entry var barColor = Theme.canvas
}

private struct TipModifier: ViewModifier {
    let text: String, keys: String
    @Environment(\.inSheet) private var inSheet
    @State private var id = UUID()
    @State private var frame = CGRect.zero

    func body(content: Content) -> some View {
        if inSheet {
            content.help(keys.isEmpty ? text : "\(text) (\(keys))")
        } else {
            content
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
                .onHover { $0 ? Tips.shared.show(.init(id: id, text: text, keys: keys, frame: frame)) : Tips.shared.hide(id) }
                .onDisappear { Tips.shared.hide(id) }
        }
    }
}

extension View {
    func tip(_ text: String, _ keys: String = "") -> some View { modifier(TipModifier(text: text, keys: keys)) }
}

struct TipLayer: View {
    @State private var size = CGSize.zero
    var body: some View {
        GeometryReader { box in
            if let tip = Tips.shared.current {
                let origin = box.frame(in: .global).origin
                let below = tip.frame.maxY - origin.y + 6 + size.height < box.size.height - 6
                HStack(spacing: 8) {
                    Text(tip.text)
                    if !tip.keys.isEmpty { Text(tip.keys).foregroundStyle(.secondary) }
                }
                .font(.system(size: 12)).lineLimit(1).fixedSize()
                .padding(.horizontal, 9).frame(height: 26)
                .background(Theme.surface, in: .rect(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.line))
                .shadow(color: .black.opacity(0.16), radius: 8, y: 3)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                .offset(x: min(max(8, tip.frame.midX - origin.x - size.width / 2), max(8, box.size.width - size.width - 8)),
                        y: below ? tip.frame.maxY - origin.y + 6 : tip.frame.minY - origin.y - size.height - 6)
                .opacity(size == .zero ? 0 : 1)
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

// MARK: Fenster

/// Leere Symbolleiste: Sie setzt die Ampel-Knöpfe mittig in die 52 Punkt hohen Kopfzeilen.
struct WindowSetup: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Probe() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Probe: NSView {
        override func viewDidMoveToWindow() {
            guard let window else { return }
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.styleMask.insert(.fullSizeContentView)
            if window.toolbar == nil { window.toolbar = NSToolbar(identifier: "karto") }
            window.toolbarStyle = .unified
            window.titlebarSeparatorStyle = .none
        }
    }
}

/// Freie Fläche einer Kopfzeile: ziehen verschiebt das Fenster, Doppelklick vergrößert es.
struct WindowDrag: View {
    var body: some View {
        Color.clear.contentShape(.rect)
            .gesture(TapGesture(count: 2).onEnded { NSApp.keyWindow?.performZoom(nil) })
            .simultaneousGesture(WindowDragGesture())
            .allowsWindowActivationEvents(true)
    }
}

/// Kopfzeile der mittleren Spalte. Rechts steht immer das Symbol für den Agenten.
struct PageBar<Leading: View, Actions: View>: View {
    @Environment(Library.self) private var library
    @Environment(\.barColor) private var barColor
    let title: String
    var detail = ""
    @ViewBuilder var leading: Leading
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(spacing: 4) {
            if !library.sidebarOpen {
                Color.clear.frame(width: 72, height: 1)
                IconButton(.sidebar, "Seitenleiste zeigen", keys: "⌃⌘S") { library.sidebarOpen = true }
            }
            leading
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title).font(.system(size: 13.5, weight: .medium)).fixedSize()
                    if !detail.isEmpty { Text(detail).font(.system(size: 12.5)).foregroundStyle(.secondary).fixedSize() }
                }
                Text(title).font(.system(size: 13.5, weight: .medium)).lineLimit(1)
            }
            .padding(.leading, Leading.self == EmptyView.self ? 8 : 6)
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 12)
            actions
            if !library.showAgent {
                IconButton(.panel, "Agent zeigen", keys: "⌘J") { library.showAgent = true }
            }
        }
        .padding(.leading, library.sidebarOpen ? 12 : 8).padding(.trailing, 12)
        .frame(height: Theme.bar)
        .background { WindowDrag() }
        .background(barColor)
        .overlay(alignment: .bottom) { Hairline() }
        // Scrollbereiche darunter dehnen sich bis zur Fensterkante aus und würden sonst alle Klicks schlucken.
        .zIndex(1)
    }
}

extension PageBar where Leading == EmptyView {
    init(title: String, detail: String = "", @ViewBuilder actions: () -> Actions) {
        self.init(title: title, detail: detail, leading: { EmptyView() }, actions: actions)
    }
}

/// Trennlinie, an der sich eine Spalte breiter oder schmaler ziehen lässt.
struct ResizeLine: View {
    @Binding var width: Double
    let range: ClosedRange<Double>
    /// true, wenn die Spalte links von der Linie liegt.
    let leading: Bool
    @State private var active = false

    var body: some View {
        Hairline(vertical: true, onSide: leading).background(leading ? Theme.sideTint : .clear)
            .overlay { (active ? Color.primary.opacity(0.28) : .clear).frame(width: 2) }
            .overlay {
                ResizeHandle(active: $active, start: { min(max(range.lowerBound, width), range.upperBound) }) { base, distance in
                    width = min(max(range.lowerBound, base + (leading ? 1 : -1) * distance), range.upperBound)
                }
                .frame(width: 9).pointerStyle(.columnResize)
            }
            .zIndex(2)
            .accessibilityHidden(true)
    }
}

private struct ResizeHandle: NSViewRepresentable {
    @Binding var active: Bool
    let start: () -> Double
    let move: (Double, Double) -> Void

    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ view: Handle, context: Context) { view.start = start; view.move = move; view.activate = { active = $0 } }

    final class Handle: NSView {
        var start: () -> Double = { 0 }
        var move: (Double, Double) -> Void = { _, _ in }
        var activate: (Bool) -> Void = { _ in }
        private var origin: (x: CGFloat, width: Double)?

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func updateTrackingAreas() {
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .cursorUpdate, .activeInKeyWindow], owner: self))
        }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
        override func cursorUpdate(with event: NSEvent) { NSCursor.resizeLeftRight.set() }
        override func mouseMoved(with event: NSEvent) { NSCursor.resizeLeftRight.set() }
        override func mouseEntered(with event: NSEvent) { activate(true); NSCursor.resizeLeftRight.set() }
        override func mouseExited(with event: NSEvent) { if origin == nil { activate(false) } }
        override func mouseDown(with event: NSEvent) { origin = (event.locationInWindow.x, start()); activate(true) }
        override func mouseDragged(with event: NSEvent) {
            guard let origin else { return }
            NSCursor.resizeLeftRight.set()
            move(origin.width, event.locationInWindow.x - origin.x)
        }
        override func mouseUp(with event: NSEvent) { origin = nil; activate(false) }
    }
}

/// Auswahl eines Stapels als schlichter Text mit Pfeil.
struct DeckMenuButton: View {
    @Environment(Library.self) private var library
    @Binding var deck: Int64
    /// Name der Auswahl „alle“. Ohne ihn gibt es nur einzelne Stapel.
    var all: String?
    var filled = false
    var strong = false
    @State private var id = UUID()
    @State private var frame = CGRect.zero
    var body: some View {
        Button { Menus.shared.owner == id ? Menus.shared.close() : Menus.shared.chooseDeck(selected: deck, all: all, at: frame, owner: id) { deck = $0 } } label: {
            HStack(spacing: 4) {
                Text(library.deck(deck)?.name ?? all ?? "Stapel wählen").font(.system(size: 13.5, weight: strong ? .medium : .regular)).lineLimit(1)
                Icon(.down, size: 15).foregroundStyle(.secondary)
            }
            .padding(.leading, 10).padding(.trailing, 6).frame(height: 30)
        }
        .buttonStyle(WashButtonStyle(selected: filled || Menus.shared.owner == id, radius: 8))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
        .tipIf(library.deck(deck).map { $0.level > 1 ? $0.path.replacingOccurrences(of: "::", with: " / ") : "" } ?? "")
    }
}

struct SearchField: View {
    let prompt: String
    @Binding var text: String
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 7) {
            Icon(.search, size: 15).foregroundStyle(.secondary)
            TextField(prompt, text: $text).textFieldStyle(.plain).font(.system(size: 13)).focused($focused)
                .onExitCommand { text = ""; focused = false }
            if !text.isEmpty {
                Button { text = "" } label: { Icon(.close, size: 13).frame(width: 18, height: 18) }
                    .buttonStyle(WashButtonStyle(radius: 9)).foregroundStyle(.secondary).accessibilityLabel("Suche leeren")
            }
        }
        .padding(.horizontal, 10).frame(height: 30)
        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 8))
        .overlay { if focused { RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.22)) } }
    }
}
