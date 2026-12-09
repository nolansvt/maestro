import Testing
@testable import AtelierCore

@Suite("Listes de modèles")
struct ModelesTests {
    @Test func listesConnues() {
        #expect(Modeles.claude.map(\.id) == ["sonnet", "opus", "haiku"])
        #expect(Modeles.assistant.first?.id == Assistant.defaultModel)
        #expect(Modeles.antigravity.first?.id == "")
    }

    @Test func valeurConnueSansAjout() {
        #expect(Modeles.options(Modeles.claude, courant: "opus").count == 3)
    }

    @Test func valeurInconnueGardee() {
        let o = Modeles.options(Modeles.claude, courant: "claude-opus-4-1")
        #expect(o.count == 4)
        #expect(o.last?.id == "claude-opus-4-1")
        #expect(o.last?.nom == "claude-opus-4-1")
    }

    @Test func videIgnoreSiAbsentDeLaListe() {
        #expect(Modeles.options(Modeles.claude, courant: "  ").count == 3)
    }
}
