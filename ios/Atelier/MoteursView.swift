import AtelierCore
import SwiftUI

/// Moteur et modèle de chaque IA : visibles d'un coup d'œil, enregistrés dès qu'ils changent.
struct ModelesSection: View {
    @Environment(AppModel.self) private var model
    @Bindable var reglages: ReglagesMoteurs
    let titre: String
    let note: String

    var body: some View {
        Section {
            switch reglages.etat {
            case .enCours:
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Lecture des réglages…").foregroundStyle(Theme.texteDiscret)
                }
            case .erreur(let e):
                ErreurView(erreur: e) { Button("Réessayer") { Task { await reglages.charger(model.github) } } }
            case .pret:
                Picker(selection: direct(\.moteur)) {
                    ForEach(ChoixMoteur.allCases) { Text($0.nom).tag($0.rawValue) }
                } label: {
                    Label("IA utilisée", systemImage: "wand.and.sparkles")
                }
                MenuModele(titre: "Claude", icone: Theme.icone(pour: .claude), couleur: Theme.claude, liste: Modeles.claude, selection: direct(\.claudeModele))
                MenuModele(titre: "Antigravity", icone: Theme.icone(pour: .agy), couleur: Theme.agy, liste: Modeles.antigravity, selection: direct(\.agyModele))
                MenuModele(titre: "Codex", icone: Theme.icone(pour: .codex), couleur: Theme.codex, liste: Modeles.codex, selection: direct(\.codexModele))
                NavigationLink {
                    MoteursView(reglages: reglages)
                } label: {
                    Label("Tri, relais et captures", systemImage: "slider.horizontal.3")
                }
            }
            if let erreur = reglages.erreur { ErreurView(erreur: erreur) }
        } header: {
            HStack {
                Text(titre)
                Spacer()
                if reglages.occupe {
                    Text("Enregistrement…")
                } else if reglages.enregistrements > 0 {
                    Label("Enregistré", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.succes)
                }
            }
        } footer: {
            Text(note)
        }
        .listRowBackground(Theme.surface)
        .sensoryFeedback(.success, trigger: reglages.enregistrements)
    }

    private func direct(_ champ: WritableKeyPath<MoteursForm, String>) -> Binding<String> {
        Binding(get: { reglages.form[keyPath: champ] }, set: { valeur in
            guard valeur != reglages.form[keyPath: champ] else { return }
            reglages.form[keyPath: champ] = valeur
            Task { await reglages.enregistrer(model.github) }
        })
    }
}

/// Le reste des réglages des IA, enregistré d'un bloc.
struct MoteursView: View {
    @Environment(AppModel.self) private var model
    @Bindable var reglages: ReglagesMoteurs

    var body: some View {
        Form {
            if let explication {
                Section { Text(explication).font(.footnote).foregroundStyle(Theme.texteDiscret) }
                    .listRowBackground(Theme.surface)
            }
            if let erreur = reglages.erreur { Section { ErreurView(erreur: erreur) }.listRowBackground(Color.clear) }

            Section {
                Toggle("Le design et les images partent chez Antigravity", isOn: $reglages.form.designVersAntigravity)
                Stepper("Seuil pour Claude : \(reglages.form.seuil)", value: $reglages.form.seuil, in: 0...20)
                champMots("Mots de grosse tâche", $reglages.form.motsGros)
                champMots("Mots de petite tâche", $reglages.form.motsPetits)
                champMots("Mots de design", $reglages.form.motsDesign)
            } header: {
                Text("Tri automatique")
            } footer: {
                Text("Utilisé quand l'IA est sur « Auto ». Score : +3 par mot de grosse tâche, −2 par mot de petite tâche, +1 tous les 400 caractères. Au-dessus du seuil, Claude prend la tâche. Le tri ne choisit jamais Codex.")
            }
            .listRowBackground(Theme.surface)

            Section {
                Toggle("Si Antigravity échoue, Claude prend le relais", isOn: $reglages.form.repliSurClaude)
                Toggle("Si Codex échoue, Claude prend le relais", isOn: $reglages.form.codexRepliSurClaude)
                Stepper("Étapes de Claude au maximum : \(reglages.form.etapesMax)", value: $reglages.form.etapesMax, in: 1...50)
            } header: {
                Text("Relais et limites")
            } footer: {
                Text("Moins d'étapes, moins de tokens consommés, mais une grosse demande peut rester inachevée.")
            }
            .listRowBackground(Theme.surface)

            Section {
                Toggle("Sites web", isOn: $reglages.form.capturesWeb)
                Toggle("Apps iOS et macOS", isOn: $reglages.form.capturesNatif)
            } header: {
                Text("Captures automatiques des PR")
            } footer: {
                Text("GitHub Actions lance le projet et le photographie. Sur un dépôt privé, les apps iOS et macOS consomment dix fois plus de minutes que les sites.")
            }
            .listRowBackground(Theme.surface)

            Section {
                TextField(MoteursForm.brancheParDefaut, text: $reglages.form.branche)
                    .font(.callout.monospaced())
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text("Nom des branches")
            } footer: {
                Text("{issue}, {moteur} et {run} sont remplacés.")
            }
            .listRowBackground(Theme.surface)
        }
        .navigationTitle("Tri, relais et captures")
        .navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden)
        .background(Theme.fond)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if reglages.occupe {
                    ProgressView()
                } else {
                    Button("Enregistrer") { Task { await reglages.enregistrer(model.github) } }
                        .fontWeight(.semibold)
                        .disabled(!reglages.modifie)
                }
            }
        }
        .sensoryFeedback(.success, trigger: reglages.enregistrements)
        .onDisappear { reglages.annuler() }
    }

    private var explication: String? {
        guard let projet = reglages.projet else { return nil }
        if reglages.donnees?.illisible == true { return ".atelier.json est illisible : le projet suit les réglages communs. Enregistre ici pour le remplacer." }
        return "Une modification ici ne vaut que pour \(projet.partiesDepot.nom)."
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
}

/// Choix d'un modèle dans un menu ; « Autre… » permet de saisir un identifiant hors liste.
struct MenuModele: View {
    let titre: String
    let icone: String
    var couleur: Color = Theme.action
    let liste: [ChoixModele]
    @Binding var selection: String
    @State private var saisie = false
    @State private var brouillon = ""
    @FocusState private var actif: Bool

    var body: some View {
        Picker(selection: Binding(
            get: { saisie ? Modeles.autre : selection },
            set: { valeur in
                saisie = valeur == Modeles.autre
                if saisie { brouillon = selection; actif = true } else { selection = valeur }
            })) {
            ForEach(Modeles.options(liste, courant: selection)) { choix in
                Text(choix.nom).tag(choix.id)
            }
        } label: {
            Label { Text(titre) } icon: { Image(systemName: icone).foregroundStyle(couleur) }
        }
        .pickerStyle(.menu)

        if saisie {
            TextField("Identifiant du modèle", text: $brouillon)
                .font(.callout.monospaced())
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($actif)
                .onSubmit(valider)
                .onChange(of: actif) { _, encore in if !encore { valider() } }
        }
    }

    /// Enregistré à la fin de la saisie, pas à chaque lettre.
    private func valider() {
        guard saisie else { return }
        saisie = false
        selection = brouillon.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
