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

/// Einzelheiten zum Verbrauch eines Anbieters.
struct UsageList: View {
    let windows: [Usage.Window]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(windows) { window in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(window.name).font(.system(size: 13))
                        Spacer()
                        Text(window.used, format: .percent.precision(.fractionLength(0))).font(.system(size: 13, weight: .medium)).foregroundStyle(window.used >= 0.8 ? Theme.warning : .primary)
                    }
                    GeometryReader { box in
                        Capsule().fill(.primary.opacity(0.09)).overlay(alignment: .leading) { Capsule().fill(window.used >= 0.8 ? Theme.warning : Theme.new).frame(width: max(4, box.size.width * min(1, window.used))) }
                    }.frame(height: 5)
                    if let resets = window.resets, resets > .now { Text("Neu ab \(resets.formatted(Calendar.current.isDateInToday(resets) ? .dateTime.hour().minute() : .dateTime.weekday(.wide).hour().minute()))").font(.system(size: 12)).foregroundStyle(.secondary) }
                }
            }
        }
    }
}

/// Auswahl von Anbieter, Modell und Denkaufwand über dem Knopf. So groß wie ihr Inhalt.
struct ModelPickerLayer: View {
    @Environment(Library.self) private var library
    @State private var size = CGSize.zero
    private var store: AgentStore { library.agent }
    var body: some View {
        if store.pickingModel {
            GeometryReader { box in
                let origin = box.frame(in: .global).origin, anchor = store.pickerAnchor.offsetBy(dx: -origin.x, dy: -origin.y)
                ZStack(alignment: .topLeading) {
                    Color.black.opacity(0.001).contentShape(.rect).onTapGesture { store.pickingModel = false }
                    ModelPicker()
                        .background(Theme.menu).clipShape(.rect(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.1)))
                        .shadow(color: .black.opacity(0.28), radius: 18, y: 8)
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                        .offset(x: min(max(8, anchor.maxX - size.width), box.size.width - size.width - 8), y: max(8, anchor.minY - size.height - 6))
                        .opacity(size == .zero ? 0 : 1)
                }
            }
        }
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
                HStack(spacing: 2) {
                    ForEach(store.available) { provider in
                        Button { shown = provider } label: {
                            HStack(spacing: 7) { ProviderLogo(provider: provider, size: 16); Text(provider.name).font(.system(size: 13, weight: shown.id == provider.id ? .medium : .regular)) }.padding(.horizontal, 10).frame(height: 32)
                        }
                        .buttonStyle(WashButtonStyle(selected: shown.id == provider.id, radius: 10))
                    }
                    Spacer(minLength: 0)
                }
                .padding(6)
                line.frame(height: 1)
            }
            HStack(alignment: .top, spacing: 0) {
                column("Modell") {
                    ForEach(Array(models.enumerated()), id: \.element.id) { i, model in
                        row(model.name, keys: i < 9 ? "⌘\(i + 1)" : "", checked: active && model.id == current.id) {
                            store.provider = shown; store.set(model, for: shown); store.pickingModel = false; library.composing += 1
                        }
                        .keyboardShortcut(i < 9 ? KeyboardShortcut(KeyEquivalent(Character("\(i + 1)"))) : nil)
                    }
                }
                .frame(width: 216)
                line.frame(width: 1)
                column("Denkaufwand") {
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
                    .tipIf(window.resets.map { "Neu ab \($0.formatted(Calendar.current.isDateInToday($0) ? .dateTime.hour().minute() : .dateTime.weekday(.wide).hour().minute()))" } ?? "")
                }
                Spacer(minLength: 0)
                IconButton(.settings, "Anbieter einrichten", size: 16) { store.pickingModel = false; library.settingsPage = .agent; library.go(.settings) }
            }
            .padding(.leading, 16).padding(.trailing, 6).frame(height: 42)
        }
        .frame(width: 385)
        .onAppear { shown = store.available.contains(store.provider) ? store.provider : store.available.first ?? .claude }
        .task { await store.refreshUsage(olderThan: 120) }
        .background { Button("") { store.pickingModel = false }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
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
