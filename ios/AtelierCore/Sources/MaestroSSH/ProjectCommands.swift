import Foundation

/// Commandes d'un projet, lancées sur l'un des serveurs enregistrés.
public struct ProjectCommands: Codable, Hashable, Sendable {
    public var server: UUID?
    /// Dossier du projet sur le serveur ; vide : le dossier personnel de l'utilisateur.
    public var folder: String
    public var list: [SSHServer.Shortcut]

    public init(server: UUID? = nil, folder: String = "", list: [SSHServer.Shortcut] = []) {
        self.server = server; self.folder = folder; self.list = list
    }

    /// Ce que le serveur exécute : depuis le dossier du projet, en s'arrêtant à la première erreur.
    public func script(_ command: String) -> String {
        let steps = ["set -e"] + (folder.isEmpty ? [] : ["cd -- \(Self.quotedPath(folder))"]) + [command]
        return "sh -lc " + Self.quoted(steps.joined(separator: "\n"))
    }

    private static func quoted(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// `~` n'est développé que hors des guillemets.
    private static func quotedPath(_ path: String) -> String {
        if path == "~" { return "\"$HOME\"" }
        return path.hasPrefix("~/") ? "\"$HOME\"/" + quoted(String(path.dropFirst(2))) : quoted(path)
    }
}

extension String {
    /// Rétablit la ponctuation qu'un clavier iOS rend typographique : un shell ne la comprend pas.
    public var shellPunctuation: String {
        [("«\u{a0}", "\""), ("\u{a0}»", "\""), ("«\u{202f}", "\""), ("\u{202f}»", "\""), ("«", "\""), ("»", "\""),
         ("“", "\""), ("”", "\""), ("‘", "'"), ("’", "'"), ("—", "--"), ("\u{a0}", " "), ("\u{202f}", " ")]
            .reduce(self) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }
}
