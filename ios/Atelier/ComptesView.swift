import AtelierCore
import SwiftUI

/// Clés et jetons de l'app, test de connexion et envoi vers les secrets GitHub.
struct ComptesView: View {
    @Environment(AppModel.self) private var model
    @State private var jeton = ""
    @State private var cle = ""
    @State private var cleClaude = ""
    @State private var authCodex = ""
    @State private var voirJeton = false
    @State private var voirCle = false
    @State private var voirClaude = false
    @State private var voirCodex = false
    @State private var confirmation: String?
    @State private var confirmations = 0
    @State private var testEnCours = false
    @State private var diagnosticGitHub: (ok: Bool, message: String)?
    @State private var diagnosticGemini: (ok: Bool, message: String)?
    @State private var diagnosticClaude: (ok: Bool, message: String)?
    @State private var diagnosticCodex: (ok: Bool, message: String)?
    @State private var syncEnCours = false
    @State private var confirmerSyncSecrets = false
    @State private var erreurSync: Error?

    private var comptesModifies: Bool {
        jeton.trimmingCharacters(in: .whitespacesAndNewlines) != model.githubToken
            || cle.trimmingCharacters(in: .whitespacesAndNewlines) != model.geminiKey
            || cleClaude.trimmingCharacters(in: .whitespacesAndNewlines) != model.claudeToken
            || authCodex.trimmingCharacters(in: .whitespacesAndNewlines) != model.codexAuth
    }

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                champSecret(
                    titre: "Jeton GitHub",
                    icone: "key.fill",
                    couleur: Theme.action,
                    placeholder: "github_pat_…",
                    texte: $jeton,
                    visible: $voirJeton
                )
                champSecret(
                    titre: "Clé Gemini",
                    sousTitre: "Assistant & Antigravity",
                    icone: "sparkles",
                    couleur: Theme.agy,
                    placeholder: "AIza…",
                    texte: $cle,
                    visible: $voirCle
                )
                champSecret(
                    titre: "Jeton Claude",
                    sousTitre: "CLAUDE_CODE_OAUTH_TOKEN",
                    icone: "cpu",
                    couleur: Theme.claude,
                    placeholder: "sk-ant-oat…",
                    texte: $cleClaude,
                    visible: $voirClaude
                )
                champSecret(
                    titre: "Auth Codex",
                    sousTitre: "CODEX_AUTH_JSON (optionnel)",
                    icone: "terminal",
                    couleur: Theme.codex,
                    placeholder: "Base64 de ~/.codex/auth.json",
                    texte: $authCodex,
                    visible: $voirCodex,
                    optionnel: true
                )
                if !model.demo && comptesModifies {
                    Button {
                        enregistrerComptes(avecConfirmation: true)
                    } label: {
                        Label("Enregistrer les clés", systemImage: "checkmark.shield.fill")
                    }
                    .buttonStyle(BoutonPrincipal())
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                }

                Button {
                    Task { await testerConnexion() }
                } label: {
                    HStack {
                        Label("Tester la connexion", systemImage: "network.badge.shield.half.filled")
                        Spacer()
                        if testEnCours { ProgressView() }
                    }
                }
                .disabled(testEnCours || (!model.hasToken && !model.hasGeminiKey))

                Button {
                    confirmerSyncSecrets = true
                } label: {
                    HStack {
                        Label("Synchroniser vers GitHub Secrets", systemImage: "lock.icloud.fill")
                        Spacer()
                        if syncEnCours { ProgressView() }
                    }
                }
                .disabled(syncEnCours || !model.hasToken || (!model.hasGeminiKey && !model.hasClaudeToken && !model.hasCodexAuth))

                if let erreurSync {
                    ErreurView(erreur: erreurSync)
                }

                if let gh = diagnosticGitHub {
                    ligneDiagnostic("GitHub", ok: gh.ok, message: gh.message)
                }
                if let gm = diagnosticGemini {
                    ligneDiagnostic("Gemini", ok: gm.ok, message: gm.message)
                }
                if let cl = diagnosticClaude {
                    ligneDiagnostic("Claude", ok: cl.ok, message: cl.message)
                }
                if let cx = diagnosticCodex {
                    ligneDiagnostic("Codex", ok: cx.ok, message: cx.message)
                }
            } header: {
                Text("Clés")
            } footer: {
                Text(
                    model.demo
                        ? "Les champs sont verrouillés en mode démo, mais le test de connexion fonctionne."
                        : "Toutes tes clés sont stockées dans le trousseau chiffré de cet iPhone (Keychain). « Synchroniser » les copie, chiffrées, dans les secrets GitHub du dépôt Maestro."
                )
            }
            .listRowBackground(Theme.surface)

            Section {
                LabeledContent {
                    TextField("maestro", text: $model.atelierRepo)
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } label: {
                    Label("Dépôt Maestro", systemImage: "shippingbox")
                }
            } footer: {
                Text("Le dépôt GitHub qui contient les workflows des IA, sans le propriétaire.")
            }
            .listRowBackground(Theme.surface)
        }
        .navigationTitle("Comptes et clés")
        .navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden)
        .background(Theme.fond)
        .safeAreaInset(edge: .top) {
            if let confirmation { ToastConfirmation(texte: confirmation) }
        }
        .animation(.easeOut(duration: 0.22), value: confirmation)
        .confirmationDialog("Synchroniser les clés vers GitHub ?", isPresented: $confirmerSyncSecrets, titleVisibility: .visible) {
            Button("Chiffrer et envoyer") { Task { await synchroniserSecrets() } }
        } message: {
            Text("Les clés renseignées (Gemini, Claude, Codex) seront chiffrées puis enregistrées dans les secrets Actions du dépôt « \(model.atelierRepo) ».")
        }
        .sensoryFeedback(.success, trigger: confirmations)
        .onAppear {
            jeton = model.githubToken
            cle = model.geminiKey
            cleClaude = model.claudeToken
            authCodex = model.codexAuth
        }
        .onDisappear {
            if comptesModifies { enregistrerComptes(avecConfirmation: false) }
        }
    }

    private func champSecret(
        titre: String,
        sousTitre: String? = nil,
        icone: String,
        couleur: Color,
        placeholder: String,
        texte: Binding<String>,
        visible: Binding<Bool>,
        optionnel: Bool = false
    ) -> some View {
        let configure = !texte.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: icone)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(couleur)
                    .frame(width: 22, height: 22)
                    .background(couleur.opacity(0.15), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(titre)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.texte)
                    if let sousTitre {
                        Text(sousTitre)
                            .font(.caption2)
                            .foregroundStyle(Theme.texteDiscret)
                    }
                }
                Spacer()
                Text(configure ? "Configuré" : (optionnel ? "Optionnel" : "Manquant"))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(configure ? Theme.succes : Theme.texteDiscret)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background((configure ? Theme.succes : Theme.texteDiscret).opacity(0.12), in: Capsule())
            }

            HStack(spacing: 8) {
                Group {
                    if visible.wrappedValue {
                        TextField(placeholder, text: texte)
                    } else {
                        SecureField(placeholder, text: texte)
                    }
                }
                .font(.callout.monospaced())
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

                if !model.demo {
                    Button {
                        visible.wrappedValue.toggle()
                    } label: {
                        Image(systemName: visible.wrappedValue ? "eye.slash" : "eye")
                            .font(.subheadline)
                            .foregroundStyle(Theme.texteDiscret)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(visible.wrappedValue ? "Masquer" : "Afficher")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Theme.fond, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .disabled(model.demo)
        }
        .padding(.vertical, 4)
    }

    private func ligneDiagnostic(_ nom: String, ok: Bool, message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(ok ? Theme.succes : Theme.echec)
            VStack(alignment: .leading, spacing: 2) {
                Text(nom).font(.caption.weight(.semibold)).foregroundStyle(Theme.texte)
                Text(message).font(.caption).foregroundStyle(Theme.texteDiscret)
            }
        }
        .padding(.vertical, 2)
    }

    private func testerConnexion() async {
        if comptesModifies { enregistrerComptes(avecConfirmation: false) }
        testEnCours = true
        diagnosticGitHub = nil
        diagnosticGemini = nil
        diagnosticClaude = nil
        diagnosticCodex = nil
        defer { testEnCours = false }

        if model.hasToken {
            do {
                let user = try await model.github.testConnection()
                diagnosticGitHub = (true, "Connecté en tant que @\(user)")
            } catch {
                diagnosticGitHub = (false, error.localizedDescription)
            }
        } else {
            diagnosticGitHub = (false, "Aucun jeton GitHub configuré")
        }

        if model.hasGeminiKey {
            do {
                try await model.assistant.testConnection()
                diagnosticGemini = (true, "Clé valide (\(model.modele))")
            } catch {
                diagnosticGemini = (false, error.localizedDescription)
            }
        } else {
            diagnosticGemini = (false, "Aucune clé Gemini configurée")
        }

        if model.hasClaudeToken {
            diagnosticClaude = (true, "Jeton enregistré dans le trousseau")
        } else {
            diagnosticClaude = (false, "Aucun jeton Claude configuré")
        }

        if model.hasCodexAuth {
            diagnosticCodex = (true, "Auth Codex enregistrée dans le trousseau")
        }

        if diagnosticGitHub?.ok == true && (diagnosticGemini?.ok == true || !model.hasGeminiKey) {
            confirmer("Connexion vérifiée")
        }
    }

    private func synchroniserSecrets() async {
        if comptesModifies { enregistrerComptes(avecConfirmation: false) }
        syncEnCours = true
        erreurSync = nil
        defer { syncEnCours = false }
        do {
            let owner = try await model.github.me()
            let repo = "\(owner)/\(model.atelierRepo)"
            var count = 0
            if model.hasGeminiKey {
                try await model.github.setActionSecret(repo, name: "GEMINI_API_KEY", value: model.geminiKey)
                count += 1
            }
            if model.hasClaudeToken {
                try await model.github.setActionSecret(repo, name: "CLAUDE_CODE_OAUTH_TOKEN", value: model.claudeToken)
                count += 1
            }
            if model.hasCodexAuth {
                try await model.github.setActionSecret(repo, name: "CODEX_AUTH_JSON", value: model.codexAuth)
                count += 1
            }
            confirmer("\(count) secret\(count > 1 ? "s" : "") synchronisé\(count > 1 ? "s" : "") sur GitHub")
        } catch {
            erreurSync = error
        }
    }

    private func enregistrerComptes(avecConfirmation: Bool) {
        guard !model.demo else { return }
        model.setGithubToken(jeton)
        model.setGeminiKey(cle)
        model.setClaudeToken(cleClaude)
        model.setCodexAuth(authCodex)
        if avecConfirmation {
            confirmer("Clés enregistrées dans le trousseau")
        }
    }

    private func confirmer(_ message: String) {
        confirmation = message
        confirmations += 1
        AccessibilityNotification.Announcement(message).post()
        Task {
            try? await Task.sleep(for: .seconds(2.8))
            if confirmation == message { confirmation = nil }
        }
    }
}

