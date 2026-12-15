import SwiftUI

/// Farbiges Blatt je Dateiart, damit man Unterlagen auf einen Blick unterscheidet.
struct FileIcon: View {
    let ext: String
    var size: CGFloat = 22

    private enum Mark { case word(String), lines, slide, picture, code }
    private var look: (top: Color, bottom: Color, fold: Color, mark: Mark) {
        func c(_ hex: UInt32) -> Color { Color(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
        switch ext.lowercased() {
        case "pdf": return (c(0xE5534B), c(0xB93A5B), c(0xFFB199), .word("PDF"))
        case "pptx", "ppt", "key": return (c(0xF0A33A), c(0xC97716), c(0xFFDD9B), .slide)
        case "docx", "doc", "rtf", "odt": return (c(0x3F8CFF), c(0x1F5AD6), c(0xA9CBFF), .lines)
        case "md", "markdown": return (c(0x8B93A3), c(0x5E6675), c(0xD3D8E2), .word("MD"))
        case "tex": return (c(0x2FA7A0), c(0x1B7A80), c(0xA5E5DC), .word("TEX"))
        case "html", "htm": return (c(0x2FA7A0), c(0x1B7A80), c(0xA5E5DC), .code)
        case _ where ShelfReader.images.contains(ext.lowercased()): return (c(0xA06BF0), c(0x7440CC), c(0xDCC4FF), .picture)
        default: return (c(0x8B93A3), c(0x5E6675), c(0xD3D8E2), .lines)
        }
    }

    var body: some View {
        let look = look, width = size * 0.82
        ZStack {
            Sheet().fill(LinearGradient(colors: [look.top, look.bottom], startPoint: .top, endPoint: .bottom))
            Fold().fill(look.fold)
            mark(look.mark, width).foregroundStyle(.white).frame(width: width * 0.78, height: size * 0.5).offset(y: size * 0.12)
        }
        .frame(width: width, height: size).accessibilityHidden(true)
    }

    @ViewBuilder private func mark(_ mark: Mark, _ width: CGFloat) -> some View {
        switch mark {
        case .word(let text): Text(text).font(.system(size: size * (text.count > 2 ? 0.27 : 0.32), weight: .heavy, design: .rounded)).fixedSize()
        case .lines:
            VStack(alignment: .leading, spacing: size * 0.085) {
                ForEach([0.6, 0.6, 0.38], id: \.self) { Capsule().frame(width: width * $0, height: max(1, size * 0.065)) }
            }
        case .slide: RoundedRectangle(cornerRadius: size * 0.06).strokeBorder(lineWidth: max(1, size * 0.065)).frame(width: width * 0.62, height: size * 0.32)
        case .picture: Icon(.picture, size: size * 0.5)
        case .code: Text("</>").font(.system(size: size * 0.28, weight: .heavy, design: .rounded)).fixedSize()
        }
    }

    private static func corner(_ rect: CGRect) -> CGFloat { rect.width * 0.36 }
    /// Blatt mit abgeschnittener Ecke oben rechts.
    private struct Sheet: Shape {
        func path(in r: CGRect) -> Path {
            let cut = corner(r), radius = r.width * 0.2
            return Path { p in
                p.move(to: .init(x: r.minX + radius, y: r.minY))
                p.addLine(to: .init(x: r.maxX - cut, y: r.minY)); p.addLine(to: .init(x: r.maxX, y: r.minY + cut))
                p.addArc(tangent1End: .init(x: r.maxX, y: r.maxY), tangent2End: .init(x: r.minX, y: r.maxY), radius: radius)
                p.addArc(tangent1End: .init(x: r.minX, y: r.maxY), tangent2End: .init(x: r.minX, y: r.minY), radius: radius)
                p.addArc(tangent1End: .init(x: r.minX, y: r.minY), tangent2End: .init(x: r.maxX, y: r.minY), radius: radius)
                p.closeSubpath()
            }
        }
    }
    private struct Fold: Shape {
        func path(in r: CGRect) -> Path {
            let cut = corner(r)
            return Path { p in
                p.move(to: .init(x: r.maxX - cut, y: r.minY)); p.addLine(to: .init(x: r.maxX, y: r.minY + cut))
                p.addLine(to: .init(x: r.maxX - cut * 0.7, y: r.minY + cut))
                p.addQuadCurve(to: .init(x: r.maxX - cut, y: r.minY + cut * 0.7), control: .init(x: r.maxX - cut, y: r.minY + cut))
                p.closeSubpath()
            }
        }
    }
}
