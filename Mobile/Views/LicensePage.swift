import SwiftUI

enum Website {
    private static let home = URL(string: "https://hellokarto.app")!
    static let support = home.appending(path: Language.current == "de" ? "support" : "en/support")
    static let source = URL(string: "https://github.com/derechtemilan/karto")!
    static let privacy = home.appending(path: Language.current == "de" ? "datenschutz" : "en/privacy")
}

/// Offene Bausteine der App mit ihren Lizenztexten. Die Datei schreibt scripts/lizenzen.py.
struct LicensePage: View {
    struct Entry: Decodable, Identifiable { let names: [String], license: String, text: String; var id: String { license + names.joined() + text.prefix(80) } }
    static let entries: [Entry] = Bundle.main.url(forResource: "Lizenzen", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []

    var body: some View {
        List {
            Section {
                Link(destination: Website.source) { row("Karto", "AGPL 3.0") }
                row("KartoCore", "MIT")
            } footer: { Text("Karto ist freie Software. Den Quellcode darfst du lesen, ändern und weitergeben.") }
            Section("Bausteine") {
                ForEach(Self.entries) { entry in
                    NavigationLink {
                        ScrollView { Text(entry.text).font(.footnote).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding() }
                            .navigationTitle(entry.names[0]).navigationBarTitleDisplayMode(.inline)
                    } label: { row(entry.names.joined(separator: ", "), entry.license) }
                }
            }
        }
        .navigationTitle("Lizenzen").navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ name: String, _ license: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).foregroundStyle(Color.primary)
            Text(license).font(.subheadline).foregroundStyle(Color.secondary)
        }
    }
}
