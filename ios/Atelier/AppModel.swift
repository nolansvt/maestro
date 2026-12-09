import AtelierCore
import Foundation
import Observation
import SwiftUI

enum Onglet: Hashable { case projets, demande, suivi, reglages }

enum ModeAssistant: String, CaseIterable, Identifiable {
    case reformuler, questions
    var id: String { rawValue }
    var nom: String { self == .reformuler ? "Reformuler ma demande" : "Me poser des questions" }
}

enum ChoixMoteur: String, CaseIterable, Identifiable {
    case auto, agy, claude, codex
    var id: String { rawValue }
    var nom: String { switch self { case .auto: "Auto"; case .agy: "Antigravity"; case .claude: "Claude"; case .codex: "Codex" } }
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
    enum Etape { case ecrire, questions, ticket }
    /// Une réponse arrivée pour un ancien brouillon est ignorée.
    let id = UUID()
    var etape = Etape.ecrire
    var texte = ""
    var conversation: [ChatMessage] = []
    var issue = IssueDraft(title: "", body: "")
    var moteur = ChoixMoteur.auto
}

@Observable @MainActor
final class AppModel {
    var onglet: Onglet
    var brouillon = Brouillon()
    /// Message de réussite affiché brièvement en haut du Suivi.
    var annonce: String?

    private(set) var githubToken: String
    private(set) var geminiKey: String
    var atelierRepo: String { didSet { defaults.set(atelierRepo, forKey: "atelierRepo"); renouvelerClient() } }
    var modeAssistant: ModeAssistant { didSet { defaults.set(modeAssistant.rawValue, forKey: "modeAssistant") } }
    var modele: String { didSet { defaults.set(modele, forKey: "modele") } }
    var maxQuestions: Int { didSet { defaults.set(maxQuestions, forKey: "maxQuestions") } }
    var projet: String? { didSet { defaults.set(projet, forKey: "projet") } }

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
        atelierRepo = defaults.string(forKey: "atelierRepo") ?? "maestro"
        modeAssistant = ModeAssistant(rawValue: defaults.string(forKey: "modeAssistant") ?? "") ?? .reformuler
        modele = defaults.string(forKey: "modele") ?? Assistant.defaultModel
        maxQuestions = defaults.object(forKey: "maxQuestions") as? Int ?? 3
        projet = projetInitial
        github = GitHubClient(token: jeton, transport: transport, atelierRepo: defaults.string(forKey: "atelierRepo") ?? "maestro")
        onglet = jeton.isEmpty ? .reglages : (projetInitial == nil ? .projets : .demande)
    }

    func setGithubToken(_ value: String) {
        let nouveau = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard nouveau != githubToken else { return }
        githubToken = nouveau
        renouvelerClient()
        if !demo { Keychain.set(githubToken, for: "github") }
    }

    func setGeminiKey(_ value: String) {
        let nouvelle = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard nouvelle != geminiKey else { return }
        geminiKey = nouvelle
        if !demo { Keychain.set(geminiKey, for: "gemini") }
    }

    var hasToken: Bool { !githubToken.isEmpty }
    var hasGeminiKey: Bool { !geminiKey.isEmpty }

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
