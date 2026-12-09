import Foundation

public struct GitHubError: LocalizedError, Equatable, Sendable {
    public let message: String
    public let status: Int
    /// Pour un fichier illisible : son sha, qui permet encore de le remplacer ou de le supprimer.
    public var sha: String?
    public var errorDescription: String? { message }
    /// Le jeton est en cause : l'écran d'erreur propose d'ouvrir les Réglages.
    public var isTokenProblem: Bool { status == 401 }

    public init(message: String, status: Int, sha: String? = nil) {
        self.message = message
        self.status = status
        self.sha = sha
    }

    static func from(status: Int) -> GitHubError {
        let messages = [
            401: "Jeton GitHub refusé : vérifie-le dans Réglages.",
            403: "Accès refusé par GitHub : droits du jeton insuffisants ou limite atteinte.",
            404: "Introuvable sur GitHub (dépôt, fichier ou droits du jeton).",
            409: "Le fichier a changé entre-temps sur GitHub. Reviens en arrière et rouvre cet écran pour repartir de sa nouvelle version.",
            422: "GitHub a refusé la demande (données invalides).",
        ]
        return GitHubError(message: messages[status] ?? "Erreur GitHub (\(status)).", status: status)
    }

    static let network = GitHubError(message: "GitHub injoignable : vérifie la connexion réseau.", status: 0)
}

public enum Engine: String, Sendable, CaseIterable, Identifiable {
    case agy, claude, codex
    public var id: String { rawValue }
    public var name: String {
        switch self { case .agy: "Antigravity"; case .claude: "Claude"; case .codex: "Codex" }
    }
}

public enum RequestState: String, Sendable {
    case enAttente = "en-attente", enCours = "en-cours", prPrete = "pr-prete", echec, fermee
    /// L'état peut encore changer sans intervention.
    public var avance: Bool { self == .enAttente || self == .enCours }
}

public struct Repo: Equatable, Sendable, Identifiable {
    public let fullName: String
    public let active: Bool
    public var id: String { fullName }
    public init(fullName: String, active: Bool) { self.fullName = fullName; self.active = active }
}

public struct AgentRequest: Equatable, Sendable, Identifiable {
    public let number: Int
    public let title: String
    public let engine: Engine?
    public let state: RequestState
    public let prURL: URL?
    public var id: Int { number }
    public init(number: Int, title: String, engine: Engine?, state: RequestState, prURL: URL?) {
        self.number = number; self.title = title; self.engine = engine; self.state = state; self.prURL = prURL
    }
}

public struct CreatedIssue: Equatable, Sendable {
    public let number: Int
    public let url: URL?
}

public struct JSONFile: Equatable, Sendable {
    public let data: JSONValue
    public let sha: String
    public init(data: JSONValue, sha: String) { self.data = data; self.sha = sha }
}

/// Client minimal de l'API REST GitHub.
public actor GitHubClient {
    private let token: String
    private let transport: HTTPTransport
    public nonisolated let atelierRepo: String
    private var login: String?
    private let api = URL(string: "https://api.github.com")!

    public init(token: String, transport: HTTPTransport = URLSession.shared, atelierRepo: String = "maestro") {
        self.token = token
        self.transport = transport
        let valide = atelierRepo.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil && atelierRepo != "." && atelierRepo != ".."
        self.atelierRepo = valide ? atelierRepo : "maestro"
    }

    // MARK: Requêtes

    private func request(_ path: String, method: String = "GET", body: Any? = nil, allow404: Bool = false) async throws -> Data? {
        var req = URLRequest(url: URL(string: path, relativeTo: api)!)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let data: Data, response: HTTPURLResponse
        do { (data, response) = try await transport.send(req) } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw GitHubError.network
        }
        if response.statusCode == 404 && allow404 { return nil }
        guard (200..<300).contains(response.statusCode) else { throw GitHubError.from(status: response.statusCode) }
        return data
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data?) throws -> T {
        do { return try JSONDecoder().decode(T.self, from: data ?? Data()) } catch {
            throw GitHubError(message: "Réponse inattendue de GitHub.", status: 0)
        }
    }

    // MARK: API

    /// Identifiant du propriétaire du jeton.
    public func me() async throws -> String {
        if let login { return login }
        struct User: Decodable { let login: String }
        let value = try decode(User.self, try await request("/user")).login
        login = value
        return value
    }

    public func listRepos() async throws -> [Repo] {
        struct R: Decodable { let full_name: String }
        let repos = try decode([R].self, try await request("/user/repos?per_page=100&affiliation=owner&sort=updated"))
        // Huit vérifications à la fois ; une vérification en échec compte comme « pas activé ».
        var actifs = [Bool](repeating: false, count: repos.count)
        for debut in stride(from: 0, to: repos.count, by: 8) {
            try Task.checkCancellation()
            await withTaskGroup(of: (Int, Bool).self) { group in
                for i in debut..<min(debut + 8, repos.count) {
                    group.addTask {
                        let marker = try? await self.request("/repos/\(repos[i].full_name)/contents/.github/workflows/agents.yml", allow404: true)
                        return (i, marker != nil)
                    }
                }
                for await (i, actif) in group { actifs[i] = actif }
            }
        }
        try Task.checkCancellation()
        return repos.enumerated().map { Repo(fullName: $1.full_name, active: actifs[$0]) }
    }

    /// Déclenche activer-projet.yml sur le dépôt de l'atelier du même propriétaire.
    public func activate(_ fullName: String) async throws {
        let owner = fullName.split(separator: "/").first.map(String.init) ?? ""
        _ = try await request("/repos/\(owner)/\(atelierRepo)/actions/workflows/activer-projet.yml/dispatches",
                              method: "POST", body: ["ref": "main", "inputs": ["repo": fullName]])
    }

    public func createIssue(_ fullName: String, title: String, body: String, labels: [String]) async throws -> CreatedIssue {
        struct R: Decodable { let number: Int; let html_url: String? }
        let r = try decode(R.self, try await request("/repos/\(fullName)/issues", method: "POST",
                                                     body: ["title": title, "body": body, "labels": labels]))
        return CreatedIssue(number: r.number, url: r.html_url.flatMap(URL.init(string:)))
    }

    public func comment(_ fullName: String, number: Int, body: String) async throws {
        _ = try await request("/repos/\(fullName)/issues/\(number)/comments", method: "POST", body: ["body": body])
    }

    /// Demandes du propriétaire seulement ; PR ouvertes depuis ce dépôt seulement (pas depuis un fork).
    public func listRequests(_ fullName: String) async throws -> [AgentRequest] {
        struct Label: Decodable { let name: String }
        struct I: Decodable { let number: Int; let title: String; let state: String?; let labels: [Label]; let pull_request: JSONValue? }
        struct HeadRepo: Decodable { let full_name: String }
        struct Head: Decodable { let repo: HeadRepo? }
        struct P: Decodable { let html_url: String; let body: String?; let state: String; let merged_at: String?; let head: Head? }

        let me = try await me()
        let creator = me.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? me
        async let issuesData = request("/repos/\(fullName)/issues?state=all&per_page=30&sort=created&direction=desc&creator=\(creator)")
        async let pullsData = request("/repos/\(fullName)/pulls?state=all&per_page=50&sort=created&direction=desc")
        let issues = try decode([I].self, try await issuesData)
        let pulls = try decode([P].self, try await pullsData)

        return issues.filter { $0.pull_request == nil }.map { issue in
            let labels = Set(issue.labels.map(\.name))
            let closes = try! Regex("(?i)\\b(closes|fixes|resolves)\\s+#\(issue.number)\\b")
            let pr = pulls.first {
                ($0.body ?? "").contains(closes) && ($0.state == "open" || $0.merged_at != nil) && $0.head?.repo?.full_name == fullName
            }
            let state: RequestState = labels.contains("agent:en-cours") ? .enCours
                : labels.contains("agent:echec") ? .echec
                : pr != nil ? .prPrete
                : issue.state == "closed" ? .fermee : .enAttente
            let engine = Engine.allCases.first { labels.contains($0.rawValue) }
            return AgentRequest(number: issue.number, title: issue.title, engine: engine, state: state, prURL: pr.flatMap { URL(string: $0.html_url) })
        }
    }

    public func readJSON(_ fullName: String, path: String) async throws -> JSONFile? {
        struct C: Decodable { let content: String; let sha: String }
        guard let data = try await request("/repos/\(fullName)/contents/\(path)", allow404: true) else { return nil }
        let file = try decode(C.self, data)
        guard let raw = Data(base64Encoded: file.content.filter { !$0.isWhitespace }),
              let value = try? JSONDecoder().decode(JSONValue.self, from: raw) else {
            throw GitHubError(message: "\(path) n'est pas un JSON valide.", status: 0, sha: file.sha)
        }
        return JSONFile(data: value, sha: file.sha)
    }

    public func writeJSON(_ fullName: String, path: String, data: JSONValue, sha: String? = nil) async throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let content = try encoder.encode(data) + Data("\n".utf8)
        var body: [String: Any] = ["message": "chore: réglages Atelier (\(path))", "content": content.base64EncodedString()]
        if let sha { body["sha"] = sha }
        _ = try await request("/repos/\(fullName)/contents/\(path)", method: "PUT", body: body)
    }

    public func deleteFile(_ fullName: String, path: String, sha: String) async throws {
        _ = try await request("/repos/\(fullName)/contents/\(path)", method: "DELETE",
                              body: ["message": "chore: réglages Atelier par défaut (\(path) supprimé)", "sha": sha])
    }
}
