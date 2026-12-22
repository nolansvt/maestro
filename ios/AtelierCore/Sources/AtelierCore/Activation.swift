import Foundation

/// Où en est l'activation d'un projet.
public enum ActivationStatus: Equatable, Sendable { case running, active, failed }

extension GitHubClient {
    private static let activationWorkflow = "activer-projet.yml"

    /// Déclenche l'activation. Rend l'exécution précédente, pour reconnaître la nouvelle.
    @discardableResult
    public func activate(_ fullName: String) async throws -> Int {
        let precedente = try await activationRuns().map(\.id).max() ?? 0
        _ = try await request("/repos/\(try await me())/\(atelierRepo)/actions/workflows/\(Self.activationWorkflow)/dispatches",
                              method: "POST", body: ["ref": "main", "inputs": ["repo": fullName]])
        return precedente
    }

    /// Le projet est actif dès que son workflow est installé ; un échec se lit sur l'exécution qui porte son nom.
    public func activationStatus(_ fullName: String, after precedente: Int) async throws -> ActivationStatus {
        if try await request("/repos/\(fullName)/contents/.github/workflows/agents.yml", allow404: true) != nil { return .active }
        let run = try await activationRuns().first { $0.id > precedente && $0.displayTitle?.split(separator: " ").last.map(String.init) == fullName }
        guard let run, !run.isActive, run.conclusion != "success" else { return .running }
        return .failed
    }

    private func activationRuns() async throws -> [WorkflowRun] {
        try await listRuns("/repos/\(try await me())/\(atelierRepo)/actions/workflows/\(Self.activationWorkflow)/runs?per_page=10")
    }
}

/// Adresse d'un site saisie à la main.
public enum SiteAddress {
    /// HTTPS seulement : iOS refuse d'afficher une page non chiffrée.
    public static func url(from saisie: String) -> URL? {
        let texte = saisie.trimmingCharacters(in: .whitespacesAndNewlines)
        let complet = texte.contains("://") ? texte : "https://\(texte)"
        guard let url = URL(string: complet), url.scheme?.lowercased() == "https",
              let host = url.host, host.contains("."), url.user == nil else { return nil }
        return url
    }
}
