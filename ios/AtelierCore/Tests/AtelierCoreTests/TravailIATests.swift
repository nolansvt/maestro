import Foundation
import Testing
@testable import AtelierCore

@Suite("Travail de l'IA")
struct TravailIATests {
    private let bot = "github-actions[bot]"
    private let etapes = #"<!-- atelier-etapes {"moteur":"claude","duree":75,"etapes":[{"type":"lu","texte":"AGENTS.md"},{"type":"inconnu","texte":"x"},{"type":"modifie","texte":"index.html"},{"type":"commande","texte":"Lance les tests"}],"omises":4} -->"#
    private let corpsPR = "Closes #1\n\n**Moteur :** Claude — petite tâche\n\n### Résumé\n\nTitre ajouté.\n- `index.html` modifié"

    private func commentaire(_ id: Int, _ body: String, auteur: String? = nil) -> IssueComment {
        IssueComment(id: id, author: auteur ?? bot, body: body, createdAt: Date(timeIntervalSince1970: Double(id)))
    }

    private func pull(_ body: String) -> PullDetails {
        PullDetails(number: 2, title: "t", body: body, state: "merged", mergeableState: nil, headBranch: nil, baseBranch: nil, additions: 0, deletions: 0, changedFiles: 0, url: nil, files: [], headSha: nil)
    }

    @Test func etapesLuesDansLeCommentaire() throws {
        let log = try #require(WorkLog.parse("Bonjour\n\(etapes)"))
        #expect(log.steps == [WorkStep(kind: .lu, text: "AGENTS.md"), WorkStep(kind: .modifie, text: "index.html"), WorkStep(kind: .commande, text: "Lance les tests")])
        #expect(log.omitted == 4)
        #expect(log.seconds == 75)
        #expect(WorkLog.parse("rien") == nil)
    }

    @Test func premierPassageResumeDansLaPR() {
        let c = commentaire(1, "Pull request prête : https://github.com/a/b/pull/2\nMoteur : Claude — petite tâche (repli : quota)\n\(etapes)")
        let rapports = WorkReport.build(comments: [c], pull: pull(corpsPR))
        #expect(rapports.count == 1)
        #expect(rapports[0].engine == .claude)
        #expect(rapports[0].reason == "petite tâche (repli : quota)")
        #expect(rapports[0].summary == "Titre ajouté.\n- `index.html` modifié")
        #expect(rapports[0].log?.steps.count == 3)
    }

    @Test func suiteResumeDansLeCommentaireDuPlusRecentAuPlusAncien() {
        let rapports = WorkReport.build(comments: [
            commentaire(1, "Pull request prête : x\nMoteur : Antigravity — design"),
            commentaire(2, "Pull request mise à jour : x\nMoteur : Claude — choix\n\n> ⚠️ Réglage ignoré\n\nCouleur changée.\n\nEt testée."),
        ], pull: pull(corpsPR))
        #expect(rapports.map(\.id) == [2, 1])
        #expect(rapports.map(\.engine) == [.claude, .agy])
        #expect(rapports[0].summary == "Couleur changée.\n\nEt testée.")
    }

    @Test func echecMontreLesEtapesSansResume() {
        let rapports = WorkReport.build(comments: [commentaire(1, "❌ Claude a échoué (code 1).\nJournal : x\n\(etapes)")], pull: nil)
        #expect(rapports.count == 1)
        #expect(rapports[0].engine == .claude)
        #expect(rapports[0].summary == nil)
        #expect(!rapports[0].replacesComment, "le message d'échec reste affiché")
    }

    @Test func seulLeRobotEstCru() {
        let faux = commentaire(1, "Pull request prête : x\nMoteur : Claude — y\n\(etapes)", auteur: "inconnu")
        #expect(WorkReport.build(comments: [faux, commentaire(2, "Captures de la PR #2")], pull: pull(corpsPR)).isEmpty)
    }

    @Test func resumeAbsentOuVide() {
        #expect(WorkReport.summary(ofPull: "Closes #1") == nil)
        #expect(WorkReport.summary(ofPull: "### Résumé\n\n(aucun résumé)\n") == nil)
    }

    @Test func resumeDeChaqueDemandeDansLaListe() async throws {
        let t = FakeTransport([
            ("^/user$", 200, ["login": "a"]),
            ("issues$", 200, [["number": 1, "title": "T", "state": "closed", "labels": [["name": "claude"]]]]),
            ("pulls$", 200, [["number": 2, "title": "p", "html_url": "https://x/2", "state": "closed", "merged_at": "2026-12-22T12:00:00Z",
                              "body": corpsPR, "head": ["ref": "agent/1", "sha": "s", "repo": ["full_name": "a/b"]]]]),
        ])
        let r = try await GitHubClient(token: "t", transport: t).listRequests("a/b")
        #expect(r.first?.summary == "Titre ajouté.\n- `index.html` modifié")
    }
}
