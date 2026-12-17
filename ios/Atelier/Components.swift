import AtelierCore
import SwiftUI

/// État de chargement d'un écran.
enum Chargement<Valeur> {
    case enCours
    case pret(Valeur)
    case erreur(Error)
}

/// Style de carte unifié : surface propre, bordure fine, ombre douce en mode clair.
struct CarteModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var rayon: CGFloat = Theme.Rayon.carte
    var padding: CGFloat = Theme.Espace.m

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: rayon, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: rayon, style: .continuous)
                    .strokeBorder(Theme.trait, lineWidth: 1)
            )
            .shadow(color: colorScheme == .light ? .black.opacity(0.04) : .clear, radius: 10, x: 0, y: 4)
    }
}

extension View {
    func carte(rayon: CGFloat = Theme.Rayon.carte, padding: CGFloat = Theme.Espace.m) -> some View {
        modifier(CarteModifier(rayon: rayon, padding: padding))
    }
}

/// Sélecteur rapide de projet dans la barre ou l'en-tête (évite de changer d'onglet).
struct SelecteurProjet: View {
    @Environment(AppModel.self) private var model

    private var nomCourt: String {
        model.projet?.partiesDepot.nom ?? "Choisir un projet"
    }

    var body: some View {
        Menu {
            if model.reposActifs.isEmpty {
                Button {
                    model.onglet = .projets
                } label: {
                    Label("Voir les projets", systemImage: "square.stack.3d.up")
                }
            } else {
                ForEach(model.reposActifs) { repo in
                    let fav = model.estFavori(repo.fullName)
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            model.projet = repo.fullName
                        }
                    } label: {
                        if model.projet == repo.fullName {
                            Label(repo.fullName.partiesDepot.nom, systemImage: "checkmark")
                        } else if fav {
                            Label(repo.fullName.partiesDepot.nom, systemImage: "star.fill")
                        } else {
                            Text(repo.fullName.partiesDepot.nom)
                        }
                    }
                }
                Divider()
                Button {
                    model.onglet = .projets
                } label: {
                    Label("Gérer les projets…", systemImage: "slider.horizontal.3")
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "folder.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.action)
                Text(nomCourt)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.texte)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.texteDiscret)
            }
            .padding(.horizontal, 4)
        }
        .accessibilityLabel("Projet actif : \(model.projet ?? "aucun")")
        .task { await model.chargerReposSiBesoin() }
    }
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
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.body)
                    .foregroundStyle(Theme.echec)
                    .padding(.top, 1)
                Text(erreur.localizedDescription)
                    .font(.callout)
                    .foregroundStyle(Theme.texte)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: Theme.Espace.s) {
                actions
                if renvoieAuxReglages {
                    Button("Ouvrir les réglages") { model.onglet = .reglages }
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(Theme.Espace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.echec.opacity(0.08), in: RoundedRectangle(cornerRadius: Theme.Rayon.champ, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Rayon.champ, style: .continuous)
                .strokeBorder(Theme.echec.opacity(0.25), lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
        .onAppear { AccessibilityNotification.Announcement(erreur.localizedDescription).post() }
    }
}

extension ErreurView where Actions == EmptyView {
    init(erreur: Error) { self.init(erreur: erreur) { EmptyView() } }
}

/// Point pulsant pour indiquer une tâche en cours.
struct PointPulsant: View {
    let couleur: Color
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle()
                .fill(couleur.opacity(0.35))
                .frame(width: 12, height: 12)
                .scaleEffect(pulse ? 1.45 : 0.8)
                .opacity(pulse ? 0 : 0.8)
            Circle()
                .fill(couleur)
                .frame(width: 7, height: 7)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: false)) {
                pulse = true
            }
        }
    }
}

/// État d'une demande : icône + texte + couleur (jamais la couleur seule).
struct BadgeEtat: View {
    let etat: RequestState

    private var details: (String, String, Color) {
        switch etat {
        case .enAttente: ("En attente", "clock.fill", Theme.texteDiscret)
        case .enCours: ("En cours", "bolt.fill", Theme.enCours)
        case .prPrete: ("PR prête", "checkmark.circle.fill", Theme.succes)
        case .echec: ("Échec", "xmark.octagon.fill", Theme.echec)
        case .fermee: ("Fermée", "archivebox.fill", Theme.texteDiscret)
        }
    }

    var body: some View {
        let (texte, icone, couleur) = details
        HStack(spacing: 5) {
            if etat == .enCours {
                PointPulsant(couleur: couleur)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: icone)
                    .font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
            }
            Text(texte)
        }
        .font(.caption.weight(.semibold))
        .lineLimit(1)
        .foregroundStyle(couleur)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(couleur.opacity(0.13), in: Capsule())
    }
}

struct BadgeMoteur: View {
    let moteur: Engine

    var body: some View {
        let couleur = Theme.couleur(pour: moteur)
        HStack(spacing: 4) {
            Image(systemName: Theme.icone(pour: moteur))
                .font(.caption2.weight(.semibold))
                .accessibilityHidden(true)
            Text(moteur.name)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(couleur)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .lineLimit(1)
        .background(couleur.opacity(0.11), in: Capsule())
        .overlay(Capsule().strokeBorder(couleur.opacity(0.22), lineWidth: 1))
        .accessibilityLabel("Moteur : \(moteur.name)")
    }
}

/// Écran vide : pourquoi, et une action.
struct SansJeton: View {
    @Environment(AppModel.self) private var model
    let pour: String

    var body: some View {
        ContentUnavailableView {
            Label("Jeton GitHub manquant", systemImage: "key.fill")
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
            Text("Choisis d'abord un projet activé pour commencer.")
        } actions: {
            Button("Choisir un projet") { model.onglet = .projets }
                .buttonStyle(.borderedProminent)
        }
    }
}

/// Toast de confirmation flottant en haut d'écran.
struct ToastConfirmation: View {
    let texte: String

    var body: some View {
        Label(texte, systemImage: "checkmark.circle.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.succes)
            .padding(.horizontal, Theme.Espace.m)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.succes.opacity(0.3), lineWidth: 1))
            .shadow(color: .black.opacity(0.08), radius: 8, x: 0, y: 3)
            .padding(.top, 6)
            .transition(.move(edge: .top).combined(with: .opacity))
            .accessibilityAddTraits(.updatesFrequently)
    }
}

/// Bouton principal : indigo net, pleine largeur, 52 pt de haut, retour tactile fluide.
struct BoutonPrincipal: ButtonStyle {
    @Environment(\.isEnabled) private var actif

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(Theme.surAction)
            .background(
                LinearGradient(
                    colors: [Theme.actionFond, Theme.actionProfond],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .opacity(actif ? (configuration.isPressed ? 0.85 : 1) : 0.35),
                in: RoundedRectangle(cornerRadius: Theme.Rayon.champ, style: .continuous)
            )
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

/// Bouton secondaire : discret, surface claire avec bordure.
struct BoutonSecondaire: ButtonStyle {
    @Environment(\.isEnabled) private var actif

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 46)
            .foregroundStyle(actif ? Theme.texte : Theme.texteDiscret)
            .background(
                Theme.surface.opacity(configuration.isPressed ? 0.7 : 1),
                in: RoundedRectangle(cornerRadius: Theme.Rayon.champ, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Rayon.champ, style: .continuous)
                    .strokeBorder(Theme.trait, lineWidth: 1)
            )
            .opacity(actif ? 1 : 0.5)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}
