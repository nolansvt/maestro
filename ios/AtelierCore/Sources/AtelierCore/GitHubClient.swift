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

public enum RequestState: String, Sendable, Codable {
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
    public let prNumber: Int?
    public let prURL: URL?
    /// Faux quand la PR liée est déjà mergée (l'état reste alors « PR prête »).
    public let isPullOpen: Bool
    /// Dernier commit de la PR liée.
    public let pullHead: String?
    /// Résumé écrit par l'IA dans la PR liée.
    public let summary: String?
    public var id: Int { number }
    public init(number: Int, title: String, engine: Engine?, state: RequestState, prNumber: Int? = nil, prURL: URL?, isPullOpen: Bool = false, pullHead: String? = nil, summary: String? = nil) {
        self.number = number; self.title = title; self.engine = engine; self.state = state
        self.prNumber = prNumber; self.prURL = prURL; self.isPullOpen = isPullOpen; self.pullHead = pullHead
        self.summary = summary
    }
}

public struct IssueComment: Equatable, Sendable, Identifiable {
    public let id: Int
    public let author: String
    public let body: String
    public let createdAt: Date?

    public init(id: Int, author: String, body: String, createdAt: Date?) {
        self.id = id; self.author = author; self.body = body; self.createdAt = createdAt
    }
}

public struct PullFile: Equatable, Sendable, Identifiable {
    public let filename: String
    public let status: String
    public let additions: Int
    public let deletions: Int
    public let patch: String?
    public var id: String { filename }

    public init(filename: String, status: String, additions: Int, deletions: Int, patch: String?) {
        self.filename = filename; self.status = status; self.additions = additions; self.deletions = deletions; self.patch = patch
    }
}

public struct PullDetails: Equatable, Sendable {
    public let number: Int
    public let title: String
    public let body: String
    public let state: String
    public let mergeableState: String?
    public let headBranch: String?
    public let baseBranch: String?
    public let additions: Int
    public let deletions: Int
    public let changedFiles: Int
    public let url: URL?
    public let files: [PullFile]
    /// Dernier commit de la PR : seul repère fiable quand elle vient d'un fork.
    public let headSha: String?

    public var isOpen: Bool { state == "open" }
    public var isMerged: Bool { state == "merged" }

    public init(
        number: Int, title: String, body: String, state: String, mergeableState: String?,
        headBranch: String?, baseBranch: String?, additions: Int, deletions: Int,
        changedFiles: Int, url: URL?, files: [PullFile], headSha: String? = nil
    ) {
        self.number = number; self.title = title; self.body = body; self.state = state
        self.mergeableState = mergeableState; self.headBranch = headBranch; self.baseBranch = baseBranch
        self.additions = additions; self.deletions = deletions; self.changedFiles = changedFiles
        self.url = url; self.files = files; self.headSha = headSha
    }
}

public struct RequestDetail: Equatable, Sendable {
    public let comments: [IssueComment]
    public let pull: PullDetails?

    public init(comments: [IssueComment], pull: PullDetails?) {
        self.comments = comments; self.pull = pull
    }
}

public struct WorkflowRun: Equatable, Sendable, Identifiable {
    public let id: Int
    public let name: String
    public let status: String
    public let conclusion: String?
    public let headBranch: String?
    public let createdAt: Date?
    public let url: URL?
    /// Titre de la demande qui a lancé l'exécution.
    public let displayTitle: String?

    public var isActive: Bool { status == "in_progress" || status == "queued" || status == "waiting" }

    public init(id: Int, name: String, status: String, conclusion: String?, headBranch: String?, createdAt: Date?, url: URL?, displayTitle: String? = nil) {
        self.id = id; self.name = name; self.status = status; self.conclusion = conclusion
        self.headBranch = headBranch; self.createdAt = createdAt; self.url = url; self.displayTitle = displayTitle
    }
}

public struct WorkflowStep: Equatable, Sendable, Identifiable {
    public let number: Int
    public let name: String
    public let status: String
    public let conclusion: String?
    public var id: Int { number }

    public init(number: Int, name: String, status: String, conclusion: String?) {
        self.number = number; self.name = name; self.status = status; self.conclusion = conclusion
    }
}

public struct WorkflowJob: Equatable, Sendable, Identifiable {
    public let id: Int
    public let name: String
    public let status: String
    public let conclusion: String?
    public let steps: [WorkflowStep]

    public init(id: Int, name: String, status: String, conclusion: String?, steps: [WorkflowStep]) {
        self.id = id; self.name = name; self.status = status; self.conclusion = conclusion; self.steps = steps
    }
}

public struct TextFile: Equatable, Sendable {
    public let content: String
    public let sha: String
    public init(content: String, sha: String) { self.content = content; self.sha = sha }
}

public enum ProjectType: String, Equatable, Sendable {
    case web, ios, android, backend, autre

    public var nom: String {
        switch self {
        case .web: "Web"
        case .ios: "App iOS"
        case .android: "Android"
        case .backend: "Backend / CLI"
        case .autre: "Projet"
        }
    }

    public var icone: String {
        switch self {
        case .web: "globe"
        case .ios: "iphone"
        case .android: "apps.iphone"
        case .backend: "terminal"
        case .autre: "doc.text"
        }
    }
}

public struct PreviewCapture: Equatable, Sendable, Identifiable {
    public let name: String
    public let data: Data
    public var id: String { name }
    public init(name: String, data: Data) { self.name = name; self.data = data }
}

public struct PreviewContent: Equatable, Sendable {
    public let projectType: ProjectType
    public let liveURL: URL?
    public let inlineHTML: String?
    public let svgMarkup: String?
    public let svgFilename: String?
    public let imageURLs: [URL]
    public let highlights: [String]
    /// Captures prises par GitHub Actions sur la branche de la PR.
    public let captures: [PreviewCapture]

    public var hasVisualPreview: Bool {
        liveURL != nil || inlineHTML != nil || svgMarkup != nil || !imageURLs.isEmpty || !captures.isEmpty
    }

    public init(
        projectType: ProjectType,
        liveURL: URL? = nil,
        inlineHTML: String? = nil,
        svgMarkup: String? = nil,
        svgFilename: String? = nil,
        imageURLs: [URL] = [],
        highlights: [String] = [],
        captures: [PreviewCapture] = []
    ) {
        self.projectType = projectType
        self.liveURL = liveURL
        self.inlineHTML = inlineHTML
        self.svgMarkup = svgMarkup
        self.svgFilename = svgFilename
        self.imageURLs = imageURLs
        self.highlights = highlights
        self.captures = captures
    }
}

public struct RepoCommit: Equatable, Sendable, Identifiable {
    public let sha: String
    public let message: String
    public let author: String
    public let date: Date?
    public let url: URL?
    public let isFromAgent: Bool
    public var id: String { sha }
    public var shortSha: String { String(sha.prefix(7)) }

    public init(sha: String, message: String, author: String, date: Date?, url: URL?, isFromAgent: Bool) {
        self.sha = sha
        self.message = message
        self.author = author
        self.date = date
        self.url = url
        self.isFromAgent = isFromAgent
    }
}

public struct ExternalPullRequest: Equatable, Sendable, Identifiable {
    public let number: Int
    public let title: String
    public let state: String
    public let author: String
    public let branch: String?
    public let updatedAt: Date?
    public let url: URL?
    /// Dernier commit de la PR.
    public let head: String?
    public var id: Int { number }

    public init(number: Int, title: String, state: String, author: String, branch: String?, updatedAt: Date?, url: URL?, head: String? = nil) {
        self.number = number
        self.title = title
        self.state = state
        self.author = author
        self.branch = branch
        self.updatedAt = updatedAt
        self.url = url
        self.head = head
    }
}

public struct ProjectActivity: Equatable, Sendable {
    public let requests: [AgentRequest]
    public let commits: [RepoCommit]
    public let externalPRs: [ExternalPullRequest]

    public var isEmpty: Bool { requests.isEmpty && commits.isEmpty && externalPRs.isEmpty }

    public init(requests: [AgentRequest], commits: [RepoCommit], externalPRs: [ExternalPullRequest]) {
        self.requests = requests
        self.commits = commits
        self.externalPRs = externalPRs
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

    func request(_ path: String, method: String = "GET", body: Any? = nil, allow404: Bool = false, accept: String = "application/vnd.github+json") async throws -> Data? {
        // GitHub autorise 60 s de cache : sans ceci, un réglage relu juste après son enregistrement garde l'ancienne valeur.
        var req = URLRequest(url: URL(string: path, relativeTo: api)!, cachePolicy: .reloadIgnoringLocalCacheData)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue(accept, forHTTPHeaderField: "Accept")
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

    func decode<T: Decodable>(_ type: T.Type, _ data: Data?) throws -> T {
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

    /// Déclenche amorce.yml manuellement sur le dépôt de l'atelier pour lancer la fenêtre de 5 h maintenant.
    public func triggerAmorce() async throws {
        let owner = try await me()
        _ = try await request("/repos/\(owner)/\(atelierRepo)/actions/workflows/amorce.yml/dispatches",
                              method: "POST", body: ["ref": "main"])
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
        try await fetchRequestsAndPulls(fullName).requests
    }

    /// Commits récents de la branche par défaut (dépôt vide → tableau vide).
    public func listCommits(_ fullName: String, limit: Int = 20) async throws -> [RepoCommit] {
        struct AuthorInfo: Decodable { let name: String?; let date: String? }
        struct CommitDetail: Decodable { let message: String; let author: AuthorInfo? }
        struct GHUser: Decodable { let login: String }
        struct C: Decodable { let sha: String; let html_url: String?; let commit: CommitDetail; let author: GHUser? }

        let data: Data?
        do {
            data = try await request("/repos/\(fullName)/commits?per_page=\(limit)")
        } catch let e as GitHubError where e.status == 409 {
            return []
        }
        let items = try decode([C].self, data)
        return items.map { item in
            let firstLine = item.commit.message.split(whereSeparator: \.isNewline).first.map(String.init) ?? item.commit.message
            let authorName = item.author?.login ?? item.commit.author?.name ?? "Inconnu"
            let date = item.commit.author?.date.flatMap(Self.parseISO8601)
            let lower = firstLine.lowercased()
            let isAgent = lower.hasPrefix("agent(") || ["atelier", "maestro"].contains { lower.hasPrefix("chore: réglages \($0)") }
            return RepoCommit(
                sha: item.sha,
                message: firstLine,
                author: authorName,
                date: date,
                url: item.html_url.flatMap(URL.init(string:)),
                isFromAgent: isAgent
            )
        }
    }

    /// Demandes Atelier + commits récents + PRs ouvertes/mergées hors-app.
    public func listActivity(_ fullName: String) async throws -> ProjectActivity {
        async let reqAndPulls = fetchRequestsAndPulls(fullName)
        async let commits = listCommits(fullName)
        let (rp, c) = try await (reqAndPulls, commits)
        return ProjectActivity(requests: rp.requests, commits: c, externalPRs: rp.externalPRs)
    }

    private func fetchRequestsAndPulls(_ fullName: String) async throws -> (requests: [AgentRequest], externalPRs: [ExternalPullRequest]) {
        struct Label: Decodable { let name: String }
        struct I: Decodable { let number: Int; let title: String; let state: String?; let labels: [Label]; let pull_request: JSONValue? }
        struct HeadRepo: Decodable { let full_name: String }
        struct Head: Decodable { let ref: String?; let sha: String?; let repo: HeadRepo? }
        struct User: Decodable { let login: String }
        struct P: Decodable {
            let number: Int?
            let title: String?
            let html_url: String
            let body: String?
            let state: String
            let merged_at: String?
            let updated_at: String?
            let user: User?
            let head: Head?
        }

        let me = try await me()
        let creator = me.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? me
        async let issuesData = request("/repos/\(fullName)/issues?state=all&per_page=30&sort=created&direction=desc&creator=\(creator)")
        async let pullsData = request("/repos/\(fullName)/pulls?state=all&per_page=50&sort=created&direction=desc")
        let issues = try decode([I].self, try await issuesData)
        let pulls = try decode([P].self, try await pullsData)

        var linkedPRURLs = Set<String>()
        let requests = issues.filter { $0.pull_request == nil }.map { issue in
            let labels = Set(issue.labels.map(\.name))
            let closes = try! Regex("(?i)\\b(closes|fixes|resolves)\\s+#\(issue.number)\\b")
            let pr = pulls.first {
                ($0.body ?? "").contains(closes) && ($0.state == "open" || $0.merged_at != nil) && $0.head?.repo?.full_name == fullName
            }
            if let pr { linkedPRURLs.insert(pr.html_url) }
            let state: RequestState = labels.contains("agent:en-cours") ? .enCours
                : labels.contains("agent:echec") ? .echec
                : pr != nil ? .prPrete
                : issue.state == "closed" ? .fermee : .enAttente
            let engine = Engine.allCases.first { labels.contains($0.rawValue) }
            return AgentRequest(number: issue.number, title: issue.title, engine: engine, state: state, prNumber: pr?.number,
                                prURL: pr.flatMap { URL(string: $0.html_url) }, isPullOpen: pr?.state == "open", pullHead: pr?.head?.sha,
                                summary: pr?.body.flatMap(WorkReport.summary(ofPull:)))
        }

        let externalPRs = pulls.compactMap { pr -> ExternalPullRequest? in
            guard !linkedPRURLs.contains(pr.html_url), let number = pr.number, let title = pr.title else { return nil }
            let status = pr.merged_at != nil ? "merged" : pr.state
            return ExternalPullRequest(
                number: number,
                title: title,
                state: status,
                author: pr.user?.login ?? "Inconnu",
                branch: pr.head?.ref,
                updatedAt: pr.updated_at.flatMap(Self.parseISO8601),
                url: URL(string: pr.html_url),
                head: pr.head?.sha
            )
        }

        return (requests, externalPRs)
    }

    static func parseISO8601(_ raw: String) -> Date? {
        let withFrac = ISO8601DateFormatter()
        withFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFrac.date(from: raw) { return d }
        return ISO8601DateFormatter().date(from: raw)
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

    /// Rend le sha du fichier écrit, à fournir pour l'écriture suivante.
    @discardableResult
    public func writeJSON(_ fullName: String, path: String, data: JSONValue, sha: String? = nil) async throws -> String? {
        struct R: Decodable { struct C: Decodable { let sha: String }; let content: C? }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let content = try encoder.encode(data) + Data("\n".utf8)
        var body: [String: Any] = ["message": "chore: réglages Maestro (\(path))", "content": content.base64EncodedString()]
        if let sha { body["sha"] = sha }
        let reponse = try await request("/repos/\(fullName)/contents/\(path)", method: "PUT", body: body)
        return reponse.flatMap { try? JSONDecoder().decode(R.self, from: $0) }?.content?.sha
    }

    public func deleteFile(_ fullName: String, path: String, sha: String) async throws {
        _ = try await request("/repos/\(fullName)/contents/\(path)", method: "DELETE",
                              body: ["message": "chore: réglages Maestro par défaut (\(path) supprimé)", "sha": sha])
    }

    /// Détails d'une demande : commentaires de l'issue + détails et fichiers de la PR liée.
    public func getRequestDetail(_ fullName: String, issueNumber: Int, prNumber: Int?) async throws -> RequestDetail {
        async let comments = listIssueComments(fullName, number: issueNumber)
        if let prNumber {
            async let pull = getPullDetail(fullName, prNumber: prNumber)
            return try await RequestDetail(comments: comments, pull: pull)
        }
        return try await RequestDetail(comments: comments, pull: nil)
    }

    public func listIssueComments(_ fullName: String, number: Int) async throws -> [IssueComment] {
        struct User: Decodable { let login: String }
        struct C: Decodable { let id: Int; let body: String?; let created_at: String?; let user: User? }
        // Les plus récents sont à la fin : chaque suite en ajoute, il faut lire toutes les pages.
        let parPage = 100, pagesMax = 5
        var items: [C] = []
        for page in 1...pagesMax {
            let lot = try decode([C].self, try await request("/repos/\(fullName)/issues/\(number)/comments?per_page=\(parPage)&page=\(page)"))
            items += lot
            if lot.count < parPage { break }
        }
        return items.map {
            IssueComment(
                id: $0.id,
                author: $0.user?.login ?? "Inconnu",
                body: $0.body ?? "",
                createdAt: $0.created_at.flatMap(Self.parseISO8601)
            )
        }
    }

    public func getPullDetail(_ fullName: String, prNumber: Int) async throws -> PullDetails {
        struct Branch: Decodable { let ref: String?; let sha: String? }
        struct P: Decodable {
            let number: Int
            let title: String
            let body: String?
            let state: String
            let merged: Bool?
            let merged_at: String?
            let mergeable_state: String?
            let html_url: String?
            let additions: Int?
            let deletions: Int?
            let changed_files: Int?
            let head: Branch?
            let base: Branch?
        }
        struct F: Decodable {
            let filename: String
            let status: String
            let additions: Int
            let deletions: Int
            let patch: String?
        }

        async let prData = request("/repos/\(fullName)/pulls/\(prNumber)")
        async let filesData = request("/repos/\(fullName)/pulls/\(prNumber)/files?per_page=50")
        let pr = try decode(P.self, try await prData)
        let files = try decode([F].self, try await filesData)
        let status = (pr.merged == true || pr.merged_at != nil) ? "merged" : pr.state
        return PullDetails(
            number: pr.number,
            title: pr.title,
            body: pr.body ?? "",
            state: status,
            mergeableState: pr.mergeable_state,
            headBranch: pr.head?.ref,
            baseBranch: pr.base?.ref,
            additions: pr.additions ?? files.reduce(0) { $0 + $1.additions },
            deletions: pr.deletions ?? files.reduce(0) { $0 + $1.deletions },
            changedFiles: pr.changed_files ?? files.count,
            url: pr.html_url.flatMap(URL.init(string:)),
            files: files.map { PullFile(filename: $0.filename, status: $0.status, additions: $0.additions, deletions: $0.deletions, patch: $0.patch) },
            headSha: pr.head?.sha
        )
    }

    public func mergePull(_ fullName: String, number: Int, method: String = "squash") async throws {
        _ = try await request("/repos/\(fullName)/pulls/\(number)/merge", method: "PUT", body: ["merge_method": method])
    }

    public func closePull(_ fullName: String, number: Int) async throws {
        _ = try await request("/repos/\(fullName)/pulls/\(number)", method: "PATCH", body: ["state": "closed"])
    }

    /// Vérifie la validité du jeton GitHub et renvoie le login.
    public func testConnection() async throws -> String {
        login = nil
        return try await me()
    }

    /// Liste les exécutions récentes de GitHub Actions.
    public func listWorkflowRuns(_ fullName: String, limit: Int = 10) async throws -> [WorkflowRun] {
        try await listRuns("/repos/\(fullName)/actions/runs?per_page=\(limit)")
    }

    func listRuns(_ path: String) async throws -> [WorkflowRun] {
        struct Run: Decodable {
            let id: Int
            let name: String?
            let status: String
            let conclusion: String?
            let head_branch: String?
            let created_at: String?
            let html_url: String?
            let display_title: String?
        }
        struct Wrapper: Decodable { let workflow_runs: [Run] }
        let data = try await request(path)
        let wrapper = try decode(Wrapper.self, data)
        return wrapper.workflow_runs.map {
            WorkflowRun(
                id: $0.id,
                name: $0.name ?? "Workflow",
                status: $0.status,
                conclusion: $0.conclusion,
                headBranch: $0.head_branch,
                createdAt: $0.created_at.flatMap(Self.parseISO8601),
                url: $0.html_url.flatMap(URL.init(string:)),
                displayTitle: $0.display_title
            )
        }
    }

    /// Annule un workflow GitHub Actions en cours.
    public func cancelWorkflowRun(_ fullName: String, runId: Int) async throws {
        _ = try await request("/repos/\(fullName)/actions/runs/\(runId)/cancel", method: "POST")
    }

    /// Téléverse une image jointe dans `.atelier/attachments/` et renvoie son URL d'affichage.
    public func uploadAttachment(_ fullName: String, filename: String, data: Data) async throws -> URL? {
        struct ContentResp: Decodable { let download_url: String?; let html_url: String? }
        struct Wrapper: Decodable { let content: ContentResp? }
        let safeName = filename.replacingOccurrences(of: "[^A-Za-z0-9._-]", with: "-", options: .regularExpression)
        let path = ".atelier/attachments/\(safeName)"
        let respData = try await request(
            "/repos/\(fullName)/contents/\(path)",
            method: "PUT",
            body: ["message": "chore: pièce jointe Maestro (\(safeName))", "content": data.base64EncodedString()]
        )
        let wrapper = try? JSONDecoder().decode(Wrapper.self, from: respData ?? Data())
        if let dl = wrapper?.content?.download_url, let url = URL(string: dl) { return url }
        if let html = wrapper?.content?.html_url, let url = URL(string: html) { return url }
        return URL(string: "https://raw.githubusercontent.com/\(fullName)/main/\(path)")
    }

    /// Lit le contenu texte brut d'un fichier du dépôt sur une branche donnée.
    public func readTextFile(_ fullName: String, path: String, ref: String? = nil) async throws -> String? {
        try await readTextFileWithSHA(fullName, path: path, ref: ref)?.content
    }

    /// Lit un fichier texte avec son SHA (utile pour éditer AGENTS.md).
    public func readTextFileWithSHA(_ fullName: String, path: String, ref: String? = nil) async throws -> TextFile? {
        struct C: Decodable { let content: String?; let sha: String? }
        let encodedPath = path.split(separator: "/").map { $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }.joined(separator: "/")
        let query = ref.flatMap { r in r.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed).map { "?ref=\($0)" } } ?? ""
        guard let data = try await request("/repos/\(fullName)/contents/\(encodedPath)\(query)", allow404: true) else { return nil }
        let file = try decode(C.self, data)
        guard let b64 = file.content, let raw = Data(base64Encoded: b64.filter { !$0.isWhitespace }),
              let text = String(data: raw, encoding: .utf8) else { return nil }
        return TextFile(content: text, sha: file.sha ?? "")
    }

    /// Écrit un fichier texte sur GitHub (ex. AGENTS.md).
    public func writeTextFile(_ fullName: String, path: String, content: String, message: String, sha: String? = nil) async throws {
        var body: [String: Any] = ["message": message, "content": Data(content.utf8).base64EncodedString()]
        if let sha { body["sha"] = sha }
        _ = try await request("/repos/\(fullName)/contents/\(path)", method: "PUT", body: body)
    }

    /// Crée ou met à jour un secret GitHub Actions chiffré en NaCl SealedBox.
    public func setActionSecret(_ fullName: String, name: String, value: String) async throws {
        struct PubKey: Decodable { let key_id: String; let key: String }
        let keyResp = try decode(PubKey.self, try await request("/repos/\(fullName)/actions/secrets/public-key"))
        guard let pubData = Data(base64Encoded: keyResp.key),
              let sealed = try? SealedBox.seal(Data(value.utf8), recipientPublicKey: pubData) else {
            throw GitHubError(message: "Impossible de chiffrer le secret \(name).", status: 0)
        }
        _ = try await request(
            "/repos/\(fullName)/actions/secrets/\(name)",
            method: "PUT",
            body: ["encrypted_value": sealed.base64EncodedString(), "key_id": keyResp.key_id]
        )
    }

    /// Retire un secret Actions ; sans effet s'il n'existe pas.
    public func deleteActionSecret(_ fullName: String, name: String) async throws {
        _ = try await request("/repos/\(fullName)/actions/secrets/\(name)", method: "DELETE", allow404: true)
    }

    /// Liste les jobs et étapes d'un run GitHub Actions (pour diagnostiquer un échec).
    public func listRunJobs(_ fullName: String, runId: Int) async throws -> [WorkflowJob] {
        struct S: Decodable { let number: Int; let name: String; let status: String; let conclusion: String? }
        struct J: Decodable { let id: Int; let name: String; let status: String; let conclusion: String?; let steps: [S]? }
        struct Wrapper: Decodable { let jobs: [J] }
        let w = try decode(Wrapper.self, try await request("/repos/\(fullName)/actions/runs/\(runId)/jobs"))
        return w.jobs.map { j in
            WorkflowJob(
                id: j.id, name: j.name, status: j.status, conclusion: j.conclusion,
                steps: (j.steps ?? []).map { WorkflowStep(number: $0.number, name: $0.name, status: $0.status, conclusion: $0.conclusion) }
            )
        }
    }

    /// Récupère les dernières lignes de logs d'un job GitHub Actions.
    public func fetchJobLogsTail(_ fullName: String, jobId: Int, maxLines: Int = 35) async throws -> String {
        guard let data = try await request("/repos/\(fullName)/actions/jobs/\(jobId)/logs", allow404: true),
              let text = String(data: data, encoding: .utf8) else { return "" }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        return lines.suffix(maxLines).joined(separator: "\n")
    }

    /// Construit un aperçu intelligent selon le type de projet (Web, iOS, Backend, SVG/Images).
    public func buildPreview(_ fullName: String, pr: PullDetails, comments: [IssueComment]) async throws -> PreviewContent {
        let ref = pr.headSha ?? pr.headBranch
        let names = pr.files.map(\.filename)
        let type = Self.detectProjectType(files: names)
        let allText = ([pr.body] + comments.map(\.body)).joined(separator: "\n")
        let liveURL = Self.extractPreviewURL(from: allText)
        // Les captures d'Actions sont lues avec le jeton : leur adresse publique échoue sur un dépôt privé.
        let imageURLs = Self.extractImageURLs(from: allText).filter { !$0.path.contains("/blob/\(Self.capturesBranch)/") }
        let captures = try await loadCaptures(fullName, pr: pr.number, comments: comments)

        var inlineHTML: String?
        var svgMarkup: String?
        var svgFilename: String?

        if let svgFile = pr.files.first(where: { $0.filename.lowercased().hasSuffix(".svg") && $0.status != "removed" }) {
            svgFilename = svgFile.filename
            svgMarkup = try await readTextFile(fullName, path: svgFile.filename, ref: ref)
        }

        // Page lue sur la branche de la PR, même si seuls ses styles ou scripts changent.
        if !type.isNative, liveURL == nil, let ref {
            let pages = pr.files.filter { $0.filename.lowercased().hasSuffix(".html") && $0.status != "removed" }.map(\.filename)
            inlineHTML = try await staticPage(fullName, ref: ref, preferred: pages)
        }

        let highlights = Self.buildHighlights(type: type, files: pr.files)
        return PreviewContent(
            projectType: type,
            liveURL: liveURL,
            inlineHTML: inlineHTML,
            svgMarkup: svgMarkup,
            svgFilename: svgFilename,
            imageURLs: imageURLs,
            highlights: highlights,
            captures: captures
        )
    }

    public static func detectProjectType(files: [String]) -> ProjectType {
        let lower = files.map { $0.lowercased() }
        if lower.contains(where: { $0.hasSuffix(".swift") || $0.contains(".xcodeproj") || $0.hasSuffix(".storyboard") }) {
            return .ios
        }
        if lower.contains(where: { $0.hasSuffix(".kt") || $0.hasSuffix(".gradle") || $0.hasSuffix(".gradle.kts") }) {
            return .android
        }
        if lower.contains(where: {
            $0.hasSuffix(".html") || $0.hasSuffix(".css") || $0.hasSuffix(".tsx") || $0.hasSuffix(".jsx")
                || $0.hasSuffix(".vue") || $0.hasSuffix(".svelte") || $0.hasSuffix(".svg")
        }) {
            return .web
        }
        if lower.contains(where: {
            $0.hasSuffix(".mjs") || $0.hasSuffix(".js") || $0.hasSuffix(".ts") || $0.hasSuffix(".py")
                || $0.hasSuffix(".go") || $0.hasSuffix(".rs") || $0.hasSuffix(".sh") || $0.hasSuffix(".yml")
        }) {
            return .backend
        }
        return .autre
    }

    public static func extractPreviewURL(from text: String) -> URL? {
        let patterns = [
            "https://[A-Za-z0-9._-]+\\.vercel\\.app[^\\s\\)\\]]*",
            "https://[A-Za-z0-9._-]+\\.netlify\\.app[^\\s\\)\\]]*",
            "https://[A-Za-z0-9._-]+\\.pages\\.dev[^\\s\\)\\]]*",
            "https://[A-Za-z0-9._-]+\\.github\\.io[^\\s\\)\\]]*",
        ]
        for pattern in patterns {
            if let range = text.range(of: pattern, options: .regularExpression) {
                let raw = String(text[range]).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:"))
                if let url = URL(string: raw) { return url }
            }
        }
        return nil
    }

    public static func extractImageURLs(from text: String) -> [URL] {
        let pattern = "!\\[[^\\]]*\\]\\((https://[^\\s\\)]+)\\)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            guard match.numberOfRanges > 1 else { return nil }
            return URL(string: ns.substring(with: match.range(at: 1)))
        }
    }

    private static func buildHighlights(type: ProjectType, files: [PullFile]) -> [String] {
        var lines: [String] = []
        switch type {
        case .ios:
            let views = files.filter { $0.filename.hasSuffix("View.swift") }.map { $0.filename.split(separator: "/").last.map(String.init) ?? $0.filename }
            if !views.isEmpty { lines.append("Écrans SwiftUI : \(views.joined(separator: ", "))") }
            let tests = files.filter { $0.filename.contains("Tests") }
            if !tests.isEmpty { lines.append("\(tests.count) fichier(s) de tests mis à jour") }
        case .web:
            let pages = files.filter { $0.filename.hasSuffix(".html") || $0.filename.hasSuffix(".tsx") || $0.filename.hasSuffix(".vue") }
                .map { $0.filename.split(separator: "/").last.map(String.init) ?? $0.filename }
            if !pages.isEmpty { lines.append("Pages / composants : \(pages.joined(separator: ", "))") }
            let styles = files.filter { $0.filename.hasSuffix(".css") || $0.filename.hasSuffix(".svg") }
                .map { $0.filename.split(separator: "/").last.map(String.init) ?? $0.filename }
            if !styles.isEmpty { lines.append("Visuels & styles : \(styles.joined(separator: ", "))") }
        case .android:
            lines.append("\(files.count) fichier(s) Android modifiés")
        case .backend:
            let workflows = files.filter { $0.filename.contains(".github/workflows") }
            if !workflows.isEmpty { lines.append("\(workflows.count) workflow(s) GitHub Actions modifié(s)") }
            let tests = files.filter { $0.filename.contains("test") || $0.filename.contains("Test") }
            if !tests.isEmpty { lines.append("\(tests.count) fichier(s) de tests") }
        case .autre:
            break
        }
        return lines
    }
}
