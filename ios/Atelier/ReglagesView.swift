import AtelierCore
import SwiftUI

struct ReglagesView: View {
    @Environment(AppModel.self) private var model
    @State private var jeton = ""
    @State private var cle = ""

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section {
                    SecureField("Jeton GitHub", text: $jeton)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Clé Gemini", text: $cle)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Comptes")
                } footer: {
                    Text(model.demo
                         ? "Mode démo : rien n'est envoyé à GitHub ni à Gemini."
                         : "Le jeton du téléphone décrit dans le guide, et la clé gratuite d'aistudio.google.com. Ils restent dans le trousseau de cet iPhone.")
                }
                .disabled(model.demo)

                Section("Assistant de rédaction") {
                    Picker("Façon d'aider", selection: $model.modeAssistant) {
                        ForEach(ModeAssistant.allCases) { Text($0.nom).tag($0) }
                    }
                    Stepper("Questions au maximum : \(model.maxQuestions)", value: $model.maxQuestions, in: 1...10)
                        .disabled(model.modeAssistant == .reformuler)
                    MenuModele(titre: "Modèle", liste: Modeles.assistant, selection: $model.modele)
                }

                Section {
                    NavigationLink("Par défaut") { MoteursView(projet: nil) }
                    NavigationLink {
                        MoteursView(projet: model.projet)
                    } label: {
                        LabeledContent("Ce projet", value: model.projet ?? "aucun")
                    }
                    .disabled(model.projet == nil)
                } header: {
                    Text("Moteurs")
                } footer: {
                    Text("Le tri, les modèles et le repli. « Ce projet » ne garde que ce qui diffère des réglages par défaut.")
                }
                .disabled(!model.hasToken)

                Section {
                    LabeledContent("Dépôt de l'atelier") {
                        TextField("maestro", text: $model.atelierRepo)
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                } header: {
                    Text("Avancé")
                } footer: {
                    Text("Le dépôt qui contient le workflow des agents, sans le propriétaire.")
                }
            }
            .navigationTitle("Réglages")
            .scrollContentBackground(.hidden)
            .background(Theme.fond)
        }
        .onAppear {
            jeton = model.githubToken
            cle = model.geminiKey
        }
        // Enregistré dans le trousseau après une courte pause de frappe, et en quittant l'écran.
        .task(id: jeton + "\u{0}" + cle) {
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { enregistrerComptes() }
        }
        .onDisappear { enregistrerComptes() }
    }

    private func enregistrerComptes() {
        guard !model.demo else { return }
        model.setGithubToken(jeton)
        model.setGeminiKey(cle)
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
        .navigationTitle(projet == nil ? "Par défaut" : "Ce projet")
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
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark.circle.fill").accessibilityHidden(true)
                            Text("Réglages enregistrés")
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.succes)
                    }
                }
                Section("Moteur") {
                    Picker("Moteur utilisé", selection: binding.moteur) {
                        Text("Auto (tri)").tag("auto")
                        Text("Antigravity").tag("agy")
                        Text("Claude").tag("claude")
                        Text("Codex").tag("codex")
                    }
                }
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
                Section {
                    MenuModele(titre: "Modèle", liste: Modeles.claude, selection: binding.claudeModele)
                    Stepper("Étapes au maximum : \(binding.wrappedValue.etapesMax)", value: binding.etapesMax, in: 1...50)
                } header: {
                    Text("Claude")
                } footer: {
                    Text("Moins d'étapes, moins de tokens consommés.")
                }
                Section("Antigravity") {
                    MenuModele(titre: "Modèle", liste: Modeles.antigravity, selection: binding.agyModele)
                    Toggle("Si Antigravity échoue, Claude prend le relais", isOn: binding.repliSurClaude)
                }
                Section {
                    MenuModele(titre: "Modèle", liste: Modeles.codex, selection: binding.codexModele)
                    Toggle("Si Codex échoue, Claude prend le relais", isOn: binding.codexRepliSurClaude)
                } header: {
                    Text("Codex")
                } footer: {
                    Text("Codex n'est jamais choisi par le tri : seulement avec « Codex » sur la demande, #codex, ou comme moteur du projet.")
                }
                Section {
                    TextField("agent/{issue}-{moteur}-{run}", text: binding.branche)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: {
                    Text("Nom des branches")
                } footer: {
                    Text("{issue}, {moteur} et {run} sont remplacés.")
                }
                if let erreur { Section { ErreurView(erreur: erreur) } }
                if projet != nil, d.surcharge != nil {
                    Section {
                        Button("Revenir aux réglages par défaut", role: .destructive) { confirmerRetour = true }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.fond)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    if occupe { ProgressView() } else {
                        Button("Enregistrer") { occupe = true; Task { await enregistrer(d) } }.disabled(!modifie && !d.illisible)
                    }
                }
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
            Text(titre).font(.subheadline)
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
            AccessibilityNotification.Announcement("Réglages enregistrés").post()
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
            await charger()
        } catch {
            erreur = error
        }
    }
}

/// Choix d'un modèle dans un menu ; « Autre… » permet de saisir un identifiant hors liste.
struct MenuModele: View {
    let titre: String
    let liste: [ChoixModele]
    @Binding var selection: String
    @State private var saisie = false

    var body: some View {
        Picker(titre, selection: Binding(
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
        }
        .pickerStyle(.menu)
        if saisie {
            TextField("Identifiant du modèle", text: $selection)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit { saisie = false }
        }
    }
}
