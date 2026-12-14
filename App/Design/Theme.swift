import SwiftUI

enum Theme {
    static let accent = Color("AccentColor")
    static let canvas = Color("Canvas")
    static let surface = Color("Surface")
    static let line = Color("Line")
    static let new = Color("CountNew")
    static let learn = Color("CountLearn")
    static let due = Color("AccentColor")
    static let radius: CGFloat = 12
    static let gutter: CGFloat = 32
    static let flags: [Color] = [.clear, .red, .orange, .green, .blue, .pink, .teal, .purple]
    static let flagNames = ["Keine", "Rot", "Orange", "Grün", "Blau", "Rosa", "Türkis", "Lila"]
}

/// MingCute-Symbole für Karto-eigene Begriffe. Standardaktionen nutzen SF Symbols.
enum Glyph: String {
    case today = "home_4", cards = "layers", stats = "chart_bar", agent = "sparkles"
    case tag, fire, flash, time, target, inbox, history, picture = "pic", edit = "edit_2"
    case noteTypes = "classify_2", done = "celebrate", cloze = "braces", settings = "settings_3"
    case user = "user_3", cloud, deck = "book_6", memory = "brain", keyboard, palette, box, calendar

    func name(filled: Bool) -> String { "Icons/\(rawValue)_\(filled ? "fill" : "line")" }
}

struct Icon: View {
    let glyph: Glyph
    var size: CGFloat = 18
    var filled = false

    init(_ glyph: Glyph, size: CGFloat = 18, filled: Bool = false) {
        self.glyph = glyph; self.size = size; self.filled = filled
    }

    var body: some View {
        Image(glyph.name(filled: filled))
            .resizable().scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Hauptaktion: neutrale Kapsel in Textfarbe, damit Grün den Daten vorbehalten bleibt.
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
                .padding(.horizontal, large ? 26 : 16)
                .frame(height: large ? 44 : 30)
                .background(.primary.opacity(configuration.isPressed ? 0.72 : hover ? 0.86 : 0.96), in: .capsule)
                .opacity(enabled ? 1 : 0.28)
                .contentShape(.capsule)
                .onHover { hover = $0 }
                .animation(.easeOut(duration: 0.12), value: hover)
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
                .animation(.easeOut(duration: 0.12), value: hover)
        }
    }
}

/// Ein Feld der Bewertungsleiste.
struct RatingButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

    private struct Face: View {
        let configuration: Configuration
        @State private var hover = false
        var body: some View {
            configuration.label
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.primary.opacity(configuration.isPressed ? 0.14 : hover ? 0.08 : 0), in: .capsule)
                .contentShape(.capsule)
                .onHover { hover = $0 }
                .animation(.easeOut(duration: 0.12), value: hover)
        }
    }
}

struct Panel<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: .rect(cornerRadius: Theme.radius))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.line))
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
            .foregroundStyle(n == 0 ? AnyShapeStyle(.quaternary) : AnyShapeStyle(color))
            .frame(width: width, alignment: .trailing)
            .accessibilityLabel("\(n) \(label)")
    }
}

struct EmptyState<Actions: View>: View {
    let glyph: Glyph
    let title: String
    @ViewBuilder var actions: Actions
    var body: some View {
        VStack(spacing: 18) {
            Icon(glyph, size: 44).foregroundStyle(.tertiary)
            Text(title).font(.title3.weight(.semibold))
            HStack(spacing: 10) { actions }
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
            Text(title).font(.title2.weight(.semibold)).padding(.horizontal, 24).padding(.top, 22).padding(.bottom, 16)
            content
            HStack(spacing: 10) { Spacer(); footer }.padding(.horizontal, 24).padding(.vertical, 18)
        }
        .frame(width: width)
        .background(Theme.canvas)
    }
}
