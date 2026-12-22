import AtelierCore
import SwiftUI

/// Tout ce qui se règle pour un projet : ses IA, l'adresse de son site, ses instructions.
struct ReglagesProjetView: View {
    @Environment(AppModel.self) private var model
    let projet: String
    @State private var reglages: ReglagesMoteurs
    @State private var confirmerRetour = false

    init(projet: String) {
        self.projet = projet
        _reglages = State(initialValue: ReglagesMoteurs(projet: projet))
    }

    var body: some View {
        Form {
            ModelesSection(
                reglages: reglages,
                titre: "IA de ce projet",
                note: reglages.aSesPropresReglages
                    ? "Ce projet a ses propres réglages. Le reste suit les réglages communs."
                    : "Ce projet suit les réglages communs. Un changement ici ne vaudra que pour lui."
            )

            if reglages.aSesPropresReglages {
                Section {
                    Button("Revenir aux réglages communs", role: .destructive) { confirmerRetour = true }
                        .disabled(reglages.occupe)
                }
                .listRowBackground(Theme.surface)
            }

            Section {
                ChampSite(projet: projet)
            } header: {
                Text("Aperçu")
            } footer: {
                Text("Pour un site qui tourne sur un serveur, donne son adresse en https : l'aperçu du Suivi l'affichera, et tu pourras t'y connecter.")
            }
            .listRowBackground(Theme.surface)

            Section {
                NavigationLink { CommandesProjetView(projet: projet) } label: {
                    HStack {
                        Label("Commandes sur le VPS", systemImage: "terminal")
                        Spacer()
                        Text(model.commandes[projet].map { $0.list.isEmpty ? "" : "\($0.list.count)" } ?? "")
                            .foregroundStyle(Theme.texteDiscret)
                    }
                }
                NavigationLink { AgentsMdView(projet: projet) } label: {
                    Label("Instructions (AGENTS.md)", systemImage: "doc.plaintext")
                }
                Toggle(isOn: Binding(get: { model.estFavori(projet) }, set: { _ in model.basculerFavori(projet) })) {
                    Label("Épinglé", systemImage: "star")
                }
            }
            .listRowBackground(Theme.surface)
        }
        .navigationTitle(projet.partiesDepot.nom)
        .navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden)
        .background(Theme.fond)
        .task { if reglages.donnees == nil { await reglages.charger(model.github) } }
        .confirmationDialog("Revenir aux réglages communs ?", isPresented: $confirmerRetour, titleVisibility: .visible) {
            Button("Supprimer les réglages du projet", role: .destructive) { Task { await reglages.revenirAuxDefauts(model.github) } }
        } message: {
            Text("Le fichier .atelier.json de \(projet.partiesDepot.nom) sera supprimé. Il reste dans l'historique Git.")
        }
    }
}

/// Adresse du site d'un projet, enregistrée sur l'iPhone.
struct ChampSite: View {
    @Environment(AppModel.self) private var model
    let projet: String
    @State private var saisie = ""
    @FocusState private var actif: Bool

    private var invalide: Bool { !saisie.isEmpty && SiteAddress.url(from: saisie) == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: "globe").foregroundStyle(Theme.action)
                TextField("Adresse du site, ex. monsite.fr", text: $saisie)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .focused($actif)
                    .onSubmit(enregistrer)
                    .accessibilityLabel("Adresse du site")
                if actif { Button("OK", action: enregistrer).fontWeight(.semibold).disabled(invalide) }
            }
            if invalide, !actif {
                Text("Adresse refusée : il faut un nom de domaine en https.")
                    .font(.caption)
                    .foregroundStyle(Theme.echec)
            }
        }
        .onAppear { saisie = model.sites[projet] ?? "" }
        .onChange(of: actif) { _, encore in if !encore { enregistrer() } }
    }

    private func enregistrer() {
        actif = false
        let url = SiteAddress.url(from: saisie)
        guard saisie.isEmpty || url != nil, model.sites[projet] != url?.absoluteString else { return }
        model.sites[projet] = url?.absoluteString
        saisie = url?.absoluteString ?? ""
    }
}

/// Sur le ticket : le modèle que chaque IA utilisera, modifiable d'un appui.
struct ModelesActuels: View {
    @Environment(AppModel.self) private var model
    let projet: String
    @State private var reglages: ReglagesMoteurs
    @State private var ouvert = false

    init(projet: String) {
        self.projet = projet
        _reglages = State(initialValue: ReglagesMoteurs(projet: projet))
    }

    private var resume: String {
        guard reglages.donnees != nil else { return "Modèles des IA" }
        let f = reglages.form
        let noms: [(ChoixMoteur, String)] = [
            (.claude, Modeles.nom(f.claudeModele, dans: Modeles.claude)),
            (.agy, Modeles.nom(f.agyModele, dans: Modeles.antigravity)),
            (.codex, Modeles.nom(f.codexModele, dans: Modeles.codex)),
        ]
        let choix = model.brouillon.moteur
        return noms.filter { choix == .auto ? $0.0 != .codex : $0.0 == choix }.map { "\($0.0.nom) : \($0.1)" }.joined(separator: " · ")
    }

    var body: some View {
        Button { ouvert = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "cpu").foregroundStyle(Theme.action)
                Text(resume).foregroundStyle(Theme.texte).multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                Text("Modifier").fontWeight(.semibold).foregroundStyle(Theme.action)
            }
            .font(.footnote)
            .padding(12)
            .background(Theme.fond, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .task { await reglages.charger(model.github) }
        .sheet(isPresented: $ouvert, onDismiss: { Task { await reglages.charger(model.github) } }) {
            NavigationStack {
                ReglagesProjetView(projet: projet)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { ouvert = false } } }
            }
        }
    }
}
