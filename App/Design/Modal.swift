import AppKit
import SwiftUI

extension EnvironmentValues {
    /// Schließt den offenen Dialog.
    @Entry var closeSheet: @MainActor () -> Void = {}
}

/// Rückfrage vor etwas, das sich nicht von selbst erledigt.
struct Confirmation {
    let title: String
    var detail = ""
    let button: String
    var destructive = true
    let action: @MainActor () -> Void
}

/// Fragt einen kurzen Text ab.
struct Question {
    let title: String
    var placeholder = ""
    var text = ""
    let action: @MainActor (String) -> Void
}

/// Dialoge liegen im Fenster selbst. So passen Menüs, Hinweise und Farben zum Rest.
struct ModalLayer: View {
    @Environment(Library.self) private var library
    var body: some View {
        ZStack {
            if let sheet = library.sheet {
                panel(close: { library.sheet = nil }) { SheetContent(sheet: sheet).id(sheet.id) }
                    .disabled(library.confirmation != nil || library.question != nil || library.errorMessage != nil)
            }
            if let question = library.question {
                panel(close: { library.question = nil }) { QuestionView(question: question) }
            }
            if let confirmation = library.confirmation {
                panel(close: { library.confirmation = nil }) { ConfirmationView(confirmation: confirmation) }
            }
            if let message = library.errorMessage {
                panel(close: { library.errorMessage = nil }) {
                    SheetFrame(title: L("Das hat nicht geklappt"), width: 400) {
                        Text(message).font(.system(size: 13)).foregroundStyle(.secondary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 22)
                    } footer: { Button("OK") { library.errorMessage = nil }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction) }
                }
            }
        }
        .onChange(of: library.hasModal, initial: true) { Menus.shared.suspended = library.hasModal; Menus.shared.close() }
    }

    private func panel(close: @escaping @MainActor () -> Void, @ViewBuilder content: () -> some View) -> some View {
        ZStack {
            Color.black.opacity(0.36).contentShape(.rect).onTapGesture {}
            content()
                .background { RoundedRectangle(cornerRadius: 20).fill(Theme.canvas).shadow(color: .black.opacity(0.3), radius: 30, y: 14) }
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.primary.opacity(0.1)))
                .padding(24)
                .background { Button("") { close() }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
                .environment(\.closeSheet, close)
        }
        .accessibilityAddTraits(.isModal)
    }
}

private struct ConfirmationView: View {
    @Environment(\.closeSheet) private var close
    let confirmation: Confirmation
    var body: some View {
        SheetFrame(title: confirmation.title, width: 380) {
            if !confirmation.detail.isEmpty { Text(confirmation.detail).font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 22) }
        } footer: {
            Button("Abbrechen") { close() }.buttonStyle(QuietButtonStyle())
            Button(confirmation.button) { close(); confirmation.action() }.buttonStyle(PrimaryButtonStyle(tint: confirmation.destructive ? Theme.danger : nil)).keyboardShortcut(.defaultAction)
        }
    }
}

private struct QuestionView: View {
    @Environment(\.closeSheet) private var close
    let question: Question
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        SheetFrame(title: question.title, width: 380) {
            TextField(question.placeholder, text: $text).focused($focused).field().padding(.horizontal, 22).onSubmit(send)
        } footer: {
            Button("Abbrechen") { close() }.buttonStyle(QuietButtonStyle())
            Button("OK", action: send).buttonStyle(PrimaryButtonStyle()).disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .onAppear { text = question.text; focused = true }
    }
    private func send() {
        let clean = text.trimmingCharacters(in: .whitespaces)
        guard !clean.isEmpty else { return }
        close(); question.action(clean)
    }
}

/// Grund der Seitenleiste: Apples eigene Fläche wie in Mail und im Finder.
/// Sie nimmt den Ton des Hintergrundbilds an, zeigt aber keine Fenster, die dahinter liegen.
struct SideBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Surface() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Surface: NSView {
        private let split = NSSplitViewController()
        init() {
            super.init(frame: .init(x: 0, y: 0, width: 260, height: 600))
            let content = NSViewController(); content.view = NSView()
            let item = NSSplitViewItem(sidebarWithViewController: content)
            item.canCollapse = false; item.minimumThickness = 1; item.titlebarSeparatorStyle = .none
            split.addSplitViewItem(item)
            addSubview(split.view)
        }
        override func layout() { super.layout(); split.view.frame = bounds }
        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
