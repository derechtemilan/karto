import SwiftUI

/// Stapel liegen wie Karten im Wallet übereinander. Antippen holt einen nach vorn, dort beginnt das Lernen.
struct Wallet: View {
    @Environment(Library.self) private var library
    @Environment(\.accessibilityReduceMotion) private var still
    /// Stapel mit bereiten Karten, der wichtigste zuerst.
    let decks: [Deck]
    /// Wie weit die Liste oben überzogen ist. Die hinterste Karte bleibt stehen, die vorderen fächern sich nach unten auf.
    var pull: CGFloat = 0
    let open: (Int64) -> Void
    @State private var front: Int64?
    @State private var tones: [Int64: Int] = [:]

    /// Mehr würden die offene Karte vom Bildschirm schieben.
    static let limit = 5
    /// Gemeinsame Textkante der Startseite.
    static let inset: CGFloat = 20
    private static let edge: CGFloat = 56, height: CGFloat = 204
    static let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)

    /// Von hinten nach vorn.
    private var order: [Deck] {
        let back = decks.reversed().filter { $0.id != front }
        return back + decks.filter { $0.id == front }
    }

    var body: some View {
        let order = order
        stack(order)
            .modifier(Height(animatableData: CGFloat(max(0, order.count - 1)) * Self.edge + (decks.isEmpty ? 150 : Self.height)))
            // Die Liste verkleinert ihre Zeile sofort und setzt den Inhalt mittig. Ohne Anheften oben rutschten die Karten beim Archivieren kurz in den Titel.
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
            .sensoryFeedback(.selection, trigger: front)
            .onChange(of: decks.map(\.id), initial: true) { _, ids in
                // Wer schon da war, behält seinen Ton. Neue bekommen einen freien.
                var next = tones.filter { ids.contains($0.key) }
                for id in ids.sorted() where next[id] == nil { next[id] = Self.tones.indices.first { !next.values.contains($0) } ?? 0 }
                tones = next
            }
    }

    private func stack(_ order: [Deck]) -> some View {
        ZStack(alignment: .top) {
            // Feste Reihenfolge der Ansichten, nur Platz und Ebene ändern sich. So gleiten die Karten.
            ForEach(decks) { deck in
                let place = order.firstIndex(of: deck) ?? 0
                card(deck, isFront: place == order.count - 1)
                    .offset(y: CGFloat(place) * Self.edge + spread(place, of: order.count)).zIndex(Double(place))
                    .transition(.opacity)
            }
            if decks.isEmpty { done }
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private func card(_ deck: Deck, isFront: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text(deck.name).font(isFront ? .display(22, relativeTo: .title3) : .display(18, relativeTo: .headline)).lineLimit(1)
                Spacer(minLength: 8)
                // Das Symbol hat innen Luft. Ohne Ausgleich stünde der Pfeil links neben der Kante der Zahlen.
                if isFront { Icon(.right, size: 22).opacity(0.4).padding(.trailing, -7) } else { Text(deck.ready, format: .number).font(.headline.monospacedDigit()) }
            }
            .frame(height: Self.edge)
            // Halten öffnet das Menü. `contextMenu` bleibt im Kopf einer Liste ohne Wirkung.
            .overlay {
                Menu { ArchiveButton(deck: deck) } label: { Color.clear.contentShape(.rect) } primaryAction: { tap(deck, isFront) }
                    .padding(.horizontal, -Self.inset).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) { figure(deck.new, L("Neu")); figure(deck.learn, Word.learning); figure(deck.due, L("Fällig")) }
                Spacer(minLength: 0)
                // Innen gilt das dunkle Aussehen, dadurch ist der Knopf weiß.
                // Nur vorn. Auf den hinteren Karten würde beim Aufziehen bloß ein Streifen davon hervorschauen.
                MainButton(L("Jetzt lernen")) { library.study(deck.id) }.opacity(isFront ? 1 : 0)
            }
            .opacity(isFront ? 1 : reveal).allowsHitTesting(isFront).accessibilityHidden(!isFront)
        }
        .padding(.horizontal, Self.inset).padding(.bottom, 18)
        .frame(height: Self.height, alignment: .top)
        .foregroundStyle(.white)
        .background(tone(deck), in: Self.shape)
        .overlay { Self.shape.strokeBorder(.white.opacity(0.14), lineWidth: 0.5) }
        .contentShape(Self.shape)
        .onTapGesture { tap(deck, isFront) }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(deck.name), \(deck.ready.asCards)").accessibilityAddTraits(.isButton)
        .accessibilityAction { tap(deck, isFront) }
        .accessibilityAction(named: "Archivieren") { library.toggleArchive(deck) }
    }
    private func tap(_ deck: Deck, _ isFront: Bool) {
        if isFront { open(deck.id) } else { withAnimation(still ? nil : .spring(duration: 0.45, bounce: 0.22)) { front = deck.id } }
    }

    /// Beim Aufziehen zeigen die hinteren Karten gedämpft, was auf ihnen steht.
    private var reveal: Double {
        guard pull > 0, decks.count > 1 else { return 0 }
        return min(0.55, Double(pull / CGFloat(decks.count - 1) / 70))
    }

    /// Die Liste schiebt alles um `pull` nach unten. Die hinterste Karte hält dagegen, die vorderste geht voll mit.
    private func spread(_ place: Int, of count: Int) -> CGFloat {
        guard count > 1, pull > 0 else { return 0 }
        return -pull * (1 - CGFloat(place) / CGFloat(count - 1))
    }

    private func figure(_ n: Int, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(n, format: .number).font(.title2.weight(.semibold).monospacedDigit())
            Text(name).font(.subheadline).opacity(0.75)
        }
        .opacity(n == 0 ? 0.5 : 1).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    private var done: some View {
        VStack(spacing: 12) {
            Icon(.done, size: 40)
            Text("Für heute geschafft").font(.title3.weight(.semibold))
        }
        .foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 150).background(Self.tones[0], in: Self.shape)
    }

    /// Grün aus dem Logo in fünf Tönen. Ein Stapel behält seinen Ton, egal wo er liegt.
    private static let tones: [Color] = [0x1F6650, 0x2A8565, 0x17493A, 0x2C6F66, 0x113B3B].map { Color(red: Double($0 >> 16 & 255) / 255, green: Double($0 >> 8 & 255) / 255, blue: Double($0 & 255) / 255) }
    private func tone(_ deck: Deck) -> Color { Self.tones[tones[deck.id] ?? (decks.map(\.id).sorted().firstIndex(of: deck.id) ?? 0) % Self.tones.count] }
}

/// Gibt die Höhe Bild für Bild weiter. Eine gewöhnliche Animation sähe die Liste nicht, sie rückte alles darunter sofort auf.
private struct Height: ViewModifier, Animatable {
    var animatableData: CGFloat
    func body(content: Content) -> some View { content.frame(height: animatableData, alignment: .top) }
}
