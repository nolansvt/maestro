import AppIntents
import AtelierCore
import Foundation

/// « Envoyer une demande » pour Siri, Raccourcis et le bouton Action, sans ouvrir l'app.
struct EnvoyerDemandeIntent: AppIntent {
    static let title: LocalizedStringResource = "Envoyer une demande"
    static let description = IntentDescription("Dicte une demande : Maestro la met en forme et l'envoie à ton IA.")
    static let openAppWhenRun = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Demande", requestValueDialog: "Que veux-tu demander ?")
    var texte: String

    @Parameter(title: "Projet", description: "Vide : le projet choisi dans l'app.")
    var projet: ProjetEntity?

    @Parameter(title: "Moteur", default: .auto)
    var moteur: MoteurSiri

    /// Siri abandonne une action trop longue : passé ce délai, le texte part tel quel.
    private static let attenteAssistant = Duration.seconds(12)

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = AppModel()
        guard model.hasToken else { throw ErreurSiri.sansJeton }
        guard let cible = projet?.id ?? model.projet else { throw ErreurSiri.sansProjet }
        let propre = texte.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !propre.isEmpty else { throw $texte.needsValueError("Que veux-tu demander ?") }

        let brouillon = await model.assistant.quickDraft(propre, within: Self.attenteAssistant)
        try await requestConfirmation(dialog: "Envoyer « \(brouillon.title) » à \(cible.partiesDepot.nom) ?")
        let issue = try await model.github.createIssue(
            cible,
            title: brouillon.title,
            body: brouillon.body,
            labels: moteur == .auto ? [] : [moteur.rawValue]
        )
        model.surveiller(issue.number, projet: cible)
        model.planifierVerification()
        return .result(dialog: "Demande numéro \(issue.number) envoyée.")
    }
}

enum ErreurSiri: Error, CustomLocalizedStringResourceConvertible {
    case sansJeton, sansProjet
    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .sansJeton: "Ajoute d'abord ton jeton GitHub dans les réglages de Maestro."
        case .sansProjet: "Choisis d'abord un projet dans Maestro."
        }
    }
}

enum MoteurSiri: String, AppEnum {
    case auto, agy, claude, codex
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Moteur"
    static let caseDisplayRepresentations: [MoteurSiri: DisplayRepresentation] = [
        .auto: "Auto", .agy: "Antigravity", .claude: "Claude", .codex: "Codex",
    ]
}

struct ProjetEntity: AppEntity {
    let id: String
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Projet"
    static let defaultQuery = ProjetQuery()
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(id.partiesDepot.nom)", subtitle: "\(id)")
    }
}

/// Projets actifs retenus par l'app à son dernier chargement.
struct ProjetQuery: EntityStringQuery {
    private func tous() async -> [ProjetEntity] {
        await MainActor.run { UserDefaults.standard.stringArray(forKey: AppModel.cleProjets) ?? [] }.map(ProjetEntity.init(id:))
    }
    func entities(for identifiers: [String]) async throws -> [ProjetEntity] {
        await tous().filter { identifiers.contains($0.id) }
    }
    func entities(matching string: String) async throws -> [ProjetEntity] {
        await tous().filter { $0.id.localizedCaseInsensitiveContains(string) }
    }
    func suggestedEntities() async throws -> [ProjetEntity] { await tous() }
}

struct RaccourcisAtelier: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: EnvoyerDemandeIntent(),
            phrases: [
                "Envoyer une demande à \(.applicationName)",
                "Nouvelle demande dans \(.applicationName)",
                "Demande à \(.applicationName)",
            ],
            shortTitle: "Envoyer une demande",
            systemImageName: "square.and.pencil"
        )
    }
}
