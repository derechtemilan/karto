import SwiftUI

struct PipHeading: View {
    static let height: CGFloat = 88
    @State private var hovered = false
    let working: Bool
    let settings: () -> Void
    var body: some View {
        Button(action: settings) {
            VStack(spacing: 0) {
                PipImage(size: 53, thinking: working)
                HStack(spacing: 2) {
                    Text("Pip").font(.system(size: 14, weight: .medium))
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                }.padding(.horizontal, 10).frame(height: 23)
                .background {
                    Capsule(style: .circular).fill(Theme.line)
                    Capsule(style: .circular).fill(Theme.surface).padding(1)
                    Capsule(style: .circular).fill(Theme.wash(hover: hovered)).padding(1)
                }
                .animation(.easeOut(duration: 0.13), value: hovered)
            }
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(L("Pip-Einstellungen"))
    }
}

struct PipComposer: View {
    @Environment(Library.self) private var library
    let deck: Int64
    private var pip: PipStore { library.pip }
    private var store: AgentStore { library.agent }
    private var busy: Bool { pip.state.jobs.contains { library.pipScope(deck, includes: $0.file.deck) && $0.question != nil && $0.error == nil } }

    var body: some View {
        let rule = pip.rule(deck)
        let draft = Binding(get: { pip.drafts[deck] ?? PipStore.Draft() }, set: { pip.drafts[deck] = $0 })
        VStack(spacing: 6) {
            if rule.value.enabled {
                AgentInput(draft: draft.text, files: draft.files, placeholder: L("Nachricht an Pip"), available: !busy, sendColor: Theme.pipBlue) {
                    pip.send(draft.wrappedValue.text, deck: deck, files: draft.wrappedValue.files)
                    pip.drafts[deck] = nil
                }
            } else {
                Button("Pip aktivieren") { library.sheet = .pip(deck) }.buttonStyle(PrimaryButtonStyle())
            }
            HStack(spacing: 2) {
                Text(library.deck(deck)?.name ?? "").lineLimit(1).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                modelInfo(rule.value.model).layoutPriority(1)
            }.font(.system(size: 13)).padding(.leading, 7)
        }
        .padding(.horizontal, 14).padding(.bottom, 10).padding(.top, 4)
    }

    @ViewBuilder private func modelInfo(_ fixed: String) -> some View {
        let options = pip.modelOptions ?? PipModel.choices(store)
        let selected = PipModel.ranked(options, fixed: fixed).first
        Group {
            if fixed.isEmpty {
                HStack(spacing: 6) {
                    Icon(.move, size: 14)
                    Text("Automatisch")
                }.foregroundStyle(.secondary).padding(.horizontal, 8).frame(height: 28)
            } else if let selected {
                AgentModelLabel(provider: selected.provider, model: selected.model,
                                effort: selected.model.efforts.isEmpty ? nil : selected.effort, readOnly: true)
            } else {
                Text("Nicht verfügbar").foregroundStyle(.secondary).padding(.horizontal, 8).frame(height: 28)
            }
        }
        .lineLimit(1)
        .tip(L("Das Modell kannst du oben über Pips Namen ändern."))
        if let selected {
            AgentUsageButton(provider: selected.provider, model: selected.model, pip: true)
        }
    }
}
