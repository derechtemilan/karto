import SwiftUI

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
                    // Die kräftigere Schrift ist breiter. Ihr Platz ist immer reserviert, sonst ruckelt der Umschalter beim Wechsel.
                    Text(name).font(.system(size: 12.5, weight: .medium)).hidden()
                        .overlay { Text(name).font(.system(size: 12.5, weight: selection == value ? .medium : .regular)).fixedSize() }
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
            step(.minus, L("Weniger"), -1)
            TextField(name, value: Binding(get: { value }, set: { value = min(max($0, range.lowerBound), range.upperBound) }), format: .number.grouping(.never))
                .textFieldStyle(.plain).font(.system(size: 14, weight: .medium)).multilineTextAlignment(.center).frame(width: 56)
            step(.add, L("Mehr"), 1)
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
            cell(new, Theme.new, L("neu")); cell(learn, Theme.learn, L("lernen")); cell(due, Theme.due, L("fällig"))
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
    var leadingAction = false
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 17, weight: .semibold)).padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 14)
            content
            HStack(spacing: 8) {
                if !leadingAction { Spacer() }
                footer
            }.padding(.horizontal, 22).padding(.vertical, 18)
        }
        .frame(width: width)
    }
}
