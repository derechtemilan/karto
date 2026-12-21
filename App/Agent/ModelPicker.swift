import SwiftUI

/// Verbrauch als Ring. Ab 80 Prozent in Warnfarbe.
struct UsageRing: View {
    let used: Double
    var size: CGFloat = 16
    var body: some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.14), lineWidth: 2.2)
            Circle().trim(from: 0, to: min(1, max(0.02, used))).stroke(used >= 0.8 ? Theme.warning : Theme.new, style: .init(lineWidth: 2.2, lineCap: .round)).rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
    }
}

/// Der Modellname und der Verbrauch sind getrennte Elemente in beiden Chats.
struct AgentModelLabel: View {
    let provider: Provider
    let model: AgentModel
    let effort: Effort?
    var readOnly = false

    var body: some View {
        HStack(spacing: 6) {
            ProviderLogo(provider: provider, size: 14).opacity(readOnly ? 0.65 : 1)
            Text(model.name).foregroundStyle(readOnly ? Color.secondary : Theme.ink)
            if let effort {
                Text(effort.name).foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 13)).lineLimit(1).padding(.horizontal, 8).frame(height: 28)
    }
}

struct AgentUsageButton: View {
    @Environment(Library.self) private var library
    let provider: Provider
    let model: AgentModel
    var pip = false
    private var store: AgentStore { library.agent }

    var body: some View {
        let popup: AgentStore.Popup = pip ? .pipUsage(provider, model) : .usage
        let windows = store.usage[provider.id]?.windows(for: model) ?? []
        if let most = windows.map(\.used).max() {
            Button { store.popup = store.popup == popup ? nil : popup } label: {
                UsageRing(used: most).frame(width: 28, height: 28).contentShape(.rect)
            }
            .buttonStyle(WashButtonStyle(selected: store.popup == popup, radius: 9))
            .accessibilityLabel("Verbrauch \(Int(most * 100)) Prozent")
            .tip(([model.name] + windows.map { "\($0.name) \(Int(($0.used * 100).rounded())) %" }).joined(separator: ", "))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { store.popupAnchors[popup] = $0 }
            .onDisappear {
                if store.popup == popup { store.popup = nil }
                store.popupAnchors[popup] = nil
            }
            .id(popup)
        }
    }
}

/// Einzelheiten zum Verbrauch eines Anbieters.
struct UsageList: View {
    let windows: [Usage.Window]
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(windows) { window in
                let tint = window.used >= 0.8 ? Theme.warning : Theme.new
                VStack(spacing: 7) {
                    HStack(spacing: 10) {
                        Text(window.title).font(.system(size: 13))
                        Spacer(minLength: 4)
                        if let text = window.resetText { Text(text).font(.system(size: 12.5)).foregroundStyle(.secondary) }
                        Text(window.used, format: .percent.precision(.fractionLength(0))).font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(window.used >= 0.8 ? Theme.warning : .primary).frame(minWidth: 34, alignment: .trailing)
                    }
                    .lineLimit(1)
                    GeometryReader { box in
                        Capsule().fill(.primary.opacity(0.09)).overlay(alignment: .leading) { Capsule().fill(tint).frame(width: max(4, box.size.width * min(1, window.used))) }
                    }.frame(height: 4)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Fenster über der Zeile mit dem Modell: Modellauswahl oder Verbrauch. So groß wie ihr Inhalt.
struct AgentPopupLayer: View {
    @Environment(Library.self) private var library
    @State private var size = CGSize.zero
    private var store: AgentStore { library.agent }
    var body: some View {
        if let popup = store.popup {
            GeometryReader { box in
                let origin = box.frame(in: .global).origin, anchor = (store.popupAnchors[popup] ?? .zero).offsetBy(dx: -origin.x, dy: -origin.y)
                let x = min(max(8, anchor.maxX - size.width), box.size.width - size.width - 8), y = max(8, anchor.minY - size.height - 6)
                ZStack(alignment: .topLeading) {
                    Color.clear.contentShape(.rect)
                    Group {
                        switch popup {
                        case .model: ModelPicker()
                        case .usage: UsagePanel(provider: store.provider, model: store.model(for: store.provider))
                        case .pipUsage(let provider, let model): UsagePanel(provider: provider, model: model)
                        case .pipModel:
                            if let selection = store.pipSelection { PipModelPicker(selection: selection) }
                        }
                    }
                        .background(Theme.menu).clipShape(.rect(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.1)))
                        .shadow(color: .black.opacity(0.28), radius: 18, y: 8)
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                        .offset(x: x, y: y)
                        .onChange(of: CGRect(origin: .init(x: x + origin.x, y: y + origin.y), size: size), initial: true) { store.popupFrame = $1 }
                        .opacity(size == .zero ? 0 : 1)
                        .task { await store.refreshUsage(olderThan: 120) }
                }
            }
        }
    }
}

/// Verbrauch des gewählten Anbieters, geöffnet über den Ring.
private struct UsagePanel: View {
    let provider: Provider
    let model: AgentModel
    @Environment(Library.self) private var library
    private var store: AgentStore { library.agent }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                ProviderLogo(provider: provider, size: 16)
                Text(provider.name).font(.system(size: 13, weight: .medium))
                if case .yes(let plan) = store.status[provider.id]?.login, !plan.isEmpty, plan.count < 12 { Text(plan).font(.system(size: 13)).foregroundStyle(.secondary) }
                Spacer(minLength: 8)
                Button { store.popup = nil; library.settingsPage = .agent; library.go(.settings) } label: {
                    HStack(spacing: 2) { Text("Alle anzeigen").font(.system(size: 12.5)); Icon(.right, size: 16) }.foregroundStyle(.secondary).padding(.leading, 9).padding(.trailing, 4).frame(height: 28)
                }
                .buttonStyle(WashButtonStyle(radius: 9))
            }
            .padding(.leading, 16).padding(.trailing, 7).frame(height: 42)
            Color.primary.opacity(0.1).frame(height: 1)
            UsageList(windows: store.usage[provider.id]?.windows(for: model) ?? []).padding(16)
        }
        .frame(width: 330)
    }
}

private struct ProviderTabs: View {
    let providers: [Provider]
    @Binding var shown: Provider

    var body: some View {
        HStack(spacing: 2) {
            ForEach(providers) { provider in
                Button { shown = provider } label: {
                    HStack(spacing: 7) {
                        ProviderLogo(provider: provider, size: 16)
                        Text(provider.name).font(.system(size: 13, weight: shown.id == provider.id ? .medium : .regular)).lineLimit(1)
                    }
                    .padding(.horizontal, providers.count > 3 ? 6 : 10).frame(height: 32)
                }
                .buttonStyle(WashButtonStyle(selected: shown.id == provider.id, radius: 10))
            }
            Spacer(minLength: 0)
        }.padding(6)
    }
}

private struct ModelPicker: View {
    @Environment(Library.self) private var library
    @State private var shown = Provider.claude
    private var store: AgentStore { library.agent }
    private var line: some View { Color.primary.opacity(0.1) }

    var body: some View {
        let models = store.models(of: shown), current = store.model(for: shown), active = store.provider.id == shown.id
        VStack(spacing: 0) {
            if store.available.count > 1 {
                ProviderTabs(providers: store.available, shown: $shown)
                line.frame(height: 1)
            }
            HStack(alignment: .top, spacing: 0) {
                column(L("Modell")) {
                    ForEach(Array(models.enumerated()), id: \.element.id) { i, model in
                        row(model.name, keys: i < 9 ? "⌘\(i + 1)" : "", checked: active && model.id == current.id) {
                            store.provider = shown; store.set(model, for: shown); store.popup = nil; library.composing += 1
                        }
                        .keyboardShortcut(i < 9 ? KeyboardShortcut(KeyEquivalent(Character("\(i + 1)"))) : nil)
                    }
                }
                .frame(width: 216)
                line.frame(width: 1)
                column(L("Denkaufwand")) {
                    ForEach(current.efforts.isEmpty ? [.medium] : current.efforts) { effort in row(effort.name, checked: active && store.effort == effort) { store.provider = shown; store.effort = effort } }
                }
                .frame(width: 168)
            }
            .fixedSize(horizontal: false, vertical: true)
            line.frame(height: 1)
            HStack(spacing: 14) {
                ForEach(Array((store.usage[shown.id]?.windows(for: current) ?? []).prefix(2))) { window in
                    HStack(spacing: 7) {
                        UsageRing(used: window.used, size: 14)
                        Text("\(window.name) \(window.used.formatted(.percent.precision(.fractionLength(0))))").font(.system(size: 12.5)).foregroundStyle(.secondary)
                    }
                    .tipIf(window.resetText ?? "")
                }
                Spacer(minLength: 0)
                IconButton(.settings, L("Anbieter einrichten"), size: 16) { store.popup = nil; library.settingsPage = .agent; library.go(.settings) }
            }
            .padding(.leading, 16).padding(.trailing, 6).frame(height: 42)
        }
        .frame(width: 385)
        .onAppear { shown = store.available.contains(store.provider) ? store.provider : store.available.first ?? .claude }
    }

    private func column(_ title: String, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 10).frame(height: 28)
            rows()
        }
        .padding(6)
    }
    private func row(_ title: String, keys: String = "", checked: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title).font(.system(size: 13.5)).lineLimit(1)
                Spacer(minLength: 4)
                if checked { Icon(.check, size: 16) } else if !keys.isEmpty { Text(keys).font(.system(size: 11.5)).foregroundStyle(.tertiary) }
            }
            .padding(.horizontal, 10).frame(height: 34)
        }
        .buttonStyle(WashButtonStyle(radius: 9)).accessibilityAddTraits(checked ? .isSelected : [])
    }
}

/// Pips Modell gilt nur für die Regel des Stapels. Die Auswahl im laufenden Chat bleibt unberührt.
struct PipModelPicker: View {
    @Environment(Library.self) private var library
    @Binding var selection: String
    @State private var shown = Provider.claude
    private var store: AgentStore { library.agent }
    private var providers: [Provider] { store.available }
    private var options: [PipModel] {
        let choices = PipModel.choices(store)
        return store.models(of: shown).compactMap { model in
            choices.first { $0.provider.id == shown.id && $0.model.id == model.id }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { select("") } label: {
                HStack(spacing: 9) {
                    Icon(.move, size: 16)
                    Text("Automatisch").font(.system(size: 13.5, weight: .medium))
                    Spacer()
                    Text("Nach Verfügbarkeit").font(.system(size: 12)).foregroundStyle(.secondary)
                    if selection.isEmpty { Icon(.check, size: 16) }
                }.padding(.horizontal, 10).frame(height: 34)
            }
            .buttonStyle(WashButtonStyle(radius: 9)).padding(6)
            Hairline()
            if !providers.isEmpty {
                ProviderTabs(providers: providers, shown: $shown)
                Hairline()
                let items = options
                ScrollView {
                    VStack(spacing: 1) {
                        ForEach(items) { item in
                            Button { select(item.id) } label: {
                                HStack(spacing: 8) {
                                    Text(item.model.name).font(.system(size: 13.5)).lineLimit(1)
                                    Spacer(minLength: 4)
                                    if let used = item.used {
                                        UsageRing(used: used, size: 13)
                                        Text(used, format: .percent.precision(.fractionLength(0)))
                                            .font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
                                    }
                                    Icon(.check, size: 16).opacity(selection == item.id ? 1 : 0)
                                }.padding(.horizontal, 10).frame(height: 34)
                            }
                            .buttonStyle(WashButtonStyle(radius: 9))
                            .accessibilityAddTraits(selection == item.id ? .isSelected : [])
                        }
                    }.padding(6)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: CGFloat(min(6, items.count) * 35 + 12))
            } else {
                Text(store.checking ? L("Anbieter werden geprüft") : L("Kein Anbieter bereit"))
                    .font(.system(size: 13)).foregroundStyle(.secondary).padding(16)
            }
        }
        .frame(width: 392)
        .onAppear {
            let selected = providers.first { selection.hasPrefix($0.id + ":") }
            shown = selected ?? providers.first { $0.id == store.provider.id } ?? providers.first ?? .claude
        }
        .onChange(of: providers) {
            if !providers.contains(shown), let first = providers.first { shown = first }
        }
    }

    private func select(_ id: String) {
        selection = id
        store.popup = nil
    }
}
