import SwiftUI

/// Anmelden und Konto erstellen in einem Fenster.
struct LoginSheet: View {
    @Environment(Library.self) private var library
    @Environment(\.closeSheet) private var close
    private let account = Account.shared
    @State private var creating = false
    @State private var email = ""
    @State private var password = ""
    @FocusState private var field: Field?
    private enum Field { case email, password }

    var body: some View {
        VStack(spacing: 0) {
            CardPair().accessibilityHidden(true)
            Text(creating ? "Konto erstellen" : "Bei Karto anmelden").font(.system(size: 20, weight: .semibold)).padding(.top, 20).padding(.bottom, 24)

            Button { Task { await account.signInWithGoogle(); finish() } } label: {
                HStack(spacing: 10) {
                    Image("Logos/google", bundle: .karto).resizable().frame(width: 17, height: 17).accessibilityHidden(true)
                    Text("Mit Google fortfahren")
                }
            }
            .buttonStyle(LoginButtonStyle(filled: false)).disabled(account.busy)

            HStack(spacing: 12) { Hairline(); Text("oder").font(.system(size: 12)).foregroundStyle(.secondary); Hairline() }.padding(.vertical, 18)

            VStack(spacing: 10) {
                TextField("E-Mail", text: $email).textContentType(.username).focused($field, equals: .email)
                    .modifier(LoginField(focused: field == .email)).onSubmit { field = .password }
                SecureField("Passwort", text: $password, prompt: Text(creating ? "Passwort, mindestens \(Account.shortest) Zeichen" : "Passwort"))
                    .textContentType(creating ? .newPassword : .password).focused($field, equals: .password)
                    .modifier(LoginField(focused: field == .password)).onSubmit(send)
            }
            if let problem = account.problem {
                Text(problem).font(.system(size: 12.5)).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10).padding(.leading, 2)
            }
            Button(action: send) {
                if account.busy { ProgressView().controlSize(.small) } else { Text(creating ? "Konto erstellen" : "Anmelden") }
            }
            .buttonStyle(LoginButtonStyle(filled: true)).disabled(!ready).padding(.top, 16)

            HStack(spacing: 5) {
                Text(creating ? "Schon ein Konto?" : "Noch kein Konto?").foregroundStyle(.secondary)
                Button { creating.toggle(); account.problem = nil; field = email.isEmpty ? .email : .password } label: {
                    Text(creating ? "Anmelden" : "Konto erstellen").fontWeight(.medium).contentShape(.rect)
                }
                .buttonStyle(.plain).pointerStyle(.link).disabled(account.busy)
            }
            .font(.system(size: 13)).padding(.top, 20)
        }
        .padding(.horizontal, 36).padding(.top, 34).padding(.bottom, 28)
        .frame(width: 380)
        .overlay(alignment: .topTrailing) { IconButton(.close, L("Schließen")) { close() }.padding(12) }
        .onAppear { account.problem = nil; field = .email }
    }

    private var ready: Bool { !account.busy && !password.isEmpty && email.trimmingCharacters(in: .whitespaces).wholeMatch(of: /[^@\s]+@[^@\s]+\.[^@\s]+/) != nil }
    private func send() {
        guard ready else { return }
        Task {
            if creating { await account.signUp(email, password) } else { await account.signIn(email, password) }
            finish()
        }
    }
    private func finish() {
        guard account.session != nil else { return }
        if case .login = library.sheet { close() }
        library.toast = L("Angemeldet")
    }
}

/// Die zwei Karten aus dem App-Icon, ohne Kachel.
private struct CardPair: View {
    var body: some View {
        let card = RoundedRectangle(cornerRadius: 8, style: .continuous)
        ZStack {
            card.fill(Theme.accent.opacity(0.18)).overlay { card.strokeBorder(Theme.accent.opacity(0.45), lineWidth: 1.5) }
                .frame(width: 43, height: 58).rotationEffect(.degrees(-14)).offset(x: -8, y: -1)
            card.fill(Theme.accent.gradient)
                .frame(width: 43, height: 58).rotationEffect(.degrees(8)).offset(x: 8, y: 1)
        }
        .frame(width: 84, height: 68)
    }
}

private struct LoginField: ViewModifier {
    let focused: Bool
    func body(content: Content) -> some View {
        content.textFieldStyle(.plain).font(.system(size: 14)).padding(.horizontal, 13).frame(height: 40)
            .background(.primary.opacity(0.04), in: .rect(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(focused ? 0.32 : 0.1)) }
    }
}

/// Knöpfe über die ganze Breite, gefüllt oder mit Rand.
private struct LoginButtonStyle: ButtonStyle {
    let filled: Bool
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, filled: filled) }
    private struct Face: View {
        let configuration: Configuration
        let filled: Bool
        @Environment(\.isEnabled) private var enabled
        @State private var hover = false
        var body: some View {
            configuration.label.font(.system(size: 14, weight: .medium))
                .foregroundStyle(filled ? AnyShapeStyle(Theme.canvas) : AnyShapeStyle(.primary))
                .frame(maxWidth: .infinity).frame(height: 40)
                .background(filled ? Theme.solid.opacity(configuration.isPressed ? 0.78 : hover ? 0.88 : 1) : .primary.opacity(configuration.isPressed ? 0.09 : hover ? 0.05 : 0), in: .rect(cornerRadius: 10))
                .overlay { if !filled { RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.14)) } }
                .opacity(enabled ? 1 : 0.4).contentShape(.rect).onHover { hover = $0 }
        }
    }
}
