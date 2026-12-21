import Foundation

/// Champs éditables des réglages moteurs ; `apply` les réécrit dans la config sans perdre les autres clés.
public struct MoteursForm: Equatable, Sendable {
    public var moteur: String
    public var seuil: Int
    public var designVersAntigravity: Bool
    public var motsGros: String
    public var motsPetits: String
    public var motsDesign: String
    public var claudeModele: String
    public var etapesMax: Int
    public var agyModele: String
    public var repliSurClaude: Bool
    public var codexModele: String
    public var codexRepliSurClaude: Bool
    public var branche: String
    public var capturesWeb: Bool
    public var capturesNatif: Bool

    public static let brancheParDefaut = "agent/{issue}-{moteur}-{run}"

    public init(_ c: JSONValue) {
        let words = { (key: String) in (c[path: "tri", key]?.stringArray ?? []).joined(separator: ", ") }
        let m = c[path: "moteurParDefaut"]?.stringValue ?? "auto"
        moteur = ["auto", "agy", "claude", "codex"].contains(m) ? m : "auto"
        seuil = c[path: "tri", "seuil"]?.intValue ?? 3
        designVersAntigravity = c[path: "tri", "designVersAntigravity"]?.boolValue ?? true
        motsGros = words("motsGros")
        motsPetits = words("motsPetits")
        motsDesign = words("motsDesign")
        claudeModele = c[path: "claude", "modele"]?.stringValue ?? "sonnet"
        etapesMax = c[path: "claude", "etapesMax"]?.intValue ?? 15
        agyModele = c[path: "antigravity", "modele"]?.stringValue ?? ""
        repliSurClaude = c[path: "antigravity", "repliSurClaude"]?.boolValue ?? true
        codexModele = c[path: "codex", "modele"]?.stringValue ?? ""
        codexRepliSurClaude = c[path: "codex", "repliSurClaude"]?.boolValue ?? true
        branche = c[path: "resultat", "branche"]?.stringValue ?? Self.brancheParDefaut
        capturesWeb = c[path: "captures", "web"]?.boolValue ?? true
        capturesNatif = c[path: "captures", "natif"]?.boolValue ?? false
    }

    public func apply(to base: JSONValue) -> JSONValue {
        let clean = { (s: String) in s.trimmingCharacters(in: .whitespacesAndNewlines) }
        let words = { (s: String) in JSONValue.array(parseWords(s).map(JSONValue.string)) }
        var c = base
        c[path: "moteurParDefaut"] = .string(moteur)
        c[path: "tri", "seuil"] = .number(Double(seuil))
        c[path: "tri", "designVersAntigravity"] = .bool(designVersAntigravity)
        c[path: "tri", "motsGros"] = words(motsGros)
        c[path: "tri", "motsPetits"] = words(motsPetits)
        c[path: "tri", "motsDesign"] = words(motsDesign)
        c[path: "claude", "modele"] = .string(clean(claudeModele).isEmpty ? "sonnet" : clean(claudeModele))
        c[path: "claude", "etapesMax"] = .number(Double(etapesMax))
        c[path: "antigravity", "modele"] = .string(clean(agyModele))
        c[path: "antigravity", "repliSurClaude"] = .bool(repliSurClaude)
        // Section ajoutée seulement si elle existe déjà ou change : un réglage d'avant Codex reste intact.
        if base[path: "codex"] != nil || !clean(codexModele).isEmpty || !codexRepliSurClaude {
            c[path: "codex", "modele"] = .string(clean(codexModele))
            c[path: "codex", "repliSurClaude"] = .bool(codexRepliSurClaude)
        }
        c[path: "resultat", "branche"] = .string(clean(branche).isEmpty ? Self.brancheParDefaut : clean(branche))
        if base[path: "captures"] != nil || !capturesWeb || capturesNatif {
            c[path: "captures", "web"] = .bool(capturesWeb)
            c[path: "captures", "natif"] = .bool(capturesNatif)
        }
        return c
    }
}
