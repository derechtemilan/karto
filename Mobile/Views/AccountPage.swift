import SwiftUI

/// Anmeldung mit demselben Konto wie auf dem Mac. Lernen geht auch ohne.
struct AccountPage: View {
    private let account = Account.shared
    @State private var email = ""
    @State private var password = ""
    /// false heißt anmelden, true ein neues Konto erstellen.
    @State private var fresh = false
    @State private var asksSignOut = false
    @State private var asksDelete = false
    @FocusState private var field: Field?
    private enum Field { case email, password }

    private var ready: Bool { !account.busy && !password.isEmpty && email.trimmingCharacters(in: .whitespaces).wholeMatch(of: /[^@\s]+@[^@\s]+\.[^@\s]+/) != nil }

    var body: some View {
        Group { if let session = account.session { signedIn(session) } else { form } }
            .navigationTitle(account.session == nil ? "" : "Konto").navigationBarTitleDisplayMode(.inline)
            .task { await account.check() }
            .onChange(of: account.session == nil) { password = ""; field = nil }
            .onDisappear { account.problem = nil }
    }

    private var form: some View {
        ScrollView {
            VStack(spacing: 28) {
                VStack(spacing: 16) {
                    Image("AppLogo").resizable().scaledToFit().frame(width: 76, height: 76).accessibilityHidden(true)
                    Text(fresh ? "Konto erstellen" : "Bei Karto anmelden").font(.title.weight(.semibold)).contentTransition(.opacity)
                }
                if account.google {
                    google
                    HStack(spacing: 14) { line; Text("oder").font(.subheadline).foregroundStyle(.secondary); line }
                }
                VStack(spacing: 12) {
                    TextField("E-Mail", text: $email)
                        .keyboardType(.emailAddress).textContentType(.username).submitLabel(.next).focused($field, equals: .email).onSubmit { field = .password }
                        .modifier(InputFace())
                    SecureField(fresh ? "Passwort, mindestens \(Account.shortest) Zeichen" : "Passwort", text: $password)
                        .textContentType(fresh ? .newPassword : .password).submitLabel(.go).focused($field, equals: .password).onSubmit(submit)
                        .modifier(InputFace())
                    if let problem = account.problem {
                        Text(problem).font(.subheadline).foregroundStyle(Theme.danger).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18)
                    }
                    Button(action: submit) {
                        ZStack { if account.busy { ProgressView() } else { Text(fresh ? "Erstellen" : "Anmelden") } }.font(.headline).frame(maxWidth: .infinity).frame(height: 38)
                    }
                    .buttonStyle(.glass).disabled(!ready).padding(.top, 4)
                }
                .autocorrectionDisabled().textInputAutocapitalization(.never)
                Button { withAnimation { fresh.toggle() }; account.problem = nil } label: {
                    Text(fresh ? "Ich habe schon ein Konto" : "Neues Konto erstellen").font(.subheadline.weight(.medium)).frame(minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain).foregroundStyle(.secondary)
            }
            .frame(maxWidth: 420).padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 24).frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize).scrollDismissesKeyboard(.interactively)
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private var line: some View { Color.primary.opacity(0.12).frame(height: 1) }

    /// Googles dunkle Variante, in beiden Modi gleich.
    private var google: some View {
        Button { field = nil; Task { await account.signInWithGoogle() } } label: {
            HStack(spacing: 12) {
                Image("Logos/google").resizable().scaledToFit().frame(width: 20, height: 20).accessibilityHidden(true)
                Text("Mit Google anmelden").font(.headline).foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity).frame(height: 52).contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(Color(red: 0.075, green: 0.075, blue: 0.08)).interactive(), in: .capsule)
        .disabled(account.busy)
    }

    private func signedIn(_ session: Account.Session) -> some View {
        Form {
            Section { LabeledContent("Angemeldet als", value: session.user.email ?? "") }
            Section { Button("Abmelden", role: .destructive) { asksSignOut = true }.tint(.red).disabled(account.busy) }
            Section {
                Button(role: .destructive) { account.problem = nil; asksDelete = true } label: {
                    HStack { Text("Konto löschen"); Spacer(minLength: 0); if account.busy { ProgressView() } }
                }
                .tint(.red).disabled(account.busy)
            } footer: { if let problem = account.problem { Text(problem).foregroundStyle(Theme.danger) } }
        }
        .alert("Konto löschen?", isPresented: $asksDelete) {
            Button("Löschen", role: .destructive) { Task { await account.delete() } }
            Button("Abbrechen", role: .cancel) {}
        } message: { Text("Dein Konto wird endgültig gelöscht. Deine Karten und dein Lernstand bleiben auf diesem iPhone.") }
        .confirmationDialog("Abmelden?", isPresented: $asksSignOut, titleVisibility: .visible) {
            Button("Abmelden", role: .destructive) { Task { await account.signOut() } }
        } message: { Text("Deine Karten bleiben auf diesem iPhone.") }
    }

    private func submit() {
        guard ready else { return }
        field = nil
        Task { if fresh { await account.signUp(email, password) } else { await account.signIn(email, password) } }
    }
}

private struct InputFace: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(.horizontal, 18).frame(height: 52).background(Color(uiColor: .secondarySystemGroupedBackground), in: .capsule)
    }
}
