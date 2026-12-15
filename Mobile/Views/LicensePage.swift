import SwiftUI

enum Website {
    private static let home = URL(string: "https://hellokarto.app")!
    static let support = home.appending(path: Language.current == "de" ? "support" : "en/support")
    static let privacy = home.appending(path: Language.current == "de" ? "datenschutz" : "en/privacy")
}

/// Offene Bausteine der App mit ihren Lizenztexten. Die Datei schreibt scripts/lizenzen.py.
struct LicensePage: View {
    struct Entry: Decodable, Identifiable { let names: [String], license: String, text: String; var id: String { license + names.joined() + text.prefix(80) } }
    static let entries: [Entry] = Bundle.main.url(forResource: "Lizenzen", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []

    var body: some View {
        List(Self.entries) { entry in
            NavigationLink {
                ScrollView { Text(entry.text).font(.footnote).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding() }
                    .navigationTitle(entry.names[0]).navigationBarTitleDisplayMode(.inline)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.names.joined(separator: ", "))
                    Text(entry.license).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Lizenzen").navigationBarTitleDisplayMode(.inline)
    }
}
