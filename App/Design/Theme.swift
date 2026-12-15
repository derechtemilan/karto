import SwiftUI

extension Bundle {
    /// Funktioniert in der App und im Testpaket.
    static let karto = Bundle(for: Library.self)
}

/// Neutrales Grau für die Oberfläche. Farbe steht nur für Daten, Fortschritt und Warnungen.
enum Theme {
    static let canvas = Color("Canvas", bundle: .karto)
    static let side = Color("Side", bundle: .karto)
    static let surface = Color("Surface", bundle: .karto)
    static let line = Color("Line", bundle: .karto)

    static let new = Color("CountNew", bundle: .karto)
    static let learn = Color("CountLearn", bundle: .karto)
    static let due = Color("Brand", bundle: .karto)
    static let accent = due
    static let warning = learn
    static let menu = Color("Menu", bundle: .karto)
    /// Schrift und Symbole der Seitenleiste, etwas kräftiger als die Systemfarbe.
    static let ink = tone(0.91, 0.93)
    /// Im Hellen liegt Apples Fläche sehr nah am Weiß des Inhalts.
    static let sideShade = tone(0.04, 0)
    /// Fläche der Hauptknöpfe: im Dunkeln fast weiß.
    static let solid = tone(0.8, 0.96)
    /// Eingabefeld des Agenten: im Hellen weiß mit leichtem Schatten, im Dunkeln heller als der Grund.
    static let field = Color("Field", bundle: .karto), fieldShadow = tone(0.06, 0)
    /// Senden, der eine farbige Knopf des Agenten. Weiße Schrift bleibt darauf lesbar.
    static let send = Color("Send", bundle: .karto)
    static let danger = Color("Danger", bundle: .karto)
    /// Feste Reihenfolge für Stapel in Diagrammen. Auf Unterscheidbarkeit geprüft, auch bei Farbfehlsichtigkeit.
    static let series = [new, learn, due, Color("Data4", bundle: .karto), Color("Data5", bundle: .karto), Color("Data6", bundle: .karto)]

    static let bar: CGFloat = 52
    static let gutter: CGFloat = 32
    /// Zeilen und Symbolknöpfe, Karten im Inhalt, große Eingabefelder.
    static let small: CGFloat = 7, radius: CGFloat = 12, large: CGFloat = 16

    static let flags: [Color] = [.clear, .red, .orange, .green, .blue, .pink, .teal, .purple]
    static let flagNames = ["Keine", "Rot", "Orange", "Grün", "Blau", "Rosa", "Türkis", "Lila"]

    /// Flächen für Hover, Auswahl und Druck.
    static func wash(hover: Bool = false, selected: Bool = false, pressed: Bool = false) -> Color {
        .primary.opacity(pressed ? 0.13 : selected ? 0.09 : hover ? 0.055 : 0)
    }
    /// Dasselbe auf der Seitenleiste. Ihr Grund ist im Dunkeln heller als der Inhalt und braucht mehr Abstand.
    static func sideWash(hover: Bool = false, selected: Bool = false, pressed: Bool = false) -> Color {
        pressed ? tone(0.12, 0.18) : selected ? tone(0.09, 0.15) : hover ? tone(0.045, 0.08) : .clear
    }
    /// Schwarz im Hellen, Weiß im Dunkeln.
    private static func tone(_ light: CGFloat, _ dark: CGFloat) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .white.withAlphaComponent(dark) : .black.withAlphaComponent(light) })
    }

    /// macOS zeichnet Schrift von sich aus etwas fetter. Ohne das wirkt sie feiner. Muss vor dem ersten Text geschehen.
    static func fineText() { UserDefaults.standard.set(0, forKey: "AppleFontSmoothing") }
}

/// MingCute-Symbole. Nach Änderungen scripts/import-icons.py ausführen.
enum Glyph: String {
    case add, search, importFile = "download_2", exportFile = "upload_2"
    case today = "home_7", cards = "copy_2", manage = "list_check_3", stats = "chart_vertical", settings = "settings_1"
    case sidebar = "panel_left", panel = "panel_right"
    case right = "right_small", down = "down_small", folded = "right", unfolded = "down", back = "arrow_left", more = "more_1", close, check
    case send = "corner_down_left", mic, stop, retry = "refresh_anticlockwise_1", copy = "documents", attach = "attachment_2", file, chat = "chat_1"
    case makeCards = "card_add"
    case edit = "pencil", delete = "delete_3", undo = "corner_up_left", move = "transfer", split = "scissors", bulb = "bulb_2", broom
    case deck = "book_6", newDeck = "new_folder", tag, flag = "flag_3", pause, volume, play
    case filter = "filter_2", sort = "sort_descending", eye = "eye_2", link = "external_link"
    case noteTypes = "classify", picture = "pic_2", box, history = "history_anticlockwise", time, streak = "lightning", flash, brain, target
    case palette, calendar, storage, user = "user_3", sun, moon, warning = "alert", done = "check_circle", empty = "round", inbox, archive = "box_2"
    case jump = "arrow_down", up = "arrow_up", login = "exit", minus = "minus_thin"
    case bold, italic, underline, list = "list_check", formula, cloze = "braces"

    func name(filled: Bool) -> String { "Icons/\(rawValue)_\(filled ? "fill" : "line")" }
}

struct Icon: View {
    let glyph: Glyph
    var size: CGFloat = 17
    var filled = false

    init(_ glyph: Glyph, size: CGFloat = 17, filled: Bool = false) {
        self.glyph = glyph; self.size = size; self.filled = filled
    }

    var body: some View {
        Image(glyph.name(filled: filled), bundle: .karto)
            .resizable().scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

// MARK: Knöpfe

/// Hauptaktion: neutrale Kapsel in Textfarbe.
struct PrimaryButtonStyle: ButtonStyle {
    var large = false
    /// Nur für Endgültiges wie Löschen.
    var tint: Color?
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, large: large, tint: tint) }

    private struct Face: View {
        let configuration: Configuration
        let large: Bool
        let tint: Color?
        @Environment(\.isEnabled) private var enabled
        @State private var hover = false
        var body: some View {
            configuration.label
                .font(.system(size: large ? 15 : 13, weight: .medium))
                .foregroundStyle(Theme.canvas)
                .padding(.horizontal, large ? 26 : 15)
                .frame(height: large ? 44 : 30)
                .background((tint ?? Theme.solid).opacity(configuration.isPressed ? 0.78 : hover ? 0.88 : 1), in: .capsule)
                .opacity(enabled ? 1 : 0.4)
                .contentShape(.capsule)
                .onHover { hover = $0 }
        }
    }
}

struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

    private struct Face: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var enabled
        @State private var hover = false
        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: .medium))
                .padding(.horizontal, 14)
                .frame(height: 30)
                .background(.primary.opacity(configuration.isPressed ? 0.15 : hover ? 0.1 : 0.06), in: .capsule)
                .opacity(enabled ? 1 : 0.35)
                .contentShape(.capsule)
                .onHover { hover = $0 }
        }
    }
}

/// Zeile oder Symbol ohne eigene Fläche, die erst beim Hover erscheint.
struct WashButtonStyle: ButtonStyle {
    var selected = false
    var radius = Theme.small
    var onSide = false
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, selected: selected, radius: radius, onSide: onSide) }

    private struct Face: View {
        let configuration: Configuration
        let selected: Bool
        let radius: CGFloat, onSide: Bool
        @Environment(\.isEnabled) private var enabled
        @State private var hover = false
        var body: some View {
            configuration.label
                .background(onSide ? Theme.sideWash(hover: hover && enabled, selected: selected, pressed: configuration.isPressed) : Theme.wash(hover: hover && enabled, selected: selected, pressed: configuration.isPressed), in: .rect(cornerRadius: radius))
                .opacity(enabled ? 1 : 0.35)
                .contentShape(.rect)
                .onHover { hover = $0 }
        }
    }
}

/// Symbolknopf mit Hinweis samt Tastenkürzel.
struct IconButton: View {
    let glyph: Glyph
    let name: String
    var keys = ""
    var size: CGFloat = 17
    var filled = false
    var selected = false
    let action: () -> Void

    init(_ glyph: Glyph, _ name: String, keys: String = "", size: CGFloat = 17, filled: Bool = false, selected: Bool = false, action: @escaping () -> Void) {
        self.glyph = glyph; self.name = name; self.keys = keys; self.size = size
        self.filled = filled; self.selected = selected; self.action = action
    }

    var body: some View {
        Button { Tips.shared.clear(); action() } label: {
            Icon(glyph, size: size, filled: filled).frame(width: 30, height: 30)
        }
        .buttonStyle(WashButtonStyle(selected: selected))
        .foregroundStyle(Theme.ink)
        .accessibilityLabel(name)
        .tip(name, keys)
    }
}

/// Menü mit Symbol statt Text.
struct IconMenu: View {
    let glyph: Glyph
    let name: String
    var size: CGFloat = 17
    @MenuBuilder let entries: () -> [MenuEntry]

    init(_ glyph: Glyph, _ name: String, size: CGFloat = 17, @MenuBuilder entries: @escaping () -> [MenuEntry]) {
        self.glyph = glyph; self.name = name; self.size = size; self.entries = entries
    }

    var body: some View {
        MenuButton(entries: entries) { Icon(glyph, size: size).frame(width: 30, height: 30) }
            .foregroundStyle(Theme.ink).accessibilityLabel(name).tip(name)
    }
}

/// Umschalter wie in der Vorlage: eine Kapsel, die gewählte Seite hebt sich ab.
struct Switcher<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, name in
                Button { selection = value } label: {
                    Text(name).font(.system(size: 12.5, weight: selection == value ? .medium : .regular))
                        .foregroundStyle(selection == value ? .primary : .secondary)
                        .padding(.horizontal, 12).frame(height: 24).frame(minWidth: 40)
                }
                .buttonStyle(WashButtonStyle(selected: selection == value, radius: 12))
                .accessibilityAddTraits(selection == value ? .isSelected : [])
            }
        }
        .padding(3)
        .background(.primary.opacity(0.045), in: .capsule)
        .fixedSize()
    }
}

// MARK: Eingaben

private struct FieldFace: ViewModifier {
    @FocusState private var focused: Bool
    func body(content: Content) -> some View {
        content.textFieldStyle(.plain).font(.system(size: 13)).focused($focused)
            .padding(.horizontal, 11).frame(height: 32)
            .background(.primary.opacity(0.05), in: .rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(focused ? 0.28 : 0.07)) }
    }
}
extension View {
    /// Einheitliches Aussehen aller einzeiligen Textfelder.
    func field() -> some View { modifier(FieldFace()) }
}

/// Zahl mit Minus und Plus.
struct NumberField: View {
    let name: String
    @Binding var value: Int
    var range = 1...9999
    var body: some View {
        HStack(spacing: 2) {
            step(.minus, "Weniger", -1)
            TextField(name, value: Binding(get: { value }, set: { value = min(max($0, range.lowerBound), range.upperBound) }), format: .number.grouping(.never))
                .textFieldStyle(.plain).font(.system(size: 14, weight: .medium)).multilineTextAlignment(.center).frame(width: 56)
            step(.add, "Mehr", 1)
        }
        .padding(.horizontal, 3).frame(height: 36).background(.primary.opacity(0.05), in: .rect(cornerRadius: 10))
    }
    private func step(_ glyph: Glyph, _ label: String, _ by: Int) -> some View {
        Button { value = min(max(value + by, range.lowerBound), range.upperBound) } label: { Icon(glyph, size: 15).frame(width: 30, height: 30) }
            .buttonStyle(WashButtonStyle(radius: 8)).buttonRepeatBehavior(.enabled).accessibilityLabel(label)
    }
}

/// Auswahl aus wenigen Zeilen, die gewählte trägt einen Haken.
struct OptionList<Value: Hashable>: View {
    let options: [(value: Value, name: String)]
    @Binding var selection: Value
    var body: some View {
        VStack(spacing: 1) {
            ForEach(options, id: \.value) { option in
                Button { selection = option.value } label: {
                    HStack { Text(option.name).font(.system(size: 13.5)); Spacer(); if option.value == selection { Icon(.check, size: 16) } }
                        .padding(.horizontal, 12).frame(height: 36)
                }
                .buttonStyle(WashButtonStyle(selected: option.value == selection, radius: 9))
                .accessibilityAddTraits(option.value == selection ? .isSelected : [])
            }
        }
    }
}

/// Auswahl als Text mit Pfeil, öffnet ein eigenes Menü.
struct ChoiceButton: View {
    let title: String
    var filled = false
    @MenuBuilder let entries: () -> [MenuEntry]
    var body: some View {
        MenuButton(selected: filled, radius: 8, entries: entries) {
            HStack(spacing: 4) { Text(title).font(.system(size: 13)).lineLimit(1).truncationMode(.head); Icon(.down, size: 15).foregroundStyle(.secondary) }
                .padding(.leading, 10).padding(.trailing, 6).frame(height: 30)
        }
    }
}

// MARK: Flächen

struct Panel<Content: View>: View {
    var radius = Theme.radius
    @ViewBuilder var content: Content
    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface).clipShape(.rect(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Theme.line))
    }
}

struct Hairline: View {
    var vertical = false
    /// Auf der durchscheinenden Seitenleiste ist ein festes Grau im Dunkeln dunkler als der Grund.
    var onSide = false
    var body: some View {
        (onSide ? Color.primary.opacity(0.12) : Theme.line).frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}

/// Neu, Lernen, Fällig in fester Reihenfolge und Farbe.
struct Counts: View {
    let new: Int, learn: Int, due: Int
    var width: CGFloat = 52
    var body: some View {
        HStack(spacing: 0) {
            cell(new, Theme.new, "neu"); cell(learn, Theme.learn, "lernen"); cell(due, Theme.due, "fällig")
        }
        .font(.callout.monospacedDigit().weight(.medium))
    }
    private func cell(_ n: Int, _ color: Color, _ label: String) -> some View {
        Text(n, format: .number)
            .foregroundStyle(n == 0 ? AnyShapeStyle(.tertiary) : AnyShapeStyle(color))
            .frame(width: width, height: 24, alignment: .trailing)
            .contentShape(.rect)
            .accessibilityLabel("\(n) \(label)")
            .tip("\(n) \(label)")
    }
}

struct EmptyState<Actions: View>: View {
    let glyph: Glyph
    let title: String
    @ViewBuilder var actions: Actions
    var body: some View {
        VStack(spacing: 16) {
            Icon(glyph, size: 30).foregroundStyle(.tertiary)
            Text(title).font(.system(size: 15, weight: .medium))
            HStack(spacing: 8) { actions }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension EmptyState where Actions == EmptyView {
    init(glyph: Glyph, title: String) { self.init(glyph: glyph, title: title) { EmptyView() } }
}

struct SheetFrame<Content: View, Footer: View>: View {
    let title: String
    var width: CGFloat = 520
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 17, weight: .semibold)).padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 14)
            content
            HStack(spacing: 8) { Spacer(); footer }.padding(.horizontal, 22).padding(.vertical, 18)
        }
        .frame(width: width)
    }
}
