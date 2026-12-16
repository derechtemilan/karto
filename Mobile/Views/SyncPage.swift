import SwiftUI

/// Konto › Sync: an und aus, Speicherort, Bilder und der aktuelle Stand.
struct SyncPage: View {
    @State private var asksDelete = false
    private let sync = Sync.shared

    var body: some View {
        @Bindable var sync = sync
        Form {
            Section {
                Toggle("Synchronisieren", isOn: $sync.enabled).tint(Theme.due)
                Picker("Speicherort", selection: $sync.provider) {
                    ForEach(CloudProvider.allCases) { Text($0.name).tag($0) }
                }
                if sync.provider == .googleDrive, GoogleDrive.configured {
                    if sync.google.connected {
                        LabeledContent("Google-Konto", value: sync.google.email ?? L("Verbunden"))
                        Button("Google trennen", role: .destructive) { Task { await sync.google.disconnect() } }.tint(.red)
                    } else {
                        Button("Mit Google verbinden") { Task { await sync.google.connect() } }.disabled(sync.google.busy)
                    }
                }
                Toggle("Bilder und Audio", isOn: $sync.media).tint(Theme.due)
            }
            if sync.choosing {
                Section("Welche Sammlung soll bleiben?") {
                    Button("Aus \(sync.provider.name) übernehmen") { Task { await sync.now(choice: .cloud) } }
                    Button("Dieses iPhone behalten") { Task { await sync.now(choice: .device) } }
                }
                .disabled(sync.running)
            }
            Section {
                HStack(spacing: 10) {
                    Text(sync.summary).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    if sync.running || sync.pictures != nil { ProgressView() }
                }
                Button("Jetzt synchronisieren") { Task { await sync.now() } }
                    .disabled(!sync.enabled || sync.running || sync.unavailable != nil)
            }
            Section {
                Button("Kopie in \(sync.provider.name) löschen", role: .destructive) { asksDelete = true }
                    .tint(.red).disabled(sync.running || sync.unavailable != nil)
            }
        }
        .navigationTitle("Sync").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Kopie in \(sync.provider.name) löschen?", isPresented: $asksDelete, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { Task { await sync.deleteCloudCopy() } }
        } message: { Text("Der Sync wird ausgeschaltet. Die Karten auf deinen Geräten bleiben.") }
    }
}
