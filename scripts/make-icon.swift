import AppKit
// Zeichnet das App-Symbol: zwei Karten auf grünem Grund.
let out = CommandLine.arguments[1]
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ h: Int, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: space, components: [CGFloat(h >> 16 & 255) / 255, CGFloat(h >> 8 & 255) / 255, CGFloat(h & 255) / 255, a])! }
for px in [16, 32, 64, 128, 256, 512, 1024] {
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    c.addPath(CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)); c.clip()
    c.drawLinearGradient(CGGradient(colorsSpace: space, colors: [color(0x2A9470), color(0x155C44)] as CFArray, locations: nil)!, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    func card(_ angle: CGFloat, _ dx: CGFloat, _ dy: CGFloat, _ fill: CGColor) {
        c.saveGState(); c.translateBy(x: 512 + dx, y: 512 + dy); c.rotate(by: angle * .pi / 180)
        c.setShadow(offset: CGSize(width: 0, height: -10 * CGFloat(px) / 1024), blur: 34 * CGFloat(px) / 1024, color: color(0x06281D, 0.35))
        c.setFillColor(fill); c.addPath(CGPath(roundedRect: CGRect(x: -165, y: -225, width: 330, height: 450), cornerWidth: 52, cornerHeight: 52, transform: nil)); c.fillPath(); c.restoreGState()
    }
    card(14, -62, 6, color(0x8FD0B7)); card(-8, 44, -4, color(0xFFFFFF))
    let image = NSBitmapImageRep(cgImage: c.makeImage()!)
    try! image.representation(using: .png, properties: [:])!.write(to: URL(filePath: "\(out)/icon_\(px).png"))
}
