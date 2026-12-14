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
}

/// MingCute-Symbole. Nach Änderungen scripts/import-icons.py ausführen.
enum Glyph: String {
    case add, search, importFile = "download_2", exportFile = "upload_2"
    case today = "home_7", cards = "copy_2", stats = "chart_vertical", settings = "settings_1"
    case sidebar = "panel_left", panel = "panel_right"
    case right = "right_small", down = "down_small", back = "arrow_left", more = "more_1", close, check
    case send = "arrow_up", stop, retry = "refresh_1", copy, attach = "attachment_2", file, chat = "chat_1"
    case agent = "sparkles", claude, grok, openai, gemini = "google_gemini"
    case edit = "pencil", delete = "delete_3", undo = "back_2", move = "transfer", split = "scissors", bulb = "bulb_2", broom
    case deck = "book_6", newDeck = "new_folder", tag, flag = "flag_3", pause, volume, play
    case filter = "filter_2", sort = "sort_descending", eye = "eye_2", link = "external_link"
    case noteTypes = "classify", picture = "pic_2", box, history, time, streak = "lightning", flash, brain, target
    case palette, storage, user = "user_3", sun, moon, warning = "alert", done = "check_circle", empty = "round", inbox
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
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, large: large) }

    private struct Face: View {
        let configuration: Configuration
        let large: Bool
        @Environment(\.isEnabled) private var enabled
        @State private var hover = false
        var body: some View {
            configuration.label
                .font(.system(size: large ? 15 : 13, weight: .medium))
                .foregroundStyle(Theme.canvas)
                .padding(.horizontal, large ? 26 : 15)
                .frame(height: large ? 44 : 30)
                .background(.primary.opacity(configuration.isPressed ? 0.72 : hover ? 0.84 : 0.94), in: .capsule)
                .opacity(enabled ? 1 : 0.28)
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
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, selected: selected, radius: radius) }

    private struct Face: View {
        let configuration: Configuration
        let selected: Bool
        let radius: CGFloat
        @Environment(\.isEnabled) private var enabled
        @State private var hover = false
        var body: some View {
            configuration.label
                .background(Theme.wash(hover: hover && enabled, selected: selected, pressed: configuration.isPressed), in: .rect(cornerRadius: radius))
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
        .foregroundStyle(.primary.opacity(0.82))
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
            .foregroundStyle(.primary.opacity(0.82)).accessibilityLabel(name).tip(name)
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
    var body: some View {
        Theme.line.frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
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
            Text(title).font(.system(size: 17, weight: .semibold)).padding(.horizontal, 24).padding(.top, 22).padding(.bottom, 16)
            content
            HStack(spacing: 8) { Spacer(); footer }.padding(.horizontal, 24).padding(.vertical, 18)
        }
        .frame(width: width)
        .background(Theme.canvas)
    }
}
