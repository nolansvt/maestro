import AtelierCore
import SwiftUI

/// Aperçu du projet sans ouvrir de commit ni de PR. Repliée par défaut : rien n'est chargé avant le premier toucher.
struct ApercuProjetCard: View {
    @Environment(AppModel.self) private var model
    let projet: String
    let activite: ProjectActivity
    /// Change à chaque actualisation voulue : l'aperçu affiché est rechargé.
    let tour: Int

    @State private var ouvert = false
    @State private var cible = PreviewTarget.project
    @State private var chargement = Chargement<PreviewContent>.enCours
    @State private var essai = 0
    /// Ce qui est déjà affiché : replier la carte ou changer d'onglet ne recharge rien.
    @State private var affiche: Cle?

    private struct Cle: Equatable {
        let cible: PreviewTarget
        /// Dernier commit de la cible : un nouveau commit recharge l'aperçu.
        let revision: String?
        let tour: Int
        let essai: Int
        let site: String?
    }

    private var cibles: [PreviewTarget] { activite.previewTargets }

    /// Une PR mergée ou fermée disparaît des pastilles : on revient alors à la version actuelle.
    private var cibleAffichee: PreviewTarget { cibles.contains(cible) ? cible : .project }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                enTete
                if ouvert {
                    if cibles.count > 1 { pastilles }
                    etat
                    if cibleAffichee == .project { adresse }
                }
            }
            .carte(padding: 14)

            if ouvert, case .pret(let apercu) = chargement, apercu.hasVisualPreview {
                PreviewCardView(preview: apercu)
            }
        }
        .task(id: ouvert ? cle : nil) {
            if ouvert, affiche != cle { await charger(cle) }
        }
    }

    private var cle: Cle { Cle(cible: cibleAffichee, revision: activite.revision(of: cibleAffichee), tour: tour, essai: essai, site: model.sites[projet]) }

    private var enTete: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { ouvert.toggle() }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "eye")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.action)
                Text("Aperçu du projet")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.texte)
                Spacer(minLength: 4)
                Text(ouvert ? "Masquer" : "Afficher")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.action)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.texteDiscret)
                    .rotationEffect(.degrees(ouvert ? 180 : 0))
            }
            .frame(minHeight: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ouvert ? "Masquer l'aperçu du projet" : "Afficher l'aperçu du projet")
    }

    private var pastilles: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(cibles) { c in
                    let actif = c == cibleAffichee
                    Button {
                        cible = c
                    } label: {
                        Text(nom(c))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(actif ? Theme.surAction : Theme.texte)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(actif ? Theme.actionFond : Theme.surfaceHaute, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(actif ? .isSelected : [])
                }
            }
        }
    }

    @ViewBuilder private var etat: some View {
        switch chargement {
        case .enCours:
            ProgressView("Chargement de l'aperçu…")
                .font(.footnote)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
        case .erreur(let e):
            ErreurView(erreur: e) { Button("Réessayer") { essai += 1 } }
        case .pret(let apercu) where !apercu.hasVisualPreview:
            Text(messageVide)
                .font(.footnote)
                .foregroundStyle(Theme.texteDiscret)
                .fixedSize(horizontal: false, vertical: true)
        case .pret:
            EmptyView()
        }
    }

    private var adresse: some View {
        ChampSite(projet: projet)
            .font(.footnote)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Theme.fond, in: RoundedRectangle(cornerRadius: Theme.Rayon.puce, style: .continuous))
    }

    private var messageVide: String {
        switch cibleAffichee {
        case .project:
            "Ce projet a besoin d'un serveur pour s'afficher, ou n'a pas de visuel. S'il est en ligne, donne son adresse ci-dessous."
        case .pull:
            "Cette PR n'a pas de rendu visuel. Ouvre-la dans la liste pour lire son diff."
        }
    }

    private func nom(_ cible: PreviewTarget) -> String {
        switch cible {
        case .project: "Version actuelle"
        case .pull(let numero, _): "PR #\(numero)"
        }
    }

    private func charger(_ cle: Cle) async {
        chargement = .enCours
        affiche = nil
        do {
            let apercu = try await apercu(cle.cible)
            if !Task.isCancelled {
                chargement = .pret(apercu)
                affiche = cle
            }
        } catch {
            if !Task.isCancelled { chargement = .erreur(error) }
        }
    }

    private func apercu(_ cible: PreviewTarget) async throws -> PreviewContent {
        switch cible {
        case .project:
            return try await model.github.buildProjectPreview(projet, site: model.sites[projet].flatMap { SiteAddress.url(from: $0) })
        case .pull(let numero, let demande):
            let pr = try await model.github.getPullDetail(projet, prNumber: numero)
            let commentaires = if let demande { try await model.github.listIssueComments(projet, number: demande) } else { [IssueComment]() }
            return try await model.github.buildPreview(projet, pr: pr, comments: commentaires)
        }
    }
}
