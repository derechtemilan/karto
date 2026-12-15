import AnkiCore
import SwiftUI
import UniformTypeIdentifiers

typealias BackupRequest = Anki_Collection_CreateBackupRequest

struct HomeView: View {
    @Environment(Library.self) private var library
    @Environment(Flow.self) private var flow
    private enum Page { case learn, stats, profile }
    @State private var page = Page.learn

    private static let types = ["apkg", "colpkg"].compactMap { UTType(filenameExtension: $0) }

    var body: some View {
        @Bindable var flow = flow
        TabView(selection: $page) {
            Tab(value: .learn) { LearnView() } label: { TabLabel(L("Lernen"), .today, page == .learn) }
            Tab(value: .stats) { StatsPage() } label: { TabLabel(L("Statistik"), .pie, page == .stats) }
            Tab(value: .profile) { ProfileView() } label: { TabLabel(L("Konto"), .user, page == .profile) }
        }
        .fullScreenCover(isPresented: Binding { library.session != nil } set: { if !$0 { library.session?.end() } }) { StudyHost().scrollIndicators(.hidden) }
        .sheet(item: $flow.file) { file in ImportSheet(file: file).scrollIndicators(.hidden).onDisappear { flow.drop(file) } }
        .fileImporter(isPresented: $flow.picking, allowedContentTypes: Self.types) { result in
            if case .success(let url) = result { take(url) }
        }
        .onOpenURL { take($0) }
        .task { CardWebController.warmUp(media: library.mediaFolder) }
        .alert("Das hat nicht geklappt", isPresented: Binding { library.errorMessage != nil && library.session == nil && flow.file == nil } set: { if !$0 { library.errorMessage = nil } }) {
            Button("OK") {}
        } message: { Text(library.errorMessage ?? "") }
    }

    private func take(_ url: URL) {
        library.session?.end()
        Task { do { try await flow.take(url) } catch { library.errorMessage = error.localizedDescription } }
    }
}

/// Symbol und Name in der Tableiste. Die Leiste zeigt Bilder in ihrer eigenen Größe, darum werden sie größer gezeichnet.
private struct TabLabel: View {
    let title: String, glyph: Glyph, filled: Bool
    init(_ title: String, _ glyph: Glyph, _ filled: Bool) { self.title = title; self.glyph = glyph; self.filled = filled }
    var body: some View { Label { Text(title) } icon: { Image(uiImage: Self.image(glyph.name(filled: filled))) } }

    private static let size: CGFloat = 28
    @MainActor private static var images: [String: UIImage] = [:]
    @MainActor private static func image(_ name: String) -> UIImage {
        if let known = images[name] { return known }
        let box = CGRect(x: 0, y: 0, width: size, height: size), source = UIImage(named: name, in: .karto, with: nil)
        let drawn = UIGraphicsImageRenderer(bounds: box).image { _ in source?.draw(in: box) }.withRenderingMode(.alwaysTemplate)
        images[name] = drawn
        return drawn
    }
}

extension Label where Title == Text, Icon == Image {
    /// Beschriftung mit einem MingCute-Symbol.
    init(_ title: String, glyph: Glyph, filled: Bool = false) { self.init(title, image: glyph.name(filled: filled)) }
}
