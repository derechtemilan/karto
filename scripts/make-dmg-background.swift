import AppKit
// Zeichnet den Hintergrund des Installationsfensters, einfach und doppelt aufgelöst.
// Aufruf: swift scripts/make-dmg-background.swift <Ordner>
//
// Das Bild ist größer als das Fenster (600 × 380). Unten ragt eine Lernkarte herein, man sieht nur die Frage.
// Wer das Fenster größer zieht, findet die Antwort.
let out = CommandLine.arguments[1]
let size = CGSize(width: 1400, height: 900)
func color(_ h: Int, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }

func card(_ x: CGFloat, _ y: CGFloat, _ angle: CGFloat, _ size: CGSize, fill: NSColor, line: NSColor, shadow: CGFloat = 0, content: () -> Void = {}) {
    NSGraphicsContext.saveGraphicsState()
    let move = NSAffineTransform(); move.translateX(by: x, yBy: y); move.rotate(byDegrees: angle); move.concat()
    let path = NSBezierPath(roundedRect: .init(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height), xRadius: 20, yRadius: 20)
    NSGraphicsContext.saveGraphicsState()
    if shadow > 0 { let s = NSShadow(); s.shadowColor = color(0x0B3B2A, shadow); s.shadowBlurRadius = 18; s.shadowOffset = .init(width: 0, height: -3); s.set() }
    fill.setFill(); path.fill()
    NSGraphicsContext.restoreGraphicsState()
    line.setStroke(); path.lineWidth = 1; path.stroke()
    content()
    NSGraphicsContext.restoreGraphicsState()
}

func text(_ string: String, y: CGFloat, size: CGFloat, weight: NSFont.Weight = .regular, _ color: NSColor, serif: Bool = true) {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    let font = serif ? base.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: size) } ?? base : base
    let line = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color])
    line.draw(at: .init(x: -line.size().width / 2, y: y))
}

for scale in [1, 2] {
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!.retagging(with: .sRGB)!
    image.size = size
    // Ursprung oben links, wie im Finder.
    let base = NSGraphicsContext(bitmapImageRep: image)!
    base.cgContext.translateBy(x: 0, y: size.height); base.cgContext.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: base.cgContext, flipped: true)

    NSGradient(colors: [color(0xFFFFFF), color(0xE9F3EE), color(0xE2EFE8)], atLocations: [0, 0.45, 1], colorSpace: .sRGB)!.draw(in: .init(origin: .zero, size: size), angle: 90)

    // Blasse Karten an den Rändern, Schrift und Symbole bleiben frei.
    let pale = color(0x2A9470, 0.055), edge = color(0x2A9470, 0.13), small = CGSize(width: 120, height: 164)
    card(6, 62, -18, small, fill: pale, line: edge)
    card(48, 18, 9, small, fill: pale, line: edge)
    card(598, 50, 16, small, fill: pale, line: edge)
    card(548, 4, -10, small, fill: pale, line: edge)

    // Pfeil auf Höhe der Symbole.
    let arrow = NSBezierPath(); arrow.lineWidth = 4; arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round
    arrow.move(to: .init(x: 272, y: 175)); arrow.line(to: .init(x: 328, y: 175))
    arrow.move(to: .init(x: 310, y: 157)); arrow.line(to: .init(x: 328, y: 175)); arrow.line(to: .init(x: 310, y: 193))
    color(0x1F7A5A, 0.55).setStroke(); arrow.stroke()

    // Fächer am unteren Rand. Die vordere Karte trägt die Frage, ihre Antwort liegt unter dem Fensterrand.
    let big = CGSize(width: 250, height: 250)
    card(196, 462, -15, big, fill: color(0xBFE0D2), line: color(0x2A9470, 0.22), shadow: 0.08)
    card(404, 462, 15, big, fill: color(0xBFE0D2), line: color(0x2A9470, 0.22), shadow: 0.08)
    card(248, 456, -7, big, fill: color(0xD9EEE5), line: color(0x2A9470, 0.2), shadow: 0.08)
    card(352, 456, 7, big, fill: color(0xD9EEE5), line: color(0x2A9470, 0.2), shadow: 0.08)
    card(300, 435, 0, big, fill: color(0xFFFFFF), line: color(0x2A9470, 0.18), shadow: 0.12) {
        text("Wie lernt man am besten?", y: -100, size: 16, weight: .medium, color(0x1B2B25))
        color(0x2A9470, 0.2).setFill(); NSBezierPath(rect: .init(x: -95, y: -38, width: 190, height: 1)).fill()
        text("Jeden Tag", y: -8, size: 26, weight: .semibold, color(0x1F7A5A))
        text("ein bisschen.", y: 24, size: 26, weight: .semibold, color(0x1F7A5A))
        text("Gut, 1 Tag", y: 86, size: 11, weight: .medium, color(0x1F7A5A, 0.6), serif: false)
    }
    NSGraphicsContext.current?.flushGraphics()
    try! image.representation(using: .png, properties: [:])!.write(to: URL(filePath: "\(out)/hintergrund\(scale == 2 ? "@2x" : "").png"))
}
