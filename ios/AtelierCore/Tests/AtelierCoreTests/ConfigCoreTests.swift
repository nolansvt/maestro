import Foundation
import Testing
@testable import AtelierCore

private let D: JSONValue = [
    "moteurParDefaut": "auto",
    "tri": ["seuil": 3, "motsGros": ["a", "b"]],
    "claude": ["modele": "sonnet", "etapesMax": 15],
]

@Suite("Réglages")
struct ConfigCoreTests {
    @Test func surchargePartielle() { #expect(mergeConfig(D, ["claude": ["etapesMax": 5]])[path: "claude", "modele"] == "sonnet") }
    @Test func tableauRemplace() { #expect(mergeConfig(D, ["tri": ["motsGros": ["c"]]])[path: "tri", "motsGros"] == ["c"]) }
    @Test func sansSurcharge() { #expect(mergeConfig(D, nil) == D) }
    @Test func aucuneDifference() { #expect(diffConfig(D, D) == [:]) }
    @Test func seulesLesValeursModifiees() { #expect(diffConfig(D, mergeConfig(D, ["claude": ["etapesMax": 5]])) == ["claude": ["etapesMax": 5]]) }
    @Test func tableauModifieEntier() { #expect(diffConfig(D, mergeConfig(D, ["tri": ["motsGros": ["a"]]])) == ["tri": ["motsGros": ["a"]]]) }
    @Test func fusionDeLaDifference() {
        let eff = mergeConfig(D, ["moteurParDefaut": "claude", "tri": ["seuil": 4]])
        #expect(mergeConfig(D, diffConfig(D, eff)) == eff)
    }
    @Test func motsSepares() { #expect(parseWords(" design, couleur\nmise en page ,, ") == ["design", "couleur", "mise en page"]) }
    @Test func ecritureParChemin() {
        var c = D
        c[path: "antigravity", "repliSurClaude"] = true
        #expect(c[path: "antigravity", "repliSurClaude"] == true)
        #expect(c[path: "claude", "modele"] == "sonnet")
    }
    @Test func jsonAllerRetour() throws {
        let data = try JSONEncoder().encode(D)
        #expect(try JSONDecoder().decode(JSONValue.self, from: data) == D)
    }
}
