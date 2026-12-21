import AtelierCore
import SwiftUI

struct ReglagesView: View {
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
    @State private var pret = false
    @State private var testEnCours = false
    @State private var diagnosticGitHub: (ok: Bool, message: String)?
    @State private var diagnosticGemini: (ok: Bool, message: String)?
    @State private var diagnosticClaude: (ok: Bool, message: String)?
    @State private var diagnosticCodex: (ok: Bool, message: String)?
    @State private var syncEnCours = false
    @State private var confirmerSyncSecrets = false
    @State private var erreurSync: Error?
    @State private var gererModeles = false

    private var comptesModifies: Bool {
        jeton.trimmingCharacters(in: .whitespacesAndNewlines) != model.githubToken
            || cle.trimmingCharacters(in: .whitespacesAndNewlines) != model.geminiKey
            || cleClaude.trimmingCharacters(in: .whitespacesAndNewlines) != model.claudeToken
            || authCodex.trimmingCharacters(in: .whitespacesAndNewlines) != model.codexAuth
    }

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                if model.demo {
                    Section {
                        HStack(spacing: 12) {
                            Image(systemName: "play.circle.fill")
                                .font(.title2)
                                .foregroundStyle(Theme.action)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Mode démo actif")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.texte)
                                Text("Données simulées localement : rien n'est envoyé à GitHub ni à Gemini.")
                                    .font(.caption)
                                    .foregroundStyle(Theme.texteDiscret)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(Theme.action.opacity(0.09))
                }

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
                    Text("Comptes & clés")
                } footer: {
                    Text(
                        model.demo
                            ? "Les champs sont verrouillés en mode démo, mais le test de connexion fonctionne."
                            : "Toutes tes clés sont stockées dans le trousseau chiffré de cet iPhone (Keychain). Pense aussi à les renseigner dans les secrets GitHub Actions de ton dépôt atelier."
                    )
                }
                .listRowBackground(Theme.surface)

                Section("Assistant de rédaction") {
                    Picker(selection: $model.modeAssistant) {
                        ForEach(ModeAssistant.allCases) { Text($0.nomComplet).tag($0) }
                    } label: {
                        Label("Façon d'aider", systemImage: "wand.and.stars")
                    }

                    if model.modeAssistant == .questions {
                        Stepper(value: $model.maxQuestions, in: 1...10) {
                            Label("Questions max : \(model.maxQuestions)", systemImage: "number.circle")
                        }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    MenuModele(titre: "Modèle", icone: "cpu", liste: Modeles.assistant, selection: $model.modele)
                }
                .listRowBackground(Theme.surface)
                .animation(.easeInOut(duration: 0.2), value: model.modeAssistant)

                Section {
                    NavigationLink {
                        MoteursView(projet: nil)
                    } label: {
                        Label("Par défaut", systemImage: "slider.horizontal.3")
                    }

                    NavigationLink {
                        MoteursView(projet: model.projet)
                    } label: {
                        HStack {
                            Label("Ce projet", systemImage: "folder")
                            Spacer()
                            Text(model.projet?.partiesDepot.nom ?? "aucun")
                                .font(.subheadline)
                                .foregroundStyle(Theme.texteDiscret)
                                .lineLimit(1)
                        }
                    }
                    .disabled(model.projet == nil)

                    NavigationLink {
                        AmorceView()
                    } label: {
                        Label("Amorce fenêtre 5 h", systemImage: "clock.badge.checkmark")
                    }

                    if let projet = model.projet {
                        NavigationLink {
                            AgentsMdView(projet: projet)
                        } label: {
                            HStack {
                                Label("Instructions (AGENTS.md)", systemImage: "doc.plaintext")
                                Spacer()
                                Text(projet.partiesDepot.nom)
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.texteDiscret)
                                    .lineLimit(1)
                            }
                        }
                    }
                } header: {
                    Text("Moteurs")
                } footer: {
                    Text("Le tri, les modèles et le repli. « Ce projet » ne garde que ce qui diffère des réglages par défaut.")
                }
                .listRowBackground(Theme.surface)
                .disabled(!model.hasToken)

                Section("Préférences") {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Apparence", systemImage: "moon.stars.fill")
                            .font(.subheadline.weight(.medium))
                        Picker("Apparence", selection: $model.apparence) {
                            ForEach(Apparence.allCases) { Text($0.nom).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                    .padding(.vertical, 4)

                    Toggle(isOn: Binding(
                        get: { model.notificationsActives },
                        set: { actif in
                            if actif {
                                Task {
                                    let ok = await LocalNotifier.demanderAutorisation()
                                    model.notificationsActives = ok
                                    if ok { confirmer("Notifications activées") }
                                }
                            } else {
                                model.notificationsActives = false
                                confirmer("Notifications désactivées")
                            }
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("Notifications de suivi", systemImage: "bell.badge")
                            Text("App fermée, iOS choisit quand vérifier : l'alerte peut tarder.")
                                .font(.caption)
                                .foregroundStyle(Theme.texteDiscret)
                        }
                    }

                    Button {
                        gererModeles = true
                    } label: {
                        HStack {
                            Label("Modèles de demandes", systemImage: "text.badge.star")
                                .foregroundStyle(Theme.texte)
                            Spacer()
                            Text("\(model.modelesDemande.count)")
                                .font(.subheadline)
                                .foregroundStyle(Theme.texteDiscret)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.texteDiscret.opacity(0.6))
                        }
                    }
                }
                .listRowBackground(Theme.surface)

                Section {
                    LabeledContent {
                        TextField("maestro", text: $model.atelierRepo)
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    } label: {
                        Label("Dépôt de l'atelier", systemImage: "shippingbox")
                    }
                } header: {
                    Text("Avancé")
                } footer: {
                    Text("Le dépôt qui contient le workflow des agents, sans le propriétaire.")
                }
                .listRowBackground(Theme.surface)
            }
            .navigationTitle("Réglages")
            .scrollContentBackground(.hidden)
            .background(Theme.fond)
            .safeAreaInset(edge: .top) {
                if let confirmation {
                    ToastConfirmation(texte: confirmation)
                }
            }
            .animation(.easeOut(duration: 0.22), value: confirmation)
        }
        .sheet(isPresented: $gererModeles) {
            ModelesDemandeSheet()
        }
        .confirmationDialog("Synchroniser les clés vers GitHub ?", isPresented: $confirmerSyncSecrets, titleVisibility: .visible) {
            Button("Chiffrer et envoyer") { Task { await synchroniserSecrets() } }
        } message: {
            Text("Les clés renseignées (Gemini, Claude, Codex) seront chiffrées (NaCl) et enregistrées dans les secrets Actions du dépôt « \(model.atelierRepo) ».")
        }
        .sensoryFeedback(.success, trigger: confirmations)
        .onAppear {
            jeton = model.githubToken
            cle = model.geminiKey
            cleClaude = model.claudeToken
            authCodex = model.codexAuth
            Task { @MainActor in pret = true }
        }
        .onChange(of: model.modeAssistant) { _, _ in if pret { confirmer("Réglage enregistré") } }
        .onChange(of: model.maxQuestions) { _, _ in if pret { confirmer("Réglage enregistré") } }
        .onChange(of: model.modele) { _, _ in if pret { confirmer("Modèle enregistré") } }
        .task(id: model.atelierRepo) {
            guard pret else { return }
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { confirmer("Dépôt enregistré") }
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

/// Réglages des moteurs : par défaut (atelier.config.json) ou propres à un projet (.atelier.json).
struct MoteursView: View {
    @Environment(AppModel.self) private var model
    let projet: String?

    @State private var chargement = Chargement<Donnees>.enCours
    @State private var form: MoteursForm?
    @State private var occupe = false
    @State private var erreur: Error?
    @State private var confirmerRetour = false
    @State private var confirmerEnregistrement = false
    @State private var confirmationToast: String?
    @State private var enregistre = 0

    struct Donnees {
        let atelier: String
        let defauts: JSONFile
        let surcharge: JSONFile?
        /// .atelier.json présent mais illisible : le workflow l'ignore aussi.
        var illisible = false
        var effectif: JSONValue { mergeConfig(defauts.data, surcharge?.data) }
    }

    var body: some View {
        Group {
            switch chargement {
            case .enCours: ProgressView("Chargement des réglages…")
            case .erreur(let e): ScrollView { ErreurView(erreur: e) { Button("Réessayer") { Task { await charger() } } }.padding() }
            case .pret(let d): formulaire(d)
            }
        }
        .navigationTitle(projet == nil ? "Par défaut" : (projet?.partiesDepot.nom ?? "Ce projet"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await charger() }
        .sensoryFeedback(.success, trigger: enregistre)
    }

    @ViewBuilder private func formulaire(_ d: Donnees) -> some View {
        if let binding = Binding($form) {
            let modifie = form?.apply(to: d.effectif) != d.effectif
            Form {
                Section {
                    Text(explication(d)).font(.footnote).foregroundStyle(Theme.texteDiscret)
                    if enregistre > 0 {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill").accessibilityHidden(true)
                            Text("Réglages enregistrés")
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.succes)
                    }
                }
                .listRowBackground(Theme.surface)

                Section("Moteur") {
                    Picker("Moteur utilisé", selection: binding.moteur) {
                        Text("Auto (tri)").tag("auto")
                        Text("Antigravity").tag("agy")
                        Text("Claude").tag("claude")
                        Text("Codex").tag("codex")
                    }
                }
                .listRowBackground(Theme.surface)

                Section {
                    Toggle("Le design et les images partent chez Antigravity", isOn: binding.designVersAntigravity)
                    Stepper("Seuil pour Claude : \(binding.wrappedValue.seuil)", value: binding.seuil, in: 0...20)
                    champMots("Mots de grosse tâche", binding.motsGros)
                    champMots("Mots de petite tâche", binding.motsPetits)
                    champMots("Mots de design", binding.motsDesign)
                } header: {
                    Text("Tri automatique")
                } footer: {
                    Text("Score : +3 par mot de grosse tâche, −2 par mot de petite tâche, +1 tous les 400 caractères. Au-dessus du seuil, Claude prend la tâche.")
                }
                .listRowBackground(Theme.surface)

                Section {
                    MenuModele(titre: "Modèle", icone: "cpu", liste: Modeles.claude, selection: binding.claudeModele)
                    Stepper("Étapes au maximum : \(binding.wrappedValue.etapesMax)", value: binding.etapesMax, in: 1...50)
                } header: {
                    Text("Claude")
                } footer: {
                    Text("Moins d'étapes, moins de tokens consommés.")
                }
                .listRowBackground(Theme.surface)

                Section("Antigravity") {
                    MenuModele(titre: "Modèle", icone: "sparkles", liste: Modeles.antigravity, selection: binding.agyModele)
                    Toggle("Si Antigravity échoue, Claude prend le relais", isOn: binding.repliSurClaude)
                }
                .listRowBackground(Theme.surface)

                Section {
                    MenuModele(titre: "Modèle", icone: "terminal", liste: Modeles.codex, selection: binding.codexModele)
                    Toggle("Si Codex échoue, Claude prend le relais", isOn: binding.codexRepliSurClaude)
                } header: {
                    Text("Codex")
                } footer: {
                    Text("Codex n'est jamais choisi par le tri : seulement avec « Codex » sur la demande, #codex, ou comme moteur du projet.")
                }
                .listRowBackground(Theme.surface)

                Section {
                    Toggle("Sites web", isOn: binding.capturesWeb)
                    Toggle("Apps iOS et macOS", isOn: binding.capturesNatif)
                } header: {
                    Text("Captures automatiques des PR")
                } footer: {
                    Text("GitHub Actions lance le projet et le photographie. Sur un dépôt privé, les apps iOS et macOS consomment dix fois plus de minutes que les sites.")
                }
                .listRowBackground(Theme.surface)

                Section {
                    TextField("agent/{issue}-{moteur}-{run}", text: binding.branche)
                        .font(.callout.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Nom des branches")
                } footer: {
                    Text("{issue}, {moteur} et {run} sont remplacés.")
                }
                .listRowBackground(Theme.surface)

                if let erreur { Section { ErreurView(erreur: erreur) }.listRowBackground(Color.clear) }

                if projet != nil, d.surcharge != nil {
                    Section {
                        Button("Revenir aux réglages par défaut", role: .destructive) { confirmerRetour = true }
                    }
                    .listRowBackground(Theme.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.fond)
            .safeAreaInset(edge: .top) {
                if let confirmationToast {
                    ToastConfirmation(texte: confirmationToast)
                }
            }
            .animation(.easeOut(duration: 0.22), value: confirmationToast)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    if occupe {
                        ProgressView()
                    } else {
                        Button("Enregistrer") { confirmerEnregistrement = true }
                            .fontWeight(.semibold)
                            .disabled(!modifie && !d.illisible)
                    }
                }
            }
            .confirmationDialog("Enregistrer les réglages ?", isPresented: $confirmerEnregistrement, titleVisibility: .visible) {
                Button("Enregistrer sur GitHub") { occupe = true; Task { await enregistrer(d) } }
            } message: {
                Text(
                    projet == nil
                        ? "Les réglages par défaut seront enregistrés dans \(d.atelier)/atelier.config.json."
                        : "Les réglages propres à \(projet ?? "") seront enregistrés dans .atelier.json."
                )
            }
            .confirmationDialog("Supprimer les réglages propres à ce projet ?", isPresented: $confirmerRetour, titleVisibility: .visible) {
                Button("Supprimer .atelier.json", role: .destructive) { occupe = true; Task { await revenirAuxDefauts(d) } }
            } message: {
                Text("\(projet ?? "") suivra de nouveau les réglages par défaut. Le fichier reste dans l'historique Git.")
            }
        }
    }

    private func champMots(_ titre: String, _ texte: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titre).font(.subheadline.weight(.medium))
            TextField("séparés par des virgules", text: texte, axis: .vertical)
                .lineLimit(2...6)
                .font(.callout)
                .foregroundStyle(Theme.texteDiscret)
                .textInputAutocapitalization(.never)
        }
        .padding(.vertical, 4)
    }

    private func explication(_ d: Donnees) -> String {
        if d.illisible { return ".atelier.json est illisible : le projet suit les réglages par défaut. Enregistre ici pour le remplacer, ou supprime-le." }
        guard let projet else { return "Valables pour tous les projets, sauf ceux qui ont leurs propres réglages. Enregistrés dans \(d.atelier)." }
        return d.surcharge == nil
            ? "\(projet) suit les réglages par défaut. Une modification ici ne vaudra que pour ce projet."
            : "\(projet) a ses propres réglages. Seules les valeurs différentes des réglages par défaut sont gardées dans .atelier.json."
    }

    private func charger() async {
        do {
            let github = model.github
            let atelier = "\(try await github.me())/\(github.atelierRepo)"
            guard let defauts = try await github.readJSON(atelier, path: "atelier.config.json") else {
                throw GitHubError(message: "atelier.config.json introuvable dans \(atelier). Vérifie le dépôt de l'atelier dans Réglages › Avancé.", status: 404)
            }
            var surcharge: JSONFile?
            var illisible = false
            if let projet {
                do {
                    surcharge = try await github.readJSON(projet, path: ".atelier.json")
                } catch let e as GitHubError where e.sha != nil {
                    surcharge = JSONFile(data: [:], sha: e.sha!)
                    illisible = true
                }
            }
            let d = Donnees(atelier: atelier, defauts: defauts, surcharge: surcharge, illisible: illisible)
            form = MoteursForm(d.effectif)
            chargement = .pret(d)
        } catch {
            chargement = .erreur(error)
        }
    }

    private func enregistrer(_ d: Donnees) async {
        guard let form else { return }
        occupe = true
        erreur = nil
        defer { occupe = false }
        do {
            let effectif = form.apply(to: d.effectif)
            if let projet {
                let diff = diffConfig(d.defauts.data, effectif)
                if diff != [:] {
                    try await model.github.writeJSON(projet, path: ".atelier.json", data: diff, sha: d.surcharge?.sha)
                } else if let s = d.surcharge {
                    try await model.github.deleteFile(projet, path: ".atelier.json", sha: s.sha)
                }
            } else {
                try await model.github.writeJSON(d.atelier, path: "atelier.config.json", data: effectif, sha: d.defauts.sha)
            }
            enregistre += 1
            afficherConfirmation("Réglages enregistrés sur GitHub")
            await charger()
        } catch {
            erreur = error
        }
    }

    private func revenirAuxDefauts(_ d: Donnees) async {
        guard let projet, let s = d.surcharge else { return }
        occupe = true
        defer { occupe = false }
        do {
            try await model.github.deleteFile(projet, path: ".atelier.json", sha: s.sha)
            enregistre += 1
            afficherConfirmation("Réglages par défaut rétablis")
            await charger()
        } catch {
            erreur = error
        }
    }

    private func afficherConfirmation(_ message: String) {
        confirmationToast = message
        AccessibilityNotification.Announcement(message).post()
        Task {
            try? await Task.sleep(for: .seconds(3.2))
            if confirmationToast == message { confirmationToast = nil }
        }
    }
}

/// Choix d'un modèle dans un menu ; « Autre… » permet de saisir un identifiant hors liste.
struct MenuModele: View {
    let titre: String
    var icone: String? = nil
    let liste: [ChoixModele]
    @Binding var selection: String
    @State private var saisie = false

    var body: some View {
        Picker(selection: Binding(
            get: { saisie ? Modeles.autre : selection },
            set: { valeur in
                if valeur == Modeles.autre {
                    saisie = true
                } else {
                    saisie = false
                    selection = valeur
                }
            })) {
            ForEach(Modeles.options(liste, courant: selection)) { choix in
                Text(choix.nom).tag(choix.id)
            }
        } label: {
            if let icone {
                Label(titre, systemImage: icone)
            } else {
                Text(titre)
            }
        }
        .pickerStyle(.menu)

        if saisie {
            TextField("Identifiant du modèle", text: $selection)
                .font(.callout.monospaced())
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit { saisie = false }
        }
    }
}
