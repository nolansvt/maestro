import Foundation
import Testing
@testable import AtelierCore

@Suite("Utilisation des IA") struct UsageTests {
    private let now = ISO8601DateFormatter().date(from: "2026-12-21T12:00:00Z")!

    private func marqueur(_ moteur: String, _ releve: String, tokens: Int = 0, fenetres: String = "[]", plus: String = "") -> String {
        "<!-- atelier-usage {\"moteur\":\"\(moteur)\",\"releve\":\"\(releve)\",\"tokens\":\(tokens),\"fenetres\":\(fenetres)\(plus)} -->"
    }

    @Test func relevesLusDansUnTexte() throws {
        let texte = "2026-12-21T10:00:00Z " + marqueur("claude", "2026-12-21T10:00:00.123Z", tokens: 500, fenetres: "[{\"minutes\":300,\"utilise\":62,\"reset\":1797900000},{\"minutes\":10080,\"utilise\":8,\"reset\":null}]")
            + "\nblabla <!-- autre --> " + marqueur("inconnu", "x") + marqueur("codex", "2026-12-21T09:00:00Z")
        let r = UsageReading.parse(texte)
        #expect(r.map(\.engine) == [.claude, .codex])
        #expect(r[0].tokens == 500)
        #expect(r[0].windows.map(\.label) == ["5 h", "7 jours"])
        #expect(r[0].windows[0].remainingPercent(at: Date(timeIntervalSince1970: 1797899999)) == 38)
    }

    @Test func fenetreRenouveleeRedevientPleine() {
        let w = UsageWindow(minutes: 300, usedPercent: 90, resetsAt: now)
        #expect(w.remainingPercent(at: now.addingTimeInterval(-1)) == 10)
        #expect(w.remainingPercent(at: now) == 100)
    }

    @Test func resumeParMoteurGardeLeDernierReleveEtCompteLaJournee() {
        let w = { (p: Int) in [UsageWindow(minutes: 300, usedPercent: p, resetsAt: nil)] }
        let resume = EngineUsage.summarize([
            UsageReading(engine: .claude, date: now.addingTimeInterval(-60), tokens: 100, windows: []),
            UsageReading(engine: .claude, date: now.addingTimeInterval(-3600), tokens: 200, windows: w(40)),
            UsageReading(engine: .claude, date: now.addingTimeInterval(-90_000), tokens: 999, windows: w(5)),
        ], now: now)
        #expect(resume.map(\.engine) == Engine.allCases)
        let claude = resume.first { $0.engine == .claude }!
        #expect(claude.windows.first?.usedPercent == 40)
        #expect(claude.tokensToday == 300)
        #expect(claude.runsToday == 2)
        #expect(resume.first { $0.engine == .codex }?.measuredAt == nil)
    }

    /// Le quota gratuit de Gemini repart à minuit, heure du Pacifique (08:00 UTC en hiver).
    @Test func quotaGeminiAtteintJusquAMinuitPacifique() {
        let lecture = { (iso: String) in [UsageReading(engine: .agy, date: ISO8601DateFormatter().date(from: iso)!, windows: [], exhausted: true)] }
        #expect(EngineUsage.summarize(lecture("2026-12-21T09:00:00Z"), now: now).first { $0.engine == .agy }?.isExhausted == true)
        #expect(EngineUsage.summarize(lecture("2026-12-21T07:00:00Z"), now: now).first { $0.engine == .agy }?.isExhausted == false)
    }

    @Test func relevesDesProjetsEtDuReleveALaDemande() async throws {
        let bot = ["login": "github-actions[bot]"]
        let t = FakeTransport([
            ("^/user$", 200, ["login": "a"]),
            ("^/repos/a/x/issues/comments$", 200, [
                ["user": bot, "body": marqueur("claude", "2026-12-21T10:00:00Z")],
                ["user": ["login": "intrus"], "body": marqueur("codex", "2026-12-21T11:00:00Z")],
            ]),
            ("^/repos/a/y/issues/comments$", 403, [:]),
            ("workflows/utilisation.yml/runs$", 200, ["workflow_runs": [["id": 7, "status": "completed"]]]),
            ("runs/7/jobs$", 200, ["jobs": [["id": 70, "name": "relever", "status": "completed"]]]),
            ("jobs/70/logs$", 200, marqueur("agy", "2026-12-21T11:30:00Z")),
        ])
        let r = try await GitHubClient(token: "t", transport: t).listUsage(projects: ["a/x", "a/y"])
        #expect(Set(r.map(\.engine)) == [.claude, .agy])
    }

    @Test func aucuneSourceLisibleRemonteLErreur() async {
        let t = FakeTransport([("^/user$", 200, ["login": "a"]), (".*", 401, [:])])
        await #expect(throws: GitHubError.self) { try await GitHubClient(token: "t", transport: t).listUsage(projects: ["a/x"]) }
    }

    @Test func fenetreClaudeReelleAvantLePlanning() {
        let reset = now.addingTimeInterval(3600)
        let usage = EngineUsage.summarize([UsageReading(engine: .claude, date: now, windows: [UsageWindow(minutes: 300, usedPercent: 50, resetsAt: reset)])], now: now)
        let f = QuotaEstimator.computeWindow(amorce: AmorceConfig(active: true, heurePointe: "14:00", fuseau: "UTC"), usage: usage, now: now)
        #expect(f?.reset == reset)
        #expect(f?.progress == 0.8)
    }
}

@Suite("Suivi enrichi") struct SuiviEnrichiTests {
    private func demande(_ n: Int, _ s: RequestState, head: String? = nil) -> AgentRequest {
        AgentRequest(number: n, title: "t\(n)", engine: nil, state: s, prURL: nil, pullHead: head)
    }

    @Test func demandesTermineesDepuisLeDernierPassage() {
        let avant = RequestSnapshot.of([demande(1, .enCours), demande(2, .enAttente), demande(3, .prPrete), demande(4, .enCours)])
        let finies = AgentRequest.finished(since: avant, now: [demande(1, .prPrete), demande(2, .echec), demande(3, .prPrete), demande(4, .enCours), demande(5, .prPrete)])
        #expect(finies.map(\.number) == [1, 2])
    }

    /// iOS ne réveille l'app que de temps en temps : une suite peut commencer et finir entre deux passages.
    @Test func suiteTermineeEntreDeuxPassages() {
        let avant = RequestSnapshot.of([demande(1, .prPrete, head: "a"), demande(2, .prPrete, head: "b"), demande(3, .prPrete, head: "c")])
        let finies = AgentRequest.finished(since: avant, now: [demande(1, .prPrete, head: "a2"), demande(2, .echec, head: "b"), demande(3, .fermee, head: "c")])
        #expect(finies.map(\.number) == [1, 2])
    }

    @Test func brouillonRapideSansAttendreLAssistant() async {
        let ok = Assistant(apiKey: "k", transport: FakeTransport.always(200, ["candidates": [["content": ["parts": [["text": "{\"title\":\"Propre\",\"body\":\"b\"}"]]]]]]))
        #expect(await ok.quickDraft("ajoute un logo", within: .seconds(5)) == IssueDraft(title: "Propre", body: "b"))
        let enPanne = Assistant(apiKey: "k", transport: FakeTransport.always(429, [:]))
        #expect(await enPanne.quickDraft("ajoute un logo", within: .seconds(5)).title == "ajoute un logo")
        let lent = Assistant(apiKey: "k", transport: TransportLent())
        #expect(await lent.quickDraft("ajoute un logo", within: .milliseconds(20)).title == "ajoute un logo")
    }

    @Test func detailDUnCommit() async throws {
        let t = FakeTransport([("^/repos/a/b/commits/abc$", 200, [
            "sha": "abcdef123", "html_url": "https://g/c", "author": ["login": "moi"],
            "commit": ["message": "titre\n\ncorps", "author": ["name": "Moi", "date": "2026-12-21T10:00:00Z"]],
            "stats": ["additions": 3, "deletions": 1],
            "files": [["filename": "a.txt", "status": "modified", "additions": 3, "deletions": 1, "patch": "@@"]],
        ])])
        let c = try await GitHubClient(token: "t", transport: t).getCommitDetail("a/b", sha: "abc")
        #expect(c.message == "titre\n\ncorps")
        #expect(c.author == "moi")
        #expect(c.additions == 3)
        #expect(c.deletions == 1)
        #expect(c.files.map(\.filename) == ["a.txt"])
    }

    /// Les workflows s'appellent tous « Agents » : seul le titre de l'exécution reprend celui de la demande.
    @Test func executionRattacheeASaDemande() async throws {
        let t = FakeTransport.always(200, ["workflow_runs": [["id": 1, "name": "Agents", "display_title": "Ajoute un logo", "status": "completed", "head_branch": "main"]]])
        let run = try await GitHubClient(token: "t", transport: t).listWorkflowRuns("a/b")[0]
        #expect(run.belongs(to: AgentRequest(number: 3, title: "Ajoute un logo", engine: nil, state: .echec, prURL: nil)))
        #expect(!run.belongs(to: AgentRequest(number: 4, title: "Autre", engine: nil, state: .echec, prURL: nil)))
    }

    @Test func capturesDeLaPRChargees() async throws {
        let bot = "github-actions[bot]"
        let c = { (id: Int, auteur: String, pr: Int, f: String) in
            IssueComment(id: id, author: auteur, body: "Captures ![mobile](https://github.com/a/b/blob/atelier-captures/\(f)?raw=true)\n<!-- atelier-captures {\"pr\":\(pr),\"fichiers\":[\"\(f)\"]} -->", createdAt: nil)
        }
        let t = FakeTransport([
            ("git/trees/atelier-captures$", 200, ["tree": [["path": "pr-4/2/mobile.jpg", "type": "blob", "sha": "m2", "size": 3]]]),
            ("git/blobs/m2$", 200, ["content": Data("IMG".utf8).base64EncodedString()]),
        ])
        let pr = PullDetails(number: 4, title: "", body: "", state: "open", mergeableState: nil, headBranch: nil, baseBranch: nil, additions: 0, deletions: 0, changedFiles: 0, url: nil, files: [])
        let p = try await GitHubClient(token: "t", transport: t).buildPreview("a/b", pr: pr, comments: [c(1, bot, 4, "pr-4/1/mobile.jpg"), c(2, bot, 4, "pr-4/2/mobile.jpg"), c(3, "intrus", 4, "pr-4/3/x.jpg"), c(4, bot, 9, "pr-9/1/x.jpg")])
        #expect(p.captures == [PreviewCapture(name: "mobile", data: Data("IMG".utf8))])
        #expect(p.hasVisualPreview)
        #expect(p.imageURLs.isEmpty)
    }

    @Test func tousLesCommentairesDUneLongueDemande() async throws {
        let lus = try await GitHubClient(token: "t", transport: TransportPagine()).listIssueComments("a/b", number: 1)
        #expect(lus.count == 101)
        #expect(lus.last?.body == "page 2")
    }

    @Test func marqueursCachesALaLecture() {
        #expect(IssueComment(id: 1, author: "b", body: "Prête\n<!-- atelier-usage {} -->\n", createdAt: nil).visibleBody == "Prête")
        let captures = "Captures de la PR #4\n\n![mobile](https://github.com/a/b/blob/atelier-captures/pr-4/1/mobile.jpg?raw=true)\n<!-- x -->"
        #expect(IssueComment(id: 1, author: "b", body: captures, createdAt: nil).visibleBody == "Captures de la PR #4")
    }

    @Test func reglagesDesCaptures() {
        var f = MoteursForm(["captures": ["natif": true]])
        #expect(f.capturesWeb && f.capturesNatif)
        f.capturesWeb = false
        #expect(f.apply(to: [:])[path: "captures", "web"]?.boolValue == false)
        #expect(MoteursForm([:]).apply(to: [:])[path: "captures", "web"]?.boolValue == nil)
    }
}

/// 100 commentaires en page 1, un seul en page 2.
private struct TransportPagine: HTTPTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let page = URLComponents(url: request.url!, resolvingAgainstBaseURL: true)?.queryItems?.first { $0.name == "page" }?.value ?? "1"
        let items = (0..<(page == "1" ? 100 : 1)).map { ["id": $0, "body": "page \(page)"] as [String: Any] }
        return (try JSONSerialization.data(withJSONObject: items), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

private struct TransportLent: HTTPTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try await Task.sleep(for: .seconds(30))
        throw URLError(.timedOut)
    }
}
