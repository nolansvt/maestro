import AtelierCore
import SwiftUI

struct ReglagesView: View {
    @Environment(AppModel.self) private var model
    @State private var communs = ReglagesMoteurs(projet: nil)
    /// Ce qui distingue chaque projet des réglages communs.
    @State private var resumes: [String: String] = [:]
    @State private var gererModeles = false

    private static let frequences = [0, 15, 30, 60, 120]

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

                if !model.hasToken {
                    Section {
                        NavigationLink { ComptesView() } label: {
                            Label("Ajoute ton jeton GitHub pour commencer", systemImage: "key.fill")
                                .font(.body.weight(.semibold))
                        }
                    }
                    .listRowBackground(Theme.action.opacity(0.12))
                } else {
                    ModelesSection(
                        reglages: communs,
                        titre: "Modèles des IA",
                        note: "Valables pour tous tes projets, sauf ceux qui ont leurs propres réglages."
                    )
                    projets
                }

                Section {
                    Picker(selection: $model.frequenceReleve) {
                        ForEach(Self.frequences, id: \.self) { Text($0 == 0 ? "Jamais" : "\($0) min").tag($0) }
                    } label: {
                        Label("Relevé automatique", systemImage: "gauge.with.dots.needle.67percent")
                    }
                    NavigationLink { AmorceView() } label: {
                        Label("Fenêtre de 5 h de Claude", systemImage: "clock.badge.checkmark")
                    }
                    .disabled(!model.hasToken)
                } header: {
                    Text("Utilisation des IA")
                } footer: {
                    Text("Relevé quand l'app est ouverte. Chaque relevé envoie un tout petit message à Claude, ce qui démarre sa fenêtre de 5 h si aucune n'est en cours.")
                }
                .listRowBackground(Theme.surface)

                Section("Serveurs et comptes") {
                    NavigationLink { ServeursView() } label: {
                        ligne("Serveurs (VPS)", "server.rack", valeur: model.serveurs.isEmpty ? "Aucun" : "\(model.serveurs.count)")
                    }
                    NavigationLink { ComptesView() } label: {
                        ligne("Comptes et clés", "key", valeur: "\(clesConfigurees) sur 4")
                    }
                }
                .listRowBackground(Theme.surface)

                Section("Rédaction des demandes") {
                    Picker(selection: $model.modeAssistant) {
                        ForEach(ModeAssistant.allCases) { Text($0.nomComplet).tag($0) }
                    } label: {
                        Label("Aide", systemImage: "wand.and.stars")
                    }
                    if model.modeAssistant == .questions {
                        Stepper(value: $model.maxQuestions, in: 1...10) {
                            Label("Questions max : \(model.maxQuestions)", systemImage: "number.circle")
                        }
                    }
                    MenuModele(titre: "Modèle", icone: "text.bubble", liste: Modeles.assistant, selection: $model.modele)
                    Button { gererModeles = true } label: {
                        ligne("Demandes toutes prêtes", "text.badge.star", valeur: "\(model.modelesDemande.count)")
                    }
                    .foregroundStyle(Theme.texte)
                }
                .listRowBackground(Theme.surface)

                Section("App") {
                    Picker(selection: $model.apparence) {
                        ForEach(Apparence.allCases) { Text($0.nom).tag($0) }
                    } label: {
                        Label("Apparence", systemImage: "moon.stars")
                    }
                    Toggle(isOn: Binding(get: { model.notificationsActives }, set: activerNotifications)) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Notifications")
                                Text("App fermée, iOS choisit quand vérifier : l'alerte peut tarder.")
                                    .font(.caption)
                                    .foregroundStyle(Theme.texteDiscret)
                            }
                        } icon: {
                            Image(systemName: "bell.badge")
                        }
                    }
                    NavigationLink { NotificationsImmediatesView() } label: {
                        ligne("Notifications immédiates", "bolt.badge.clock", valeur: model.sujetNtfy.isEmpty ? "Non" : "Actives")
                    }
                    .disabled(!model.hasToken)
                }
                .listRowBackground(Theme.surface)
            }
            .navigationTitle("Réglages")
            .scrollContentBackground(.hidden)
            .background(Theme.fond)
        }
        .sheet(isPresented: $gererModeles) { ModelesDemandeSheet() }
        .task(id: model.githubToken + model.atelierRepo) {
            guard model.hasToken else { return }
            communs.annuler()
            await communs.charger(model.github)
        }
    }

    // MARK: Projets

    private var projets: some View {
        Section {
            if model.reposActifs.isEmpty {
                Button("Activer un projet") { model.onglet = .projets }
            }
            ForEach(model.reposActifs) { repo in
                NavigationLink { ReglagesProjetView(projet: repo.fullName) } label: {
                    ligne(repo.fullName.partiesDepot.nom, model.estFavori(repo.fullName) ? "star.fill" : "folder", valeur: resumes[repo.fullName] ?? "")
                }
            }
        } header: {
            Text("Projets")
        } footer: {
            Text("Touche un projet pour changer ses IA, l'adresse de son site, ses commandes ou ses instructions.")
        }
        .listRowBackground(Theme.surface)
        .task(id: model.reposActifs) { await resumer() }
    }

    private func resumer() async {
        await model.chargerReposSiBesoin()
        let github = model.github
        await withTaskGroup(of: (String, String?).self) { groupe in
            for projet in model.reposActifs.map(\.fullName) {
                groupe.addTask {
                    do { return (projet, Self.resume(try await github.readJSON(projet, path: ".atelier.json")?.data)) } catch { return (projet, nil) }
                }
            }
            for await (projet, texte) in groupe { resumes[projet] = texte }
        }
    }

    /// « Claude Opus » si le projet choisit un modèle, sinon le fait qu'il ait ou non ses réglages.
    nonisolated private static func resume(_ propres: JSONValue?) -> String {
        guard let propres, propres != [:] else { return "Communs" }
        let choix = [("Claude", "claude", Modeles.claude), ("Antigravity", "antigravity", Modeles.antigravity), ("Codex", "codex", Modeles.codex)]
            .compactMap { nom, cle, liste in propres[path: cle, "modele"]?.stringValue.map { "\(nom) \(Modeles.nom($0, dans: liste))" } }
        return choix.first ?? "Personnalisés"
    }

    // MARK: Détails

    private var clesConfigurees: Int {
        [model.hasToken, model.hasGeminiKey, model.hasClaudeToken, model.hasCodexAuth].filter { $0 }.count
    }

    private func ligne(_ titre: String, _ icone: String, valeur: String) -> some View {
        HStack {
            Label(titre, systemImage: icone).lineLimit(1)
            Spacer()
            Text(valeur)
                .font(.subheadline)
                .foregroundStyle(Theme.texteDiscret)
                .lineLimit(1)
        }
    }

    private func activerNotifications(_ actif: Bool) {
        guard actif else { model.notificationsActives = false; return }
        Task { model.notificationsActives = await LocalNotifier.demanderAutorisation() }
    }
}
