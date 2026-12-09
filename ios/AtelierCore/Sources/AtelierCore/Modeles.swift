import Foundation

/// Un modèle proposé dans un menu : `id` est la valeur écrite dans les réglages.
public struct ChoixModele: Identifiable, Hashable, Sendable {
    public let id: String
    public let nom: String
    public let detail: String
    public init(id: String, nom: String, detail: String = "") { self.id = id; self.nom = nom; self.detail = detail }
}

/// Modèles proposés dans l'app, plutôt que de les taper.
public enum Modeles {
    /// Alias acceptés par `claude --model`.
    public static let claude = [
        ChoixModele(id: "sonnet", nom: "Sonnet", detail: "équilibré"),
        ChoixModele(id: "opus", nom: "Opus", detail: "le plus capable, consomme plus"),
        ChoixModele(id: "haiku", nom: "Haiku", detail: "rapide, consomme peu"),
    ]

    /// Modèles Gemini passés à `agy --model` ; vide : celui d'Antigravity.
    public static let antigravity = [
        ChoixModele(id: "", nom: "Par défaut", detail: "celui d'Antigravity"),
        ChoixModele(id: "gemini-pro-latest", nom: "Gemini Pro", detail: "le plus capable, quota gratuit réduit"),
        ChoixModele(id: "gemini-flash-latest", nom: "Gemini Flash", detail: "rapide"),
    ]

    /// Modèles Gemini de l'assistant de rédaction (clé gratuite).
    public static let assistant = [
        ChoixModele(id: Assistant.defaultModel, nom: "Gemini Flash", detail: "rapide"),
        ChoixModele(id: "gemini-flash-lite-latest", nom: "Gemini Flash-Lite", detail: "le plus économe en quota"),
        ChoixModele(id: "gemini-pro-latest", nom: "Gemini Pro", detail: "plus fin, quota gratuit réduit"),
    ]

    /// La liste, plus la valeur actuelle si elle n'y figure pas : rien n'est perdu.
    public static func options(_ liste: [ChoixModele], courant: String) -> [ChoixModele] {
        let valeur = courant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !valeur.isEmpty, !liste.contains(where: { $0.id == valeur }) else { return liste }
        return liste + [ChoixModele(id: valeur, nom: valeur)]
    }
}
