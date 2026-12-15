import SwiftUI

/// Zeigt, was neu ist, lädt das Update und startet Karto neu.
struct UpdateSheet: View {
    @Environment(\.closeSheet) private var close
    private let updater = Updater.shared
    @State private var height: CGFloat = 0

    var body: some View {
        SheetFrame(title: L("Karto \(updater.release?.version ?? "")"), width: 420) {
            VStack(alignment: .leading, spacing: 16) {
                if let notes = updater.release?.notes, !notes.isEmpty {
                    ScrollView { Markdown(text: notes).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 } }
                        .scrollBounceBehavior(.basedOnSize).frame(height: min(height, 260))
                }
                if case .loading(_, let share) = updater.phase {
                    ProgressView(value: min(max(share, 0), 1)).tint(Theme.solid).accessibilityLabel("Update wird geladen")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22)
        } footer: {
            switch updater.phase {
            case .ready:
                Button("Später") { close() }.buttonStyle(QuietButtonStyle())
                Button("Neu starten") { updater.restart() }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            case .loading:
                Button("Im Hintergrund laden") { close() }.buttonStyle(QuietButtonStyle())
            default:
                Button("Später") { close() }.buttonStyle(QuietButtonStyle())
                Button("Laden") { updater.load() }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            }
        }
    }
}
