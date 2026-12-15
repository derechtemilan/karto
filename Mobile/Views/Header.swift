import CoreText
import SwiftUI

/// Kopfzeile der drei Tabs. Titel überall gleich groß, gleich hoch und an derselben Kante.
struct Header<Trailing: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                HeaderTitle(text: title)
                Spacer(minLength: 8)
                trailing
            }
            if let subtitle { HeaderSubtitle(text: subtitle) }
        }
        .modifier(HeaderSpace())
    }
}

extension Header where Trailing == EmptyView {
    init(_ title: String) { self.init(title: title) { EmptyView() } }
}

struct HeaderTitle: View {
    let text: String
    /// So hoch wie die runden Knöpfe daneben, damit der Titel mit und ohne Knöpfe gleich steht.
    static let row: CGFloat = 46
    /// Platz, den die Unterzeile unter dem Titel einnimmt.
    static let subline: CGFloat = 14
    var body: some View {
        Text(text).font(.display(30, relativeTo: .title)).lineLimit(1).minimumScaleFactor(0.7)
            .frame(height: Self.row).accessibilityAddTraits(.isHeader)
    }
}

struct HeaderSpace: ViewModifier {
    func body(content: Content) -> some View { content.padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 10) }
}

struct HeaderSubtitle: View {
    let text: String
    var body: some View {
        Text(text).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            .frame(height: HeaderTitle.subline + 2).padding(.top, -2)
    }
}

extension Font {
    /// Lora für große Überschriften. Wächst mit der Textgröße des Systems.
    static func display(_ size: CGFloat, relativeTo style: Font.TextStyle) -> Font {
        _ = Self.registered
        return .custom("Lora-Bold", size: size, relativeTo: style)
    }
    private static let registered: Void = {
        guard let url = Bundle.main.url(forResource: "Lora-Bold", withExtension: "ttf") else { return }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }()
}
