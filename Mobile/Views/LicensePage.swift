import SwiftUI

enum Website {
    private static let home = URL(string: "https://hellokarto.app")!
    static let support = home.appending(path: Language.current == "de" ? "support" : "en/support")
    static let source = URL(string: "https://github.com/derechtemilan/karto")!
    static let privacy = home.appending(path: Language.current == "de" ? "datenschutz" : "en/privacy")
}

/// Nur unsere eigenen Lizenzen. Die Texte der fremden Bausteine stehen in den iOS-Einstellungen unter Karto, siehe scripts/lizenzen.py.
struct LicensePage: View {
    var body: some View {
        List {
            Link(destination: Website.source) { LabeledContent { Text("AGPL 3.0").foregroundStyle(Color.secondary) } label: { Text("Karto").foregroundStyle(Color.primary) } }
            LabeledContent("KartoCore") { Text("MIT") }
        }
        .navigationTitle("Lizenzen").navigationBarTitleDisplayMode(.inline)
    }
}
