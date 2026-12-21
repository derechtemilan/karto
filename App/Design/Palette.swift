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
    static let pipBlue = Color(red: 0.02, green: 0.55, blue: 0.95)
    static let danger = Color("Danger", bundle: .karto)
    /// Feste Reihenfolge für Stapel in Diagrammen. Auf Unterscheidbarkeit geprüft, auch bei Farbfehlsichtigkeit.
    static let series = [new, learn, due, Color("Data4", bundle: .karto), Color("Data5", bundle: .karto), Color("Data6", bundle: .karto)]

    static let bar: CGFloat = 52
    static let gutter: CGFloat = 32
    /// Zeilen und Symbolknöpfe, Karten im Inhalt, große Eingabefelder.
    static let small: CGFloat = 7, radius: CGFloat = 12, large: CGFloat = 16

    static let flags: [Color] = [.clear, .red, .orange, .green, .blue, .pink, .teal, .purple]
    static let flagNames = [L("Keine"), L("Rot"), L("Orange"), L("Grün"), L("Blau"), L("Rosa"), L("Türkis"), L("Lila")]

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
        #if os(macOS)
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .white.withAlphaComponent(dark) : .black.withAlphaComponent(light) })
        #else
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? .white.withAlphaComponent(dark) : .black.withAlphaComponent(light) })
        #endif
    }

    /// macOS zeichnet Schrift von sich aus etwas fetter. Ohne das wirkt sie feiner. Muss vor dem ersten Text geschehen.
    static func fineText() { UserDefaults.standard.set(0, forKey: "AppleFontSmoothing") }
}

/// MingCute-Symbole. Nach Änderungen scripts/import-icons.py ausführen.
enum Glyph: String {
    case add, search, importFile = "download_2", exportFile = "upload_2"
    case today = "home_7", cards = "copy_2", manage = "list_check_3", stats = "chart_vertical", pie, settings = "settings_1"
    case sidebar = "panel_left", panel = "panel_right"
    case right = "right_small", down = "down_small", folded = "right", unfolded = "down", back = "arrow_left", more = "more_1", close, check
    case send = "corner_down_left", mic, stop, retry = "refresh_anticlockwise_1", copy = "documents", attach = "attachment_2", file, chat = "chat_1"
    case makeCards = "card_add"
    case edit = "pencil", delete = "delete_3", undo = "corner_up_left", move = "transfer", split = "scissors", bulb = "bulb_2", broom
    case deck = "book_6", newDeck = "new_folder", folder, tag, flag = "flag_3", pause, volume, play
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
