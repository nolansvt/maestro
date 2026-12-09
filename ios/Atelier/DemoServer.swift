import AtelierCore
import Foundation

/// Mode démo (argument de lancement « -demo ») : fausses réponses GitHub et Gemini, rien ne part sur le réseau.
final class DemoServer: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private let repo = "nolansvt/site-perso"
    private var prochain = 15
    private var issues: [[String: Any]] = [
        ["number": 14, "title": "Refonte de l'authentification avec des sessions", "labels": [["name": "claude"], ["name": "agent:en-cours"]]],
        ["number": 13, "title": "Crée un logo pour la page d'accueil", "labels": [["name": "agy"]]],
        ["number": 12, "title": "Corrige la typo du README", "labels": [["name": "agy"], ["name": "agent:echec"]]],
        ["number": 11, "title": "Ajoute une page contact", "labels": []],
    ]
    private var surcharge: [String: Any]? = ["claude": ["etapesMax": 8]]

    private let defauts: [String: Any] = [
        "moteurParDefaut": "auto",
        "tri": ["seuil": 3, "designVersAntigravity": true,
                "motsGros": ["refonte", "architecture", "nouvelle fonctionnalite", "migration", "authentification", "base de donnees", "securite", "api", "refactor", "plusieurs pages"],
                "motsPetits": ["typo", "faute", "texte", "renomme", "lien", "petit", "ajuste", "marge"],
                "motsDesign": ["design", "couleur", "style", "css", "mise en page", "interface", "ui", "maquette", "animation", "police", "image", "illustration", "logo", "icone", "visuel"]],
        "claude": ["modele": "sonnet", "etapesMax": 15],
        "antigravity": ["modele": "", "repliSurClaude": true],
        "resultat": ["branche": "agent/{issue}-{moteur}-{run}"],
    ]

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try await Task.sleep(for: .milliseconds(450))
        let (status, body) = lock.withLock { route(request) }
        let data = body.map { try! JSONSerialization.data(withJSONObject: $0) } ?? Data()
        return (data, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }

    private func encode(_ object: [String: Any]) -> String {
        (try! JSONSerialization.data(withJSONObject: object)).base64EncodedString()
    }

    private func route(_ request: URLRequest) -> (Int, Any?) {
        let url = request.url!
        let path = url.path
        let method = request.httpMethod ?? "GET"
        let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]

        if url.host?.contains("generativelanguage") == true { return (200, gemini(body)) }
        switch (method, path) {
        case ("GET", "/user"): return (200, ["login": "nolansvt"])
        case ("GET", "/user/repos"):
            return (200, [repo, "nolansvt/maestro", "nolansvt/cutepets-site", "nolansvt/notes"].map { ["full_name": $0] })
        case ("GET", "/repos/\(repo)/contents/.github/workflows/agents.yml"),
             ("GET", "/repos/nolansvt/cutepets-site/contents/.github/workflows/agents.yml"):
            return (200, ["sha": "x"])
        case ("GET", "/repos/nolansvt/maestro/contents/atelier.config.json"):
            return (200, ["content": encode(defauts), "sha": "d1"])
        case ("GET", "/repos/\(repo)/contents/.atelier.json"):
            return surcharge.map { (200, ["content": encode($0), "sha": "p1"]) } ?? (404, ["message": "Not Found"])
        case ("PUT", "/repos/\(repo)/contents/.atelier.json"):
            surcharge = (body["content"] as? String).flatMap { Data(base64Encoded: $0) }.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            return (200, [:])
        case ("DELETE", "/repos/\(repo)/contents/.atelier.json"):
            surcharge = nil
            return (200, [:])
        case ("PUT", _): return (200, [:])
        case ("POST", let p) where p.hasSuffix("/dispatches"): return (204, nil)
        case ("POST", "/repos/\(repo)/issues"):
            let n = prochain
            prochain += 1
            let labels = (body["labels"] as? [String] ?? []).map { ["name": $0] }
            issues.insert(["number": n, "title": body["title"] as? String ?? "", "labels": labels], at: 0)
            return (201, ["number": n, "html_url": "https://github.com/\(repo)/issues/\(n)"])
        case ("POST", let p) where p.hasSuffix("/comments"): return (201, [:])
        case ("GET", "/repos/\(repo)/issues"): return (200, issues)
        case ("GET", "/repos/\(repo)/pulls"):
            return (200, [["html_url": "https://github.com/\(repo)/pull/15", "body": "Closes #13", "state": "open", "head": ["repo": ["full_name": repo]]]])
        case ("GET", let p) where p.hasSuffix("/issues") || p.hasSuffix("/pulls"): return (200, [])
        default: return (404, ["message": "Not Found"])
        }
    }

    private func gemini(_ body: [String: Any]) -> [String: Any] {
        let prompt = ((body["contents"] as? [[String: Any]])?.first?["parts"] as? [[String: Any]])?.first?["text"] as? String ?? ""
        let demande = prompt.components(separatedBy: "Demande :\n").last?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Demande"
        let premiere = demande.split(separator: "\n").first.map(String.init) ?? demande
        let titre = premiere.prefix(1).uppercased() + premiere.dropFirst().prefix(66)
        let issue: [String: Any] = [
            "type": "issue",
            "title": titre,
            "body": "## Contexte\n\(demande)\n\n## Attendu\nLa modification décrite, dans le style existant du site.\n\n## Critères de fin\n- Le changement est visible sur la page concernée\n- Rien d'autre n'est modifié",
        ]
        let text = String(decoding: try! JSONSerialization.data(withJSONObject: issue), as: UTF8.self)
        return ["candidates": [["content": ["parts": [["text": text]]]]]]
    }
}
