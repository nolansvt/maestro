import Testing
@testable import AtelierCore

private let C: JSONValue = [
    "moteurParDefaut": "auto",
    "tri": ["seuil": 3, "designVersAntigravity": true, "motsGros": ["refonte"], "motsPetits": ["typo"], "motsDesign": ["logo"]],
    "claude": ["modele": "sonnet", "etapesMax": 15],
    "antigravity": ["modele": "", "repliSurClaude": true],
    "resultat": ["branche": "agent/{issue}-{moteur}-{run}"],
    "cleInconnue": "gardée",
]

@Suite("Formulaire des moteurs")
struct MoteursFormTests {
    @Test func lecture() {
        let f = MoteursForm(C)
        #expect(f.moteur == "auto")
        #expect(f.seuil == 3)
        #expect(f.motsGros == "refonte")
        #expect(f.etapesMax == 15)
        #expect(f.repliSurClaude)
    }

    @Test func ecritureSansPerte() {
        var f = MoteursForm(C)
        f.seuil = 5
        f.motsDesign = "logo, couleur"
        let out = f.apply(to: C)
        #expect(out[path: "tri", "seuil"] == 5)
        #expect(out[path: "tri", "motsDesign"] == ["logo", "couleur"])
        #expect(out[path: "cleInconnue"] == "gardée")
        #expect(diffConfig(C, out) == ["tri": ["seuil": 5, "motsDesign": ["logo", "couleur"]]])
    }

    @Test func inchangeSansDifference() { #expect(diffConfig(C, MoteursForm(C).apply(to: C)) == [:]) }

    @Test func valeursVidesRemplacees() {
        var f = MoteursForm(C)
        f.claudeModele = "  "
        f.branche = ""
        let out = f.apply(to: C)
        #expect(out[path: "claude", "modele"] == "sonnet")
        #expect(out[path: "resultat", "branche"] == "agent/{issue}-{moteur}-{run}")
    }
}
