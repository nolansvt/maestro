import AtelierCore
import Foundation
import MaestroSSH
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

enum Activation { case enCours, erreur(Error) }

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
    var releveEnCours = false
    /// Dernier relevé lancé, réussi ou non : un échec n'est pas retenté avant le délai choisi.
    var dernierReleveLance: Date?
    /// Minutes entre deux relevés automatiques, app ouverte ; 0 : jamais.
    var frequenceReleve: Int { didSet { defaults.set(frequenceReleve, forKey: "frequenceReleve") } }
    /// Activations en cours ou en échec, par projet.
    var activations: [String: Activation] = [:]
    /// Adresse du site de chaque projet, donnée à la main.
    var sites: [String: String] { didSet { defaults.set(sites, forKey: "sites") } }
    var serveurs: [SSHServer] {
        didSet { if let data = try? JSONEncoder().encode(serveurs) { defaults.set(data, forKey: "serveurs") } }
    }
    /// Commandes de serveur de chaque projet.
    var commandes: [String: ProjectCommands] {
        didSet { if let data = try? JSONEncoder().encode(commandes) { defaults.set(data, forKey: "commandes") } }
    }
    /// En démo, les secrets des serveurs restent en mémoire.
    private var secretsDemo: [String: String] = [:]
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
    /// Sujet ntfy des notifications immédiates ; vide : désactivées.
    private(set) var sujetNtfy: String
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
        sujetNtfy = demo ? "" : Keychain.get("ntfy")
        atelierRepo = defaults.string(forKey: "atelierRepo") ?? "maestro"
        modeAssistant = ModeAssistant(rawValue: defaults.string(forKey: "modeAssistant") ?? "") ?? .reformuler
        modele = defaults.string(forKey: "modele") ?? Assistant.defaultModel
        maxQuestions = defaults.object(forKey: "maxQuestions") as? Int ?? 3
        projet = projetInitial
        apparence = Apparence(rawValue: defaults.string(forKey: "apparence") ?? "") ?? .sombre
        notificationsActives = defaults.bool(forKey: "notificationsActives")
        let savedFavs = defaults.stringArray(forKey: "favoris") ?? (demo ? ["nolansvt/site-perso"] : [])
        favoris = Set(savedFavs)
        frequenceReleve = defaults.object(forKey: "frequenceReleve") as? Int ?? 30
        sites = defaults.dictionary(forKey: "sites") as? [String: String] ?? [:]
        serveurs = defaults.data(forKey: "serveurs").flatMap { try? JSONDecoder().decode([SSHServer].self, from: $0) } ?? []
        commandes = defaults.data(forKey: "commandes").flatMap { try? JSONDecoder().decode([String: ProjectCommands].self, from: $0) } ?? [:]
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

    // MARK: Notifications immédiates

    private func depotsNtfy() async throws -> [String] {
        repos = try await github.listRepos()
        // Le dépôt Maestro garde le sujet pour les projets activés plus tard.
        return ["\(try await github.me())/\(atelierRepo)"] + repos.filter(\.active).map(\.fullName)
    }

    /// Donne le sujet à tous les projets, ou à aucun.
    func activerNtfy() async throws {
        let sujet = Ntfy.newTopic()
        var faits: [String] = []
        do {
            for depot in try await depotsNtfy() where !faits.contains(depot) {
                try await github.setActionSecret(depot, name: Ntfy.secretName, value: sujet)
                faits.append(depot)
            }
        } catch {
            for depot in faits { try? await github.deleteActionSecret(depot, name: Ntfy.secretName) }
            throw error
        }
        garderSujet(sujet)
        // Sinon chaque fin de demande sonnerait deux fois.
        notificationsActives = false
    }

    func couperNtfy() async throws {
        for depot in try await depotsNtfy() { try await github.deleteActionSecret(depot, name: Ntfy.secretName) }
        garderSujet("")
    }

    private func garderSujet(_ sujet: String) {
        sujetNtfy = sujet
        if !demo { Keychain.set(sujet, for: "ntfy") }
    }

    func essayerNtfy() async throws { try await Ntfy(transport: transport).sendTest(topic: sujetNtfy) }

    var hasToken: Bool { !githubToken.isEmpty }
    var hasGeminiKey: Bool { !geminiKey.isEmpty }
    var hasClaudeToken: Bool { !claudeToken.isEmpty }
    var hasCodexAuth: Bool { !codexAuth.isEmpty }

    private func renouvelerClient() {
        github = GitHubClient(token: githubToken, transport: transport, atelierRepo: atelierRepo)
    }
    var assistant: Assistant { Assistant(apiKey: geminiKey, model: modele, transport: transport) }

    // MARK: Serveurs

    /// Mot de passe d'un serveur, ou clé privée de l'iPhone.
    private func secret(_ compte: String) -> String { demo ? secretsDemo[compte] ?? "" : Keychain.get(compte) }
    private func garder(_ valeur: String, _ compte: String) {
        if demo { secretsDemo[compte] = valeur } else { Keychain.set(valeur, for: compte) }
    }

    /// Serveur choisi pour les commandes d'un projet, s'il existe encore.
    func serveurCommandes(_ projet: String) -> SSHServer? {
        commandes[projet]?.server.flatMap { id in serveurs.first { $0.id == id } }
    }

    func motDePasse(_ serveur: SSHServer) -> String { secret("ssh.\(serveur.id)") }

    func enregistrer(_ serveur: SSHServer, motDePasse: String) {
        garder(serveur.method == .password ? motDePasse : "", "ssh.\(serveur.id)")
        if serveurs.contains(where: { $0.id == serveur.id }) {
            serveurs = serveurs.map { $0.id == serveur.id ? serveur : $0 }
        } else {
            serveurs = serveurs + [serveur]
        }
    }

    func supprimer(_ serveur: SSHServer) {
        garder("", "ssh.\(serveur.id)")
        serveurs = serveurs.filter { $0.id != serveur.id }
    }

    /// Clé SSH de cet iPhone, créée au premier besoin et commune à tous les serveurs.
    func cleSSH() -> SSHKey {
        if let cle = SSHKey(stored: secret("ssh.cle")) { return cle }
        let nouvelle = SSHKey()
        garder(nouvelle.stored, "ssh.cle")
        return nouvelle
    }

    func annoncer(_ texte: String) {
        annonce = texte
        AccessibilityNotification.Announcement(texte).post()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if self?.annonce == texte { self?.annonce = nil }
        }
    }
}
