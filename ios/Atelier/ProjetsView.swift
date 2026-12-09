import AtelierCore
import SwiftUI

struct ProjetsView: View {
    @Environment(AppModel.self) private var model
    @State private var chargement = Chargement<[Repo]>.enCours
    @State private var activations: [String: Activation] = [:]

    enum Activation { case enCours, lancee, erreur(Error) }

    var body: some View {
        NavigationStack {
            Group {
                if !model.hasToken {
                    SansJeton(pour: "voir tes dépôts")
                } else {
                    contenu
                }
            }
            .navigationTitle("Projets")
            .background(Theme.fond)
        }
        .task(id: model.hasToken) { if model.hasToken { await charger() } }
    }

    @ViewBuilder private var contenu: some View {
        switch chargement {
        case .enCours:
            ProgressView("Chargement des dépôts…").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .erreur(let e):
            ScrollView { ErreurView(erreur: e) { Button("Réessayer") { Task { await charger() } } }.padding() }
        case .pret(let repos) where repos.isEmpty:
            ContentUnavailableView("Aucun dépôt", systemImage: "tray",
                                   description: Text("Ce jeton ne voit aucun dépôt. Vérifie ses droits dans le guide du dépôt de l'atelier."))
        case .pret(let repos):
            liste(repos)
        }
    }

    private func liste(_ repos: [Repo]) -> some View {
        List {
            let actifs = repos.filter(\.active)
            let autres = repos.filter { !$0.active }
            if !actifs.isEmpty {
                Section {
                    ForEach(actifs) { repo in
                        Button {
                            model.projet = repo.fullName
                            model.onglet = .demande
                        } label: {
                            HStack {
                                Text(repo.fullName).foregroundStyle(Theme.texte)
                                Spacer()
                                if model.projet == repo.fullName {
                                    Image(systemName: "checkmark").foregroundStyle(Theme.action).accessibilityLabel("Projet choisi")
                                }
                            }
                            .frame(minHeight: 44)
                        }
                    }
                    .listRowBackground(Theme.surface)
                } header: {
                    Text("Activés")
                } footer: {
                    Text("Touche un projet pour lui écrire une demande.")
                }
            }
            if !autres.isEmpty {
                Section {
                    ForEach(autres) { repo in ligneAActiver(repo) }
                        .listRowBackground(Theme.surface)
                } header: {
                    Text("À activer")
                } footer: {
                    Text("L'activation installe le workflow, les clés et les labels. Elle prend une à deux minutes.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .refreshable { await charger() }
    }

    private func ligneAActiver(_ repo: Repo) -> some View {
        VStack(alignment: .leading, spacing: Theme.Espace.s) {
            HStack {
                Text(repo.fullName).foregroundStyle(Theme.texte)
                Spacer()
                switch activations[repo.fullName] {
                case .enCours:
                    ProgressView().accessibilityLabel("Activation en cours")
                case .lancee:
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark").accessibilityHidden(true)
                        Text("Activation lancée")
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.succes)
                default:
                    Button("Activer") {
                        activations[repo.fullName] = .enCours
                        Task { await activer(repo.fullName) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
            }
            .frame(minHeight: 44)
            if case .erreur(let e) = activations[repo.fullName] {
                ErreurView(erreur: e)
            }
        }
    }

    private func charger() async {
        if case .pret = chargement {} else { chargement = .enCours }
        do { chargement = .pret(try await model.github.listRepos()) } catch { chargement = .erreur(error) }
    }

    private func activer(_ fullName: String) async {
        activations[fullName] = .enCours
        do {
            try await model.github.activate(fullName)
            activations[fullName] = .lancee
        } catch {
            activations[fullName] = .erreur(error)
        }
    }
}
