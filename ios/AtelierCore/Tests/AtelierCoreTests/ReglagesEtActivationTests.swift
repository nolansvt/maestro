import Foundation
import Testing
@testable import AtelierCore

@Suite("Réglages et activation") struct ReglagesEtActivationTests {
    private func client(_ routes: [FakeTransport.Route]) -> (GitHubClient, FakeTransport) {
        let t = FakeTransport(routes)
        return (GitHubClient(token: "t", transport: t), t)
    }

    /// GitHub autorise 60 s de cache : relire un réglage juste après l'avoir enregistré rendait l'ancien.
    @Test func lectureJamaisServieParLeCache() async throws {
        let (github, t) = client([("atelier.config.json$", 200, ["content": Data("{}".utf8).base64EncodedString(), "sha": "s"])])
        _ = try await github.readJSON("a/b", path: "atelier.config.json")
        #expect(t.requests[0].cachePolicy == .reloadIgnoringLocalCacheData)
    }

    @Test func ecritureRendLeNouveauSha() async throws {
        let (github, _) = client([(".*", 200, ["content": ["sha": "nouveau"]])])
        #expect(try await github.writeJSON("a/b", path: "x.json", data: [:], sha: "ancien") == "nouveau")
    }

    // MARK: Activation

    private func run(_ id: Int, _ titre: String, _ statut: String, _ fin: String? = nil) -> [String: Any] {
        ["id": id, "name": "Activer un projet", "display_title": titre, "status": statut, "conclusion": fin as Any? ?? NSNull()]
    }

    private func etat(actif: Bool, runs: [[String: Any]]) async throws -> ActivationStatus {
        let (github, _) = client([
            ("^/user$", 200, ["login": "moi"]),
            ("agents.yml$", actif ? 200 : 404, ["sha": "s"]),
            ("activer-projet.yml/runs$", 200, ["workflow_runs": runs]),
        ])
        return try await github.activationStatus("moi/app", after: 10)
    }

    @Test func activeDesQueLeWorkflowEstInstalle() async throws {
        #expect(try await etat(actif: true, runs: []) == .active)
    }

    @Test func echecDeLActivationSignale() async throws {
        #expect(try await etat(actif: false, runs: [run(11, "Activer moi/app", "completed", "failure")]) == .failed)
    }

    @Test func activationDUnAutreProjetOuPlusAncienneIgnoree() async throws {
        let runs = [run(12, "Activer moi/app-2", "completed", "failure"), run(9, "Activer moi/app", "completed", "failure")]
        #expect(try await etat(actif: false, runs: runs) == .running)
    }

    @Test func activationEnCours() async throws {
        #expect(try await etat(actif: false, runs: [run(11, "Activer moi/app", "in_progress")]) == .running)
    }

    // MARK: Modèles

    @Test func nomDUnModele() {
        #expect(Modeles.nom("opus", dans: Modeles.claude) == "Opus")
        #expect(Modeles.nom("", dans: Modeles.codex) == "Par défaut")
        #expect(Modeles.nom("gpt-inconnu", dans: Modeles.codex) == "gpt-inconnu")
    }

    // MARK: Adresse d'un site

    @Test(arguments: [
        ("candidatures.exemple.fr", "https://candidatures.exemple.fr"),
        (" https://exemple.fr/app ", "https://exemple.fr/app"),
        ("exemple.fr:8443", "https://exemple.fr:8443"),
    ])
    func adresseCompletee(saisie: String, attendu: String) {
        #expect(SiteAddress.url(from: saisie)?.absoluteString == attendu)
    }

    @Test(arguments: ["", "http://exemple.fr", "javascript:alert(1)", "file:///etc/passwd", "pas une adresse", "localhost"])
    func adresseRefusee(saisie: String) {
        #expect(SiteAddress.url(from: saisie) == nil)
    }
}
