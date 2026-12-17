import AtelierCore
import SwiftUI

struct ProjetsView: View {
    @Environment(AppModel.self) private var model
    @State private var chargement = Chargement<[Repo]>.enCours
    @State private var activations: [String: Activation] = [:]
    @State private var recherche = ""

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
            ProgressView("Chargement des dépôts…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .erreur(let e):
            ScrollView {
                ErreurView(erreur: e) {
                    Button("Réessayer") { Task { await charger() } }
                }
                .padding()
            }
        case .pret(let repos) where repos.isEmpty:
            ContentUnavailableView(
                "Aucun dépôt",
                systemImage: "tray",
                description: Text("Ce jeton ne voit aucun dépôt. Vérifie ses droits dans le guide du dépôt de l'atelier.")
            )
        case .pret(let repos):
            liste(repos)
        }
    }

    private func filtrer(_ repos: [Repo]) -> [Repo] {
        let q = recherche.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return repos }
        return repos.filter { $0.fullName.localizedCaseInsensitiveContains(q) }
    }

    private func liste(_ repos: [Repo]) -> some View {
        let filtres = filtrer(repos)
        let actifs = filtres.filter(\.active)
        let epingles = actifs.filter { model.estFavori($0.fullName) }
        let autresActifs = actifs.filter { !model.estFavori($0.fullName) }
        let autres = filtres.filter { !$0.active }

        return ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Espace.l) {
                if filtres.isEmpty {
                    ContentUnavailableView.search(text: recherche)
                        .padding(.top, Theme.Espace.xl)
                } else {
                    if !epingles.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            enTeteSection("Épinglés", compte: epingles.count)
                            VStack(spacing: 10) {
                                ForEach(epingles) { repo in
                                    carteActif(repo)
                                }
                            }
                        }
                    }

                    if !autresActifs.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            enTeteSection("Projets actifs", compte: autresActifs.count)
                            VStack(spacing: 10) {
                                ForEach(autresActifs) { repo in
                                    carteActif(repo)
                                }
                            }
                            Text("Touche un projet pour lui écrire une demande, ou l'étoile pour l'épingler.")
                                .font(.footnote)
                                .foregroundStyle(Theme.texteDiscret)
                                .padding(.horizontal, 4)
                        }
                    }

                    if !autres.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            enTeteSection("À activer", compte: autres.count)
                            VStack(spacing: 10) {
                                ForEach(autres) { repo in
                                    carteAActiver(repo)
                                }
                            }
                            Text("L'activation installe le workflow, les clés et les labels. Elle prend une à deux minutes.")
                                .font(.footnote)
                                .foregroundStyle(Theme.texteDiscret)
                                .padding(.horizontal, 4)
                        }
                    }
                }
            }
            .padding(Theme.Espace.m)
        }
        .searchable(text: $recherche, prompt: "Rechercher un dépôt")
        .refreshable { await charger() }
    }

    private func enTeteSection(_ titre: String, compte: Int) -> some View {
        HStack(spacing: 8) {
            Text(titre)
                .font(.titre(.subheadline))
                .foregroundStyle(Theme.texteDiscret)
                .textCase(.uppercase)
            Text("\(compte)")
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Theme.texteDiscret)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Theme.surfaceHaute, in: Capsule())
        }
        .padding(.horizontal, 4)
    }

    private func carteActif(_ repo: Repo) -> some View {
        let choisi = model.projet == repo.fullName
        let fav = model.estFavori(repo.fullName)
        let parties = repo.fullName.partiesDepot

        return HStack(spacing: 10) {
            Button {
                model.projet = repo.fullName
                model.onglet = .demande
            } label: {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(choisi ? Theme.actionFond : Theme.action.opacity(0.12))
                            .frame(width: 42, height: 42)
                        Image(systemName: choisi ? "checkmark.circle.fill" : "folder.fill")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(choisi ? Theme.surAction : Theme.action)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(parties.nom)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Theme.texte)
                            .lineLimit(1)
                        if !parties.owner.isEmpty {
                            Text(parties.owner)
                                .font(.caption)
                                .foregroundStyle(Theme.texteDiscret)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 4)

                    if choisi {
                        Text("Actif")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.action)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Theme.action.opacity(0.12), in: Capsule())
                    }
                }
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    model.basculerFavori(repo.fullName)
                }
            } label: {
                Image(systemName: fav ? "star.fill" : "star")
                    .font(.subheadline)
                    .foregroundStyle(fav ? Theme.enCours : Theme.texteDiscret.opacity(0.6))
                    .frame(width: 34, height: 34)
                    .background((fav ? Theme.enCours.opacity(0.12) : Theme.surfaceHaute.opacity(0.6)), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(fav ? "Retirer des favoris" : "Épingler en favori")
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Rayon.carte, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Rayon.carte, style: .continuous)
                .strokeBorder(choisi ? Theme.action.opacity(0.65) : Theme.trait, lineWidth: choisi ? 1.5 : 1)
        )
        .accessibilityElement(children: .contain)
    }

    private func carteAActiver(_ repo: Repo) -> some View {
        let parties = repo.fullName.partiesDepot

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.surfaceHaute)
                        .frame(width: 42, height: 42)
                    Image(systemName: "shippingbox")
                        .font(.body.weight(.medium))
                        .foregroundStyle(Theme.texteDiscret)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(parties.nom)
                        .font(.body.weight(.medium))
                        .foregroundStyle(Theme.texte)
                        .lineLimit(1)
                    if !parties.owner.isEmpty {
                        Text(parties.owner)
                            .font(.caption)
                            .foregroundStyle(Theme.texteDiscret)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                switch activations[repo.fullName] {
                case .enCours:
                    ProgressView()
                        .accessibilityLabel("Activation en cours")
                case .lancee:
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill").accessibilityHidden(true)
                        Text("Lancée")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.succes)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Theme.succes.opacity(0.12), in: Capsule())
                default:
                    Button("Activer") {
                        activations[repo.fullName] = .enCours
                        Task { await activer(repo.fullName) }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.action)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Theme.action.opacity(0.11), in: Capsule())
                }
            }

            if case .erreur(let e) = activations[repo.fullName] {
                ErreurView(erreur: e)
            }
        }
        .carte(padding: 14)
    }

    private func charger() async {
        if case .pret = chargement {} else { chargement = .enCours }
        do {
            let repos = try await model.github.listRepos()
            model.repos = repos
            chargement = .pret(repos)
        } catch {
            chargement = .erreur(error)
        }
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
