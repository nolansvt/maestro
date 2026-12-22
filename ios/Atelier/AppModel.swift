import AtelierCore
import Foundation
import Observation
import OSLog
import SwiftUI

enum Journal {
    static let suivi = Logger(subsystem: "com.nolansvt.atelier", category: "suivi")
}

enum Onglet: Hashable { case projets, demande, suivi, reglages }

enum Apparence: String, CaseIterable, Identifiable {
    case systeme, clair, sombre
    var id: String { rawValue }
    var nom: String {
        switch self {
        case .systeme: "Système"
        case .clair: "Clair"
        case .sombre: "Sombre"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .systeme: nil
        case .clair: .light
        case .sombre: .dark
        }
    }
}

struct ModeleDemande: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var titre: String
    var icone: String
    var amorce: String

    static let defauts: [ModeleDemande] = [
        ModeleDemande(titre: "Corriger un bug", icone: "ladybug", amorce: "Corrige le bug suivant : "),
        ModeleDemande(titre: "Améliorer le design", icone: "paintbrush", amorce: "Améliore le design de "),
        ModeleDemande(titre: "Nouvelle fonctionnalité", icone: "plus.app", amorce: "Ajoute une fonctionnalité pour "),
        ModeleDemande(titre: "Nettoyer le code", icone: "wrench.and.screwdriver", amorce: "Refactorise et nettoie "),
        ModeleDemande(titre: "Ajouter des tests", icone: "checkmark.shield", amorce: "Ajoute des tests unitaires pour "),
    ]
}

enum ModeAssistant: String, CaseIterable, Identifiable {
    case reformuler, questions
    var id: String { rawValue }
    var nom: String { self == .reformuler ? "Reformuler" : "Questions" }
    var nomComplet: String { self == .reformuler ? "Reformuler ma demande" : "Me poser des questions" }
    var icone: String { self == .reformuler ? "wand.and.stars" : "bubble.left.and.bubble.right" }
}

enum ChoixMoteur: String, CaseIterable, Identifiable {
    case auto, agy, claude, codex
    var id: String { rawValue }
    var nom: String {
        switch self {
        case .auto: "Auto"
        case .agy: "Antigravity"
        case .claude: "Claude"
        case .codex: "Codex"
        }
    }
    var sousTitre: String {
        switch self {
        case .auto: "Tri intelligent"
        case .agy: "Design & rapide"
        case .claude: "Tâches complexes"
        case .codex: "Code ciblé"
        }
    }
    var icone: String {
        switch self {
        case .auto: "wand.and.sparkles"
        case .agy: "sparkles"
        case .claude: "cpu"
        case .codex: "terminal"
        }
    }
    var couleur: Color {
        switch self {
        case .auto: Theme.action
        case .agy: Theme.agy
        case .claude: Theme.claude
        case .codex: Theme.codex
        }
    }
    var explication: String {
        switch self {
        case .auto: "Le tri choisit : design et petites tâches chez Antigravity, grosses tâches chez Claude."
        case .agy: "Antigravity réalisera la demande, sans tri."
        case .claude: "Claude réalisera la demande, sans tri."
        case .codex: "Codex réalisera la demande, sans tri. Si la connexion ChatGPT a expiré, Claude prend le relais."
        }
    }
}

/// Brouillon de la demande en cours ; survit au changement d'onglet.
struct Brouillon {
    enum Etape: Int { case ecrire = 0, questions = 1, ticket = 2 }
    /// Une réponse arrivée pour un ancien brouillon est ignorée.
    let id = UUID()
    var etape = Etape.ecrire
    var texte = ""
    var conversation: [ChatMessage] = []
    var issue = IssueDraft(title: "", body: "")
    var moteur = ChoixMoteur.auto
    var imageJointe: Data?
}

@Observable @MainActor
final class AppModel {
    var onglet: Onglet
    var brouillon = Brouillon()
    /// Liste des dépôts chargés, partagée pour le sélecteur rapide dans Demande et Suivi.
    var repos: [Repo] = [] {
        // Siri propose ces projets sans ouvrir l'app ni appeler GitHub.
        didSet { if !repos.isEmpty { defaults.set(reposActifs.map(\.fullName), forKey: Self.cleProjets) } }
    }
    static let cleProjets = "projetsActifs"
    /// Derniers relevés d'utilisation des moteurs.
    var releves: [UsageReading] = []
    /// Une première lecture a eu lieu : la suivante attend la fin d'une exécution.
    var utilisationLue = false
    /// Dernier état connu des demandes de chaque projet, gardé pour les vérifications en fond.
    /// Relu à chaque accès : Siri y écrit avec son propre `AppModel` pendant que l'app est en mémoire.
    var passages: [String: [Int: RequestSnapshot]] {
        get {
            defaults.data(forKey: "passages").flatMap { try? JSONDecoder().decode([String: [Int: RequestSnapshot]].self, from: $0) } ?? [:]
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) { defaults.set(data, forKey: "passages") }
        }
    }
    /// Dernière suite envoyée : GitHub met un moment à démarrer, le Suivi continue donc d'actualiser.
    var derniereSuite: Date?
    /// Message de réussite affiché brièvement en haut du Suivi.
    var annonce: String?

    private(set) var githubToken: String
    private(set) var geminiKey: String
    private(set) var claudeToken: String
    private(set) var codexAuth: String
    var atelierRepo: String { didSet { defaults.set(atelierRepo, forKey: "atelierRepo"); renouvelerClient() } }
    var modeAssistant: ModeAssistant { didSet { defaults.set(modeAssistant.rawValue, forKey: "modeAssistant") } }
    var modele: String { didSet { defaults.set(modele, forKey: "modele") } }
    var maxQuestions: Int { didSet { defaults.set(maxQuestions, forKey: "maxQuestions") } }
    var projet: String? { didSet { defaults.set(projet, forKey: "projet") } }
    var apparence: Apparence { didSet { defaults.set(apparence.rawValue, forKey: "apparence") } }
    var notificationsActives: Bool { didSet { defaults.set(notificationsActives, forKey: "notificationsActives") } }
    var favoris: Set<String> { didSet { defaults.set(Array(favoris), forKey: "favoris") } }
    var modelesDemande: [ModeleDemande] {
        didSet {
            if let data = try? JSONEncoder().encode(modelesDemande) {
                defaults.set(data, forKey: "modelesDemande")
            }
        }
    }

    let demo: Bool
    /// Gardé d'un écran à l'autre, pour ne demander l'identité du compte qu'une fois.
    private(set) var github: GitHubClient
    private let defaults: UserDefaults
    private let transport: HTTPTransport

    init(demo: Bool = ProcessInfo.processInfo.arguments.contains("-demo")) {
        self.demo = demo
        defaults = demo ? UserDefaults(suiteName: "atelier.demo")! : .standard
        transport = demo ? DemoServer() : URLSession.shared
        let jeton = demo ? "demo" : Keychain.get("github")
        let projetInitial = demo ? "nolansvt/site-perso" : defaults.string(forKey: "projet")
        githubToken = jeton
        geminiKey = demo ? "demo" : Keychain.get("gemini")
        claudeToken = demo ? "demo" : Keychain.get("claude")
        codexAuth = demo ? "demo" : Keychain.get("codex")
        atelierRepo = defaults.string(forKey: "atelierRepo") ?? "maestro"
        modeAssistant = ModeAssistant(rawValue: defaults.string(forKey: "modeAssistant") ?? "") ?? .reformuler
        modele = defaults.string(forKey: "modele") ?? Assistant.defaultModel
        maxQuestions = defaults.object(forKey: "maxQuestions") as? Int ?? 3
        projet = projetInitial
        apparence = Apparence(rawValue: defaults.string(forKey: "apparence") ?? "") ?? .sombre
        notificationsActives = defaults.bool(forKey: "notificationsActives")
        let savedFavs = defaults.stringArray(forKey: "favoris") ?? (demo ? ["nolansvt/site-perso"] : [])
        favoris = Set(savedFavs)
        if let raw = defaults.data(forKey: "modelesDemande"),
           let decoded = try? JSONDecoder().decode([ModeleDemande].self, from: raw), !decoded.isEmpty {
            modelesDemande = decoded
        } else {
            modelesDemande = ModeleDemande.defauts
        }
        github = GitHubClient(token: jeton, transport: transport, atelierRepo: defaults.string(forKey: "atelierRepo") ?? "maestro")
        onglet = jeton.isEmpty ? .reglages : (projetInitial == nil ? .projets : .demande)
    }

    var reposActifs: [Repo] {
        repos.filter(\.active).sorted { a, b in
            let fa = favoris.contains(a.fullName), fb = favoris.contains(b.fullName)
            if fa != fb { return fa }
            return a.fullName < b.fullName
        }
    }

    func basculerFavori(_ fullName: String) {
        if favoris.contains(fullName) { favoris.remove(fullName) } else { favoris.insert(fullName) }
    }

    func estFavori(_ fullName: String) -> Bool {
        favoris.contains(fullName)
    }

    func chargerReposSiBesoin() async {
        guard hasToken, repos.isEmpty else { return }
        if let liste = try? await github.listRepos() {
            repos = liste
        }
    }

    func setGithubToken(_ value: String) {
        let nouveau = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard nouveau != githubToken else { return }
        githubToken = nouveau
        repos = []
        passages = [:]
        releves = []
        utilisationLue = false
        renouvelerClient()
        if !demo { Keychain.set(githubToken, for: "github") }
    }

    func setGeminiKey(_ value: String) {
        let nouvelle = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard nouvelle != geminiKey else { return }
        geminiKey = nouvelle
        if !demo { Keychain.set(geminiKey, for: "gemini") }
    }

    func setClaudeToken(_ value: String) {
        let nouveau = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard nouveau != claudeToken else { return }
        claudeToken = nouveau
        if !demo { Keychain.set(claudeToken, for: "claude") }
    }

    func setCodexAuth(_ value: String) {
        let nouveau = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard nouveau != codexAuth else { return }
        codexAuth = nouveau
        if !demo { Keychain.set(codexAuth, for: "codex") }
    }

    var hasToken: Bool { !githubToken.isEmpty }
    var hasGeminiKey: Bool { !geminiKey.isEmpty }
    var hasClaudeToken: Bool { !claudeToken.isEmpty }
    var hasCodexAuth: Bool { !codexAuth.isEmpty }

    private func renouvelerClient() {
        github = GitHubClient(token: githubToken, transport: transport, atelierRepo: atelierRepo)
    }
    var assistant: Assistant { Assistant(apiKey: geminiKey, model: modele, transport: transport) }

    func annoncer(_ texte: String) {
        annonce = texte
        AccessibilityNotification.Announcement(texte).post()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if self?.annonce == texte { self?.annonce = nil }
        }
    }
}
