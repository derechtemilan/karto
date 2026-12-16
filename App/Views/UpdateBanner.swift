import SwiftUI

/// Meldet eine neue Version über dem Profil. Ist sie geladen, startet ein Klick Karto neu.
struct UpdateBanner: View {
    private let updater = Updater.shared
    var body: some View {
        switch updater.phase {
        case .ready(let release, _): UpdateCard(version: release.version, titles: [L("Neu starten, um zu aktualisieren"), L("Neu starten")]) { updater.restart() }
        // Das Laden im Hintergrund hat nicht geklappt. Der Dialog sagt beim nächsten Versuch, warum.
        case .found(let release): UpdateCard(version: release.version, titles: [L("Update auf \(release.version)")]) { updater.open() }
        default: EmptyView()
        }
    }
}

/// Die Landschaft der Website, bei Tag oder Nacht. Die Versionsnummer geht hinter den Hügeln auf.
private struct UpdateCard: View {
    let version: String
    /// Der erste Text, der in die Breite passt.
    let titles: [String]
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var risen = false
    @State private var hover = false

    private static let height: CGFloat = 115
    /// Dieselbe Schrift wie die Überschriften auf der Website und dem iPhone.
    private static let font: String = {
        if let url = Bundle.karto.url(forResource: "Lora-Bold", withExtension: "ttf") { CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) }
        return "Lora-Bold"
    }()
    /// Nummern wie 1.10 oder 1.2.1 sind kleiner und stehen weiter links, damit sie nicht in die Sonne laufen.
    private var long: Bool { version.count > 3 }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                scene
                HStack(spacing: 8) {
                    ViewThatFits(in: .horizontal) { ForEach(titles, id: \.self) { Text($0).fixedSize() } }
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                    Spacer(minLength: 4)
                    Icon(.back, size: 16).scaleEffect(x: -1).foregroundStyle(Theme.ink).offset(x: hover && !still ? 2 : 0)
                }
                .padding(.horizontal, 12).frame(height: 38)
            }
            .background(Theme.sideWash(hover: hover)).background(Theme.field)
            .clipShape(.rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.1)) }
            .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .onHover { over in withAnimation(.easeOut(duration: 0.25)) { hover = over } }
        .onAppear { withAnimation(still ? nil : .spring(duration: 1.1, bounce: 0.2).delay(0.25)) { risen = true } }
        .accessibilityElement().accessibilityLabel("\(titles[0]), Karto \(version)").accessibilityAddTraits(.isButton).accessibilityAction(.default, action)
    }

    private var scene: some View {
        Color.clear.frame(height: Self.height)
            .overlay { Image("UpdateHimmel", bundle: .karto) }
            .overlay(alignment: .bottom) {
                Text(version).font(.custom(Self.font, fixedSize: long ? 62 : 78)).lineLimit(1).minimumScaleFactor(0.5).frame(maxWidth: 142)
                    .foregroundStyle(scheme == .dark ? Color(red: 0.98, green: 0.97, blue: 0.89) : Color(red: 0.07, green: 0.32, blue: 0.23))
                    // Nur der Fuß steckt im Hügel. Der Punkt muss zu sehen sein, sonst liest sich 1.2 wie 12.
                    .offset(x: long ? -22 : 0, y: !risen ? 80 : (scheme == .dark ? -5 : -11) - (long ? 6 : 0) - (hover && !still ? 4 : 0))
            }
            .overlay { Image("UpdateHuegel", bundle: .karto) }
            .clipped()
    }
}
