import Foundation

/// Ce qu'il faut retenir d'une demande pour savoir, au passage suivant, si elle s'est terminée.
public struct RequestSnapshot: Equatable, Sendable, Codable {
    public let state: RequestState
    public let pullHead: String?

    public init(state: RequestState, pullHead: String? = nil) {
        self.state = state; self.pullHead = pullHead
    }

    public static func of(_ requests: [AgentRequest]) -> [Int: RequestSnapshot] {
        Dictionary(requests.map { ($0.number, RequestSnapshot(state: $0.state, pullHead: $0.pullHead)) }, uniquingKeysWith: { a, _ in a })
    }
}

extension AgentRequest {
    /// Demandes terminées depuis le dernier passage, même si tout s'est joué entre les deux.
    public static func finished(since previous: [Int: RequestSnapshot], now requests: [AgentRequest]) -> [AgentRequest] {
        requests.filter { r in
            guard let avant = previous[r.number], !r.state.avance else { return false }
            let nouveauCommit = avant.pullHead != nil && r.pullHead != nil && avant.pullHead != r.pullHead
            return avant.state.avance || nouveauCommit || (r.state == .echec && avant.state != .echec)
        }
    }
}

extension WorkflowRun {
    /// GitHub donne à l'exécution le titre de la demande ; son nom est le même pour toutes.
    public func belongs(to request: AgentRequest) -> Bool {
        // Un simple commentaire lance aussi le workflow, qui s'arrête aussitôt.
        guard conclusion != "skipped" else { return false }
        return displayTitle == request.title || name.contains("#\(request.number)") || (headBranch ?? "").contains("/\(request.number)-")
    }
}

extension IssueComment {
    /// Texte sans les données cachées pour l'app, ni les captures qu'elle affiche déjà dans l'aperçu.
    public var visibleBody: String {
        body.replacingOccurrences(of: "(?s)<!--.*?-->", with: "", options: .regularExpression)
            .replacingOccurrences(of: "!\\[[^\\]]*\\]\\([^)]*/blob/atelier-captures/[^)]*\\)", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public struct CommitDetail: Equatable, Sendable {
    public let sha: String
    public let message: String
    public let author: String
    public let date: Date?
    public let additions: Int
    public let deletions: Int
    public let files: [PullFile]
    public let url: URL?
}

extension GitHubClient {
    public func getCommitDetail(_ fullName: String, sha: String) async throws -> CommitDetail {
        struct Author: Decodable { let name: String?; let date: String? }
        struct Commit: Decodable { let message: String; let author: Author? }
        struct User: Decodable { let login: String }
        struct Stats: Decodable { let additions: Int; let deletions: Int }
        struct F: Decodable { let filename: String; let status: String; let additions: Int; let deletions: Int; let patch: String? }
        struct C: Decodable { let sha: String; let html_url: String?; let commit: Commit; let author: User?; let stats: Stats?; let files: [F]? }

        let c = try decode(C.self, try await request("/repos/\(fullName)/commits/\(sha)"))
        let files = (c.files ?? []).map { PullFile(filename: $0.filename, status: $0.status, additions: $0.additions, deletions: $0.deletions, patch: $0.patch) }
        return CommitDetail(
            sha: c.sha,
            message: c.commit.message,
            author: c.author?.login ?? c.commit.author?.name ?? "Inconnu",
            date: c.commit.author?.date.flatMap(Self.parseISO8601),
            additions: c.stats?.additions ?? 0,
            deletions: c.stats?.deletions ?? 0,
            files: files,
            url: c.html_url.flatMap(URL.init(string:))
        )
    }
}
