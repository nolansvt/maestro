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

    /// Passés à `agy --model` ; vide : celui d'Antigravity. Identifiants relevés dans les guides de
    /// fin 2026 (seuls les Gemini 3.8 Flash sont confirmés) : `agy models` donne ceux du compte.
    public static let antigravity = [
        ChoixModele(id: "", nom: "Par défaut", detail: "celui d'Antigravity"),
        ChoixModele(id: "gemini-3.8-flash-high", nom: "Gemini 3.8 Flash, effort élevé"),
        ChoixModele(id: "gemini-3.8-flash-medium", nom: "Gemini 3.8 Flash, effort moyen"),
        ChoixModele(id: "gemini-3.8-flash-low", nom: "Gemini 3.8 Flash, effort faible"),
        ChoixModele(id: "gemini-3.1-pro", nom: "Gemini 3.1 Pro"),
        ChoixModele(id: "gemini-4-hydrogen", nom: "Gemini 4 Hydrogen"),
        ChoixModele(id: "gemini-4-neon", nom: "Gemini 4 Neon"),
        ChoixModele(id: "gemini-4-carbon", nom: "Gemini 4 Carbon"),
        ChoixModele(id: "gemini-4-argon", nom: "Gemini 4 Argon"),
        ChoixModele(id: "claude-sonnet-5.5", nom: "Claude Sonnet 5.5"),
        ChoixModele(id: "claude-opus-5.5", nom: "Claude Opus 5.5"),
        ChoixModele(id: "gpt-oss-120b", nom: "GPT-OSS 120B"),
    ]

    /// Passés à `codex exec --model` ; vide : celui du compte ChatGPT. `codex debug models` les liste.
    public static let codex = [
        ChoixModele(id: "", nom: "Par défaut", detail: "celui du compte ChatGPT"),
        ChoixModele(id: "gpt-6.1-sol", nom: "GPT-6.1 Sol"),
        ChoixModele(id: "gpt-6-luna", nom: "GPT-6 Luna"),
    ]

    /// Valeur spéciale du menu : saisir un identifiant qui n'est pas dans la liste.
    public static let autre = "\u{1}autre"

    /// Modèles Gemini de l'assistant de rédaction (clé gratuite).
    public static let assistant = [
        ChoixModele(id: Assistant.defaultModel, nom: "Gemini Flash", detail: "rapide"),
        ChoixModele(id: "gemini-flash-lite-latest", nom: "Gemini Flash-Lite", detail: "le plus économe en quota"),
        ChoixModele(id: "gemini-pro-latest", nom: "Gemini Pro", detail: "plus fin, quota gratuit réduit"),
    ]

    /// Nom lisible d'un réglage de modèle ; un identifiant hors liste reste tel quel.
    public static func nom(_ id: String, dans liste: [ChoixModele]) -> String {
        liste.first { $0.id == id }?.nom ?? id
    }

    /// La liste, la valeur actuelle si elle n'y figure pas (rien n'est perdu), puis « Autre… ».
    public static func options(_ liste: [ChoixModele], courant: String) -> [ChoixModele] {
        let valeur = courant.trimmingCharacters(in: .whitespacesAndNewlines)
        var out = liste
        if !valeur.isEmpty, !liste.contains(where: { $0.id == valeur }) { out.append(ChoixModele(id: valeur, nom: valeur)) }
        return out + [ChoixModele(id: autre, nom: "Autre…", detail: "saisir un identifiant")]
    }
}
