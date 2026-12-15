import SwiftUI

/// Einstellungen › Sync: an und aus, Speicherort, Bilder und der aktuelle Stand.
struct SyncPage: View {
    @Environment(Library.self) private var library
    private let sync = Sync.shared

    var body: some View {
        @Bindable var sync = sync
        SyncBlock {
            FormRow(title: L("Synchronisieren")) { switchFor($sync.enabled, L("Synchronisieren")) }
            FormRow(title: L("Speicherort")) { Switcher(options: CloudProvider.allCases.map { ($0, $0.name) }, selection: $sync.provider) }
            if sync.provider == .googleDrive, GoogleDrive.configured {
                FormRow(title: sync.google.email ?? L("Google-Konto")) {
                    if sync.google.connected {
                        Button("Trennen") { Task { await sync.google.disconnect() } }.buttonStyle(QuietButtonStyle())
                    } else {
                        Button("Verbinden") { Task { await sync.google.connect() } }.buttonStyle(PrimaryButtonStyle()).disabled(sync.google.busy)
                    }
                }
            }
            FormRow(title: L("Bilder und Audio")) { switchFor($sync.media, L("Bilder und Audio")) }
        }
        if sync.choosing { choice }
        SyncBlock(title: L("Stand")) {
            FormRow(title: sync.summary) {
                if sync.running { ProgressView().controlSize(.small) }
                Button("Jetzt synchronisieren") { Task { await sync.now() } }
                    .buttonStyle(QuietButtonStyle()).disabled(!sync.enabled || sync.running || sync.unavailable != nil)
            }
            FormRow(title: L("Kopie in \(sync.provider.name)")) {
                Button("Löschen") {
                    library.confirmation = Confirmation(title: L("Kopie in \(sync.provider.name) löschen?"), detail: L("Der Sync wird ausgeschaltet. Die Karten auf deinen Geräten bleiben."), button: L("Löschen")) {
                        Task { await sync.deleteCloudCopy() }
                    }
                }
                .buttonStyle(QuietButtonStyle()).disabled(sync.running || sync.unavailable != nil)
            }
        }
    }

    /// Erster Sync mit zwei verschiedenen Sammlungen: eine davon bleibt.
    private var choice: some View {
        SyncBlock(title: L("Welche Sammlung soll bleiben?")) {
            FormRow(title: L("Die Sammlung in \(sync.provider.name) ersetzt die auf diesem Mac")) {
                Button("Cloud übernehmen") { Task { await sync.now(choice: .cloud) } }.buttonStyle(QuietButtonStyle()).disabled(sync.running)
            }
            FormRow(title: L("Die Sammlung dieses Macs ersetzt die in \(sync.provider.name)")) {
                Button("Mac behalten") { Task { await sync.now(choice: .device) } }.buttonStyle(QuietButtonStyle()).disabled(sync.running)
            }
        }
    }

    private func switchFor(_ value: Binding<Bool>, _ title: String) -> some View {
        Toggle(title, isOn: value).labelsHidden().toggleStyle(.switch).controlSize(.small).tint(Theme.accent)
    }
}

private struct SyncBlock<Content: View>: View {
    var title = ""
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !title.isEmpty { Text(title).font(.system(size: 14, weight: .medium)).padding(.leading, 2) }
            RowPanel { content }
        }
    }
}
