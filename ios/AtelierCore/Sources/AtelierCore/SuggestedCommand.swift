import Foundation

/// Commande de serveur trouvée dans un dépôt. Proposée à l'utilisateur, jamais lancée d'elle-même.
public struct SuggestedCommand: Equatable, Sendable {
    public let name: String
    public let command: String

    /// Documents où chercher la façon de mettre le site à jour, du plus précis au plus général.
    static let docPaths = ["deploy/README.md", "docs/deploy.md", "docs/deployment.md", "DEPLOY.md", "DEPLOYMENT.md", "README.md"]

    static func find(paths: [String], docs: [String]) -> [SuggestedCommand] {
        let service = paths.filter { $0.hasSuffix(".service") }
            .map { ($0 as NSString).lastPathComponent.replacingOccurrences(of: ".service", with: "") }
            .first { $0.wholeMatch(of: /[A-Za-z0-9_.-]+/) != nil }
        let docker = paths.contains { ["docker-compose.yml", "docker-compose.yaml", "compose.yml", "compose.yaml"].contains($0) }

        var found: [SuggestedCommand] = []
        if let update = docs.lazy.compactMap(updateBlock).first {
            found.append(.init(name: "Mettre à jour", command: update))
        } else if docker {
            found.append(.init(name: "Mettre à jour", command: "git pull --ff-only\ndocker compose up -d --build"))
        }
        if let service {
            found.append(.init(name: "État du service", command: "systemctl status \(service) --no-pager"))
            found.append(.init(name: "Journaux", command: "journalctl -u \(service) -n 100 --no-pager"))
        } else if docker {
            found.append(.init(name: "État des conteneurs", command: "docker compose ps"))
            found.append(.init(name: "Journaux", command: "docker compose logs --tail 100"))
        }
        return found
    }

    /// Premier bloc de commandes sous un titre « Mise à jour » ; un bloc à trous (`<serveur>`) est ignoré.
    private static func updateBlock(_ doc: String) -> String? {
        var inSection = false
        var block: [String]?
        for line in doc.components(separatedBy: .newlines) {
            let text = line.trimmingCharacters(in: .whitespaces)
            if let lines = block {
                guard text.hasPrefix("```") else { block = lines + [line]; continue }
                let command = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                if !command.isEmpty, command.firstMatch(of: /<[^<>\n]+>/) == nil { return command }
                block = nil
            } else if text.hasPrefix("#") {
                inSection = text.firstMatch(of: /(?i)mise à jour|mettre à jour|\bupdat(e|ing)\b|\bupgrad(e|ing)\b/) != nil
            } else if inSection, text.wholeMatch(of: /```(bash|sh|shell|console)?/) != nil {
                block = []
            }
        }
        return nil
    }
}

extension GitHubClient {
    public func suggestedCommands(_ fullName: String) async throws -> [SuggestedCommand] {
        let tree = try await loadTree(fullName, ref: "HEAD")
        let paths = tree.blobs.keys.sorted()
        var docs: [String] = []
        for path in SuggestedCommand.docPaths where paths.contains(path) {
            if let text = try await readTextFile(fullName, path: path) { docs.append(text) }
        }
        return SuggestedCommand.find(paths: paths, docs: docs)
    }
}
