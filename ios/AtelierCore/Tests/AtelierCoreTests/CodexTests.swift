import Testing
@testable import AtelierCore

@Suite("Codex")
struct CodexTests {
    @Test func labelCodexReconnu() async throws {
        let t = FakeTransport([
            ("^/user$", 200, ["login": "a"]),
            ("issues$", 200, [["number": 1, "title": "C", "state": "open", "labels": [["name": "codex"]]]]),
            ("pulls$", 200, []),
        ])
        let r = try await GitHubClient(token: "t", transport: t).listRequests("a/b")
        #expect(r.first?.engine == .codex)
        #expect(Engine.codex.name == "Codex")
    }

    @Test func formulaireCodex() {
        let c: JSONValue = ["moteurParDefaut": "codex", "codex": ["modele": "gpt-6.1-sol", "repliSurClaude": false]]
        var f = MoteursForm(c)
        #expect(f.moteur == "codex")
        #expect(f.codexModele == "gpt-6.1-sol")
        #expect(!f.codexRepliSurClaude)
        f.codexModele = ""
        f.codexRepliSurClaude = true
        let out = f.apply(to: c)
        #expect(out[path: "codex", "modele"] == "")
        #expect(out[path: "codex", "repliSurClaude"] == true)
    }

    @Test func codexAbsentDesDefautsAncienne() {
        // Un atelier.config.json d'avant Codex : valeurs par défaut.
        let f = MoteursForm(["moteurParDefaut": "auto"])
        #expect(f.codexModele == "")
        #expect(f.codexRepliSurClaude)
    }

    @Test func listesDeModeles() {
        #expect(Modeles.codex.first?.id == "")
        #expect(Modeles.antigravity.count > 6)
        #expect(Modeles.antigravity.contains { $0.id == "gemini-3.8-flash-high" })
        #expect(Set(Modeles.antigravity.map(\.id)).count == Modeles.antigravity.count)
    }

    @Test func choixAutre() {
        #expect(Modeles.options(Modeles.codex, courant: "").last?.id == Modeles.autre)
        #expect(Modeles.options(Modeles.claude, courant: "x").map(\.id) == ["sonnet", "opus", "haiku", "x", Modeles.autre])
    }
}
