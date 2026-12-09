import AtelierCore
import SwiftUI

/// État de chargement d'un écran.
enum Chargement<Valeur> {
    case enCours
    case pret(Valeur)
    case erreur(Error)
}

/// Erreur : ce qui s'est passé et quoi faire, avec des actions pour s'en sortir.
struct ErreurView<Actions: View>: View {
    @Environment(AppModel.self) private var model
    let erreur: Error
    @ViewBuilder var actions: Actions

    private var renvoieAuxReglages: Bool {
        (erreur as? GitHubError)?.isTokenProblem == true || (erreur as? AssistantError)?.kind == .cle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Espace.s) {
            Label {
                Text(erreur.localizedDescription).foregroundStyle(Theme.texte)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.echec)
            }
            .font(.callout)
            HStack(spacing: Theme.Espace.s) {
                actions
                if renvoieAuxReglages {
                    Button("Ouvrir les réglages") { model.onglet = .reglages }
                }
            }
            .buttonStyle(.bordered)
        }
        .padding(Theme.Espace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.echec.opacity(0.1), in: RoundedRectangle(cornerRadius: Theme.Rayon.champ))
        .accessibilityElement(children: .contain)
        .onAppear { AccessibilityNotification.Announcement(erreur.localizedDescription).post() }
    }
}

extension ErreurView where Actions == EmptyView {
    init(erreur: Error) { self.init(erreur: erreur) { EmptyView() } }
}

/// État d'une demande : icône + texte + couleur (jamais la couleur seule).
struct BadgeEtat: View {
    let etat: RequestState

    private var details: (String, String, Color) {
        switch etat {
        case .enAttente: ("En attente", "clock", Theme.texteDiscret)
        case .enCours: ("En cours", "gearshape.2", Theme.enCours)
        case .prPrete: ("PR prête", "checkmark.circle", Theme.succes)
        case .echec: ("Échec", "xmark.octagon", Theme.echec)
        case .fermee: ("Fermée", "archivebox", Theme.texteDiscret)
        }
    }

    var body: some View {
        let (texte, icone, couleur) = details
        HStack(spacing: 5) {
            Image(systemName: icone).accessibilityHidden(true)
            Text(texte)
        }
            .font(.footnote.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(couleur)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .overlay(Capsule().strokeBorder(couleur.opacity(0.6)))
    }
}

struct BadgeMoteur: View {
    let moteur: Engine

    var body: some View {
        let couleur = switch moteur { case .claude: Theme.claude; case .agy: Theme.agy; case .codex: Theme.codex }
        Text(moteur.name)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(couleur)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .lineLimit(1)
            .overlay(Capsule().strokeBorder(couleur.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
            .accessibilityLabel("Moteur : \(moteur.name)")
    }
}

/// Écran vide : pourquoi, et une action.
struct SansJeton: View {
    @Environment(AppModel.self) private var model
    let pour: String

    var body: some View {
        ContentUnavailableView {
            Label("Jeton GitHub manquant", systemImage: "key")
        } description: {
            Text("Ajoute ton jeton GitHub dans Réglages pour \(pour).")
        } actions: {
            Button("Ouvrir les réglages") { model.onglet = .reglages }
                .buttonStyle(.borderedProminent)
        }
    }
}

struct SansProjet: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ContentUnavailableView {
            Label("Aucun projet choisi", systemImage: "square.stack.3d.up")
        } description: {
            Text("Choisis d'abord un projet activé.")
        } actions: {
            Button("Choisir un projet") { model.onglet = .projets }
                .buttonStyle(.borderedProminent)
        }
    }
}

/// Bouton principal : laiton, pleine largeur, 50 pt de haut.
struct BoutonPrincipal: ButtonStyle {
    @Environment(\.isEnabled) private var actif

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(Theme.surAction)
            .background(Theme.action.opacity(actif ? (configuration.isPressed ? 0.8 : 1) : 0.4), in: RoundedRectangle(cornerRadius: Theme.Rayon.champ))
    }
}
