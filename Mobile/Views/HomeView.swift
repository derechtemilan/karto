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
            Tab("Lernen", image: Glyph.today.name(filled: page == .learn), value: .learn) { LearnView() }
            Tab("Statistik", image: Glyph.pie.name(filled: page == .stats), value: .stats) { StatsPage() }
            Tab("Konto", image: Glyph.user.name(filled: page == .profile), value: .profile) { ProfileView() }
        }
        .fullScreenCover(isPresented: Binding { library.session != nil } set: { if !$0 { library.session?.end() } }) { StudyHost() }
        .sheet(item: $flow.file) { file in ImportSheet(file: file).onDisappear { flow.drop(file) } }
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

extension Label where Title == Text, Icon == Image {
    /// Beschriftung mit einem MingCute-Symbol.
    init(_ title: String, glyph: Glyph, filled: Bool = false) { self.init(title, image: glyph.name(filled: filled)) }
}
