import AppKit
import SwiftUI

/// Zeichenfläche zum Abdecken von Bildbereichen – gemeinsam genutzt von „Neue Karte“ und dem Dialog „Bild abdecken“.
struct OcclusionCanvas: View {
    @Binding var url: URL?
    @Binding var image: NSImage?
    @Binding var masks: [CGRect]
    @State private var draft: CGRect?
    @State private var dropping = false
    var height: CGFloat = 380

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFit()
                    .overlay {
                        GeometryReader { box in
                            let size = box.size
                            ZStack(alignment: .topLeading) {
                                Color.clear.contentShape(.rect)
                                ForEach(Array((masks + [draft].compactMap { $0 }).enumerated()), id: \.offset) { i, r in
                                    RoundedRectangle(cornerRadius: 3).fill(Theme.accent.opacity(0.85))
                                        .overlay { Text("\(i + 1)").font(.callout.weight(.semibold)).foregroundStyle(Theme.surface) }
                                        .frame(width: r.width * size.width, height: r.height * size.height)
                                        .offset(x: r.minX * size.width, y: r.minY * size.height)
                                }
                            }
                            .gesture(DragGesture(minimumDistance: 4)
                                .onChanged { draft = Self.rect($0.startLocation, $0.location, size) }
                                .onEnded {
                                    let r = Self.rect($0.startLocation, $0.location, size); draft = nil
                                    if r.width > 0.01, r.height > 0.01 { masks.append(r) }
                                })
                        }
                    }
                    .clipShape(.rect(cornerRadius: 8))
                    .frame(maxWidth: .infinity).frame(height: height)
            } else {
                Button { pick() } label: {
                    VStack(spacing: 10) {
                        Icon(.picture, size: 32)
                        Text(L("Bild wählen oder hierher ziehen")).font(.system(size: 14, weight: .medium))
                    }
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).frame(height: height)
                    .background(dropping ? Theme.accent.opacity(0.06) : Theme.surface, in: .rect(cornerRadius: Theme.radius))
                    .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(dropping ? Theme.accent : Theme.line))
                    .contentShape(.rect)
                }.buttonStyle(.plain)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let first = urls.first else { return false }
            return load(first)
        } isTargeted: { dropping = $0 }
    }

    func pick() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK, let picked = panel.url { _ = load(picked) }
    }

    @discardableResult
    func load(_ file: URL) -> Bool {
        guard let loaded = NSImage(contentsOf: file) else { return false }
        url = file; image = loaded; masks = []
        return true
    }

    private static func rect(_ a: CGPoint, _ b: CGPoint, _ size: CGSize) -> CGRect {
        func clamp(_ v: CGFloat) -> CGFloat { min(max(v, 0), 1) }
        let x1 = clamp(a.x / size.width), x2 = clamp(b.x / size.width), y1 = clamp(a.y / size.height), y2 = clamp(b.y / size.height)
        return CGRect(x: min(x1, x2), y: min(y1, y2), width: abs(x2 - x1), height: abs(y2 - y1))
    }
}

/// Verdeckt Bereiche eines Bildes. Jeder Bereich wird eine Karte.
struct OcclusionSheet: View {
    @Environment(Library.self) private var library
    @Environment(\.closeSheet) private var dismiss
    let initialDeck: Int64?
    @State private var deck: Int64 = 1
    @State private var url: URL?
    @State private var image: NSImage?
    @State private var masks: [CGRect] = []
    @State private var header = ""
    @State private var hideAll = true

    var body: some View {
        SheetFrame(title: L("Bild abdecken"), width: 760) {
            VStack(spacing: 14) {
                OcclusionCanvas(url: $url, image: $image, masks: $masks, height: 380)
                HStack(spacing: 16) {
                    TextField("Titel", text: $header).field()
                    DeckPicker(deck: $deck)
                    Toggle("Alle verdecken", isOn: $hideAll).toggleStyle(.switch).controlSize(.small).tint(Theme.accent).font(.system(size: 13))
                }
            }.padding(.horizontal, 22)
        } footer: {
            if !masks.isEmpty { Button("Letzte entfernen") { masks.removeLast() }.buttonStyle(QuietButtonStyle()) }
            Button("Abbrechen") { dismiss() }.buttonStyle(QuietButtonStyle())
            Button(masks.count == 1 ? "1 Karte erstellen" : "\(masks.count) Karten erstellen") { save() }
                .keyboardShortcut(.defaultAction).buttonStyle(PrimaryButtonStyle()).disabled(masks.isEmpty)
        }
        .onAppear { deck = initialDeck ?? library.flatDecks.first { !$0.filtered }?.id ?? 1 }
    }

    private func save() {
        guard let url else { return }
        let done: Void? = library.addOcclusion(image: url, masks: masks, hideAll: hideAll, header: header, deck: deck)
        if done != nil { dismiss() }
    }
}
