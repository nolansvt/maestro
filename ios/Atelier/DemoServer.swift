import AtelierCore
import Foundation
import UIKit

/// Mode démo (argument de lancement « -demo ») : fausses réponses GitHub et Gemini, rien ne part sur le réseau.
final class DemoServer: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private let repo = "nolansvt/site-perso"
    private var prochain = 15
    /// Lectures restantes avant que chaque projet activé apparaisse comme actif.
    private var enActivation: [String: Int] = [:]
    private var releve = (id: 70, date: Date().addingTimeInterval(-2700))
    private var issues: [[String: Any]] = [
        ["number": 14, "title": "Refonte de l'authentification avec des sessions", "labels": [["name": "claude"], ["name": "agent:en-cours"]]],
        ["number": 13, "title": "Crée un logo pour la page d'accueil", "labels": [["name": "agy"]]],
        ["number": 12, "title": "Corrige la typo du README", "labels": [["name": "agy"], ["name": "agent:echec"]]],
        ["number": 11, "title": "Ajoute une page contact", "labels": [["name": "codex"]]],
    ]
    private var pulls: [[String: Any]]
    private var runs: [[String: Any]]
    private var surcharge: [String: Any]? = ["claude": ["etapesMax": 8]]
    private var agentsMd = """
    # Instructions pour les agents (AGENTS.md)

    ## Conventions
    - Interface et commentaires en français.
    - Respecter les jetons CSS dans `styles/tokens.css`.
    - Aucune dépendance externe inutile.

    ## Journal
    - 2026-12-15 : Ajout du logo SVG minimaliste dans l'en-tête.
    """

    private static let logo = """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">
      <defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0%" stop-color="#4F46E5"/><stop offset="100%" stop-color="#7C3AED"/></linearGradient></defs>
      <rect width="64" height="64" rx="16" fill="url(#g)"/>
      <path d="M18 44 L32 18 L46 44 M24 35 H40" stroke="#FFFFFF" stroke-width="5" stroke-linecap="round" stroke-linejoin="round" fill="none"/>
    </svg>
    """
    private static let pageAvecLogo = """
    <!doctype html><html lang="fr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
    <style>body{margin:0;font-family:-apple-system,system-ui,sans-serif;background:#F4F6FA;color:#111827}
    header{display:flex;align-items:center;gap:12px;padding:16px 20px;background:#fff;border-bottom:1px solid #E2E6EF}
    .brand{display:flex;align-items:center;gap:10px;font-weight:700;font-size:18px;text-decoration:none;color:#111827}
    .hero{padding:36px 20px;text-align:center}.badge{display:inline-block;background:#EEF2FF;color:#4F46E5;font-size:12px;font-weight:600;padding:5px 12px;border-radius:99px}
    h1{font-size:26px;margin:14px 0 8px}p{color:#6B7280;font-size:15px;line-height:1.5;max-width:320px;margin:0 auto 20px}
    .btn{display:inline-block;background:#4F46E5;color:#fff;padding:11px 20px;border-radius:12px;font-weight:600;text-decoration:none;font-size:14px}</style></head>
    <body><header><a class="brand" href="#"><img src="assets/logo.svg" width="32" height="32" alt="Logo"/><span>Site Perso</span></a></header>
    <section class="hero"><span class="badge">Nouveau logo ✨</span><h1>Bienvenue sur mon site</h1><p>Aperçu en direct de la page d'accueil modifiée par Antigravity dans la PR #15.</p><a class="btn" href="#">Découvrir mes projets</a></section></body></html>
    """
    /// La page avant la PR #15 : sans logo.
    private static let pageActuelle = pageAvecLogo
        .replacingOccurrences(of: "<img src=\"assets/logo.svg\" width=\"32\" height=\"32\" alt=\"Logo\"/>", with: "")
        .replacingOccurrences(of: "Nouveau logo ✨", with: "En ligne")
        .replacingOccurrences(of: "Aperçu en direct de la page d'accueil modifiée par Antigravity dans la PR #15.", with: "Développeur, designer et bricoleur d'apps.")
    private static let jetonsCSS = ":root { --accent: #4F46E5; --radius: 16px; }"

    private var defauts: [String: Any] = [
        "moteurParDefaut": "auto",
        "tri": ["seuil": 3, "designVersAntigravity": true,
                "motsGros": ["refonte", "architecture", "nouvelle fonctionnalite", "migration", "authentification", "base de donnees", "securite", "api", "refactor", "plusieurs pages"],
                "motsPetits": ["typo", "faute", "texte", "renomme", "lien", "petit", "ajuste", "marge"],
                "motsDesign": ["design", "couleur", "style", "css", "mise en page", "interface", "ui", "maquette", "animation", "police", "image", "illustration", "logo", "icone", "visuel"]],
        "claude": ["modele": "sonnet", "etapesMax": 15],
        "antigravity": ["modele": "", "repliSurClaude": true],
        "codex": ["modele": "", "repliSurClaude": true],
        "amorce": ["active": true, "heurePointe": "14:00", "fuseau": "Europe/Paris", "jours": [1, 2, 3, 4, 5]],
        "resultat": ["branche": "agent/{issue}-{moteur}-{run}"],
    ]

    init() {
        let fmt = ISO8601DateFormatter()
        pulls = [
            [
                "number": 15,
                "title": "Crée un logo pour la page d'accueil",
                "html_url": "https://github.com/nolansvt/site-perso/pull/15",
                "body": "Closes #13\n\n**Moteur :** Antigravity — design (logo)\n\n### Résumé\n\nLogo ajouté dans l'en-tête de la page d'accueil.\n- **Nouveau fichier :** `assets/logo.svg`, lisible en clair comme en sombre.\n- `index.html` affiche le logo, avec un texte pour les lecteurs d'écran.",
                "state": "open",
                "merged": false,
                "mergeable_state": "clean",
                "additions": 42,
                "deletions": 4,
                "changed_files": 2,
                "updated_at": fmt.string(from: Date().addingTimeInterval(-1800)),
                "user": ["login": "nolansvt"],
                "head": ["ref": "agent/13-agy-1", "repo": ["full_name": "nolansvt/site-perso"]],
                "base": ["ref": "main"],
            ],
            [
                "number": 16,
                "title": "Mise à jour des polices et dépendances CSS",
                "html_url": "https://github.com/nolansvt/site-perso/pull/16",
                "body": "Ajustements faits en local depuis le terminal : chargement précoce de la police Inter et nettoyage des variables inutilisées.",
                "state": "open",
                "merged": false,
                "mergeable_state": "clean",
                "additions": 18,
                "deletions": 11,
                "changed_files": 2,
                "updated_at": fmt.string(from: Date().addingTimeInterval(-5400)),
                "user": ["login": "nolansvt"],
                "head": ["ref": "chore/fonts", "repo": ["full_name": "nolansvt/site-perso"]],
                "base": ["ref": "main"],
            ],
        ]
        runs = [
            [
                "id": 901,
                "name": "Maestro · Claude (#14)",
                "status": "in_progress",
                "head_branch": "agent/14-claude-1",
                "created_at": fmt.string(from: Date().addingTimeInterval(-140)),
                "html_url": "https://github.com/nolansvt/site-perso/actions/runs/901",
            ],
            [
                "id": 900,
                "name": "Maestro · Antigravity (#13)",
                "status": "completed",
                "conclusion": "success",
                "head_branch": "agent/13-agy-1",
                "created_at": fmt.string(from: Date().addingTimeInterval(-1900)),
                "html_url": "https://github.com/nolansvt/site-perso/actions/runs/900",
            ],
            [
                "id": 899,
                "name": "Maestro · Antigravity (#12)",
                "status": "completed",
                "conclusion": "failure",
                "head_branch": "agent/12-agy-1",
                "created_at": fmt.string(from: Date().addingTimeInterval(-7200)),
                "html_url": "https://github.com/nolansvt/site-perso/actions/runs/899",
            ],
        ]
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try await Task.sleep(for: .milliseconds(350))
        let (status, body) = lock.withLock { route(request) }
        let data: Data
        if let text = body as? String {
            data = Data(text.utf8)
        } else if let obj = body {
            data = try! JSONSerialization.data(withJSONObject: obj)
        } else {
            data = Data()
        }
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

        if url.host?.contains("generativelanguage") == true {
            if method == "GET" { return (200, ["name": "models/gemini-flash-latest"]) }
            return (200, gemini(body))
        }

        // Utilisation des IA
        let actions = "/repos/nolansvt/maestro/actions/"
        if method == "POST", path == actions + "workflows/utilisation.yml/dispatches" {
            releve = (releve.id + 1, Date())
            return (204, nil)
        }
        if path == actions + "workflows/utilisation.yml/runs" {
            return (200, ["workflow_runs": [["id": releve.id, "name": "Utilisation des IA", "status": "completed", "conclusion": "success"]]])
        }
        if path == actions + "runs/\(releve.id)/jobs" { return (200, ["jobs": [["id": releve.id, "name": "relever", "status": "completed"]]]) }
        if path == actions + "jobs/\(releve.id)/logs" { return (200, relevesDemo()) }
        if path == "/repos/\(repo)/issues/comments" {
            let texte = marqueur("agy", Date().addingTimeInterval(-1800)) + marqueur("claude", Date().addingTimeInterval(-9000), tokens: 184_000)
            return (200, [["user": ["login": "github-actions[bot]"], "body": texte]])
        }
        if method == "GET", path.hasPrefix("/repos/\(repo)/commits/") {
            return (200, [
                "sha": url.lastPathComponent,
                "html_url": "https://github.com/\(repo)/commit/\(url.lastPathComponent)",
                "commit": ["message": "feat: ajoute les animations du hero\n\nLe titre apparaît en fondu, sauf si l'utilisateur réduit les animations.",
                           "author": ["name": "Nolan", "date": ISO8601DateFormatter().string(from: Date().addingTimeInterval(-2400))]],
                "author": ["login": "nolansvt"],
                "stats": ["additions": 18, "deletions": 11],
                "files": demoFiles(for: 16),
            ])
        }

        // Activation : le projet devient actif au troisième passage.
        if path == actions + "workflows/activer-projet.yml/runs" { return (200, ["workflow_runs": []]) }
        if method == "POST", path == actions + "workflows/activer-projet.yml/dispatches",
           let nom = (body["inputs"] as? [String: String])?["repo"] {
            enActivation[nom] = 3
            return (204, nil)
        }
        if let nom = enActivation.keys.first(where: { path == "/repos/\($0)/contents/.github/workflows/agents.yml" }), let reste = enActivation[nom] {
            enActivation[nom] = max(0, reste - 1)
            return reste > 0 ? (404, ["message": "Not Found"]) : (200, ["sha": "x"])
        }

        // Actions runs, jobs, logs & annulation
        if method == "GET", path == "/repos/\(repo)/actions/runs" {
            return (200, ["workflow_runs": runs])
        }
        if method == "GET", path.hasPrefix("/repos/\(repo)/actions/runs/"), path.hasSuffix("/jobs") {
            let trimmed = path.dropFirst("/repos/\(repo)/actions/runs/".count).dropLast("/jobs".count)
            let id = Int(trimmed) ?? 0
            let failed = (id == 899)
            return (200, ["jobs": [[
                "id": id * 10 + 1,
                "name": "Exécuter l'agent",
                "status": failed ? "completed" : "in_progress",
                "conclusion": failed ? "failure" : nil,
                "steps": [
                    ["number": 1, "name": "Checkout du dépôt", "status": "completed", "conclusion": "success"],
                    ["number": 2, "name": "Tri de Maestro", "status": "completed", "conclusion": "success"],
                    ["number": 3, "name": failed ? "Exécuter Antigravity" : "Exécuter Claude", "status": failed ? "completed" : "in_progress", "conclusion": failed ? "failure" : nil],
                ],
            ]]])
        }
        if method == "GET", path.hasPrefix("/repos/\(repo)/actions/jobs/"), path.hasSuffix("/logs") {
            let logText = """
            2026-12-16T21:14:02Z [router] Moteur choisi : Antigravity (petite tâche : typo)
            2026-12-16T21:14:05Z [run-agy] Lancement de agy -p /tmp/prompt.md
            2026-12-16T21:14:09Z [run-agy] HTTP 429 Too Many Requests: RESOURCE_EXHAUSTED
            2026-12-16T21:14:09Z [run-agy] Quota gratuit Gemini temporairement atteint.
            2026-12-16T21:14:10Z ##[error]Process completed with exit code 1.
            """
            return (200, logText)
        }
        if method == "POST", path.hasPrefix("/repos/\(repo)/actions/runs/"), path.hasSuffix("/cancel") {
            let trimmed = path.dropFirst("/repos/\(repo)/actions/runs/".count).dropLast("/cancel".count)
            if let id = Int(trimmed), let idx = runs.firstIndex(where: { ($0["id"] as? Int) == id }) {
                runs[idx]["status"] = "completed"
                runs[idx]["conclusion"] = "cancelled"
            }
            return (202, nil)
        }

        // GitHub Actions Secrets sync
        if method == "GET", path.hasSuffix("/actions/secrets/public-key") {
            return (200, ["key_id": "demo-key-1", "key": Data(repeating: 42, count: 32).base64EncodedString()])
        }
        if request.url?.host == "ntfy.sh" { return (200, [:]) }
        if ["PUT", "DELETE"].contains(method), path.contains("/actions/secrets/") {
            return (204, nil)
        }

        // AGENTS.md lecture / écriture
        if method == "GET", path == "/repos/\(repo)/contents/AGENTS.md" {
            return (200, ["content": Data(agentsMd.utf8).base64EncodedString(), "sha": "agents-sha-1"])
        }
        if method == "PUT", path == "/repos/\(repo)/contents/AGENTS.md" {
            if let b64 = body["content"] as? String, let raw = Data(base64Encoded: b64), let text = String(data: raw, encoding: .utf8) {
                agentsMd = text
            }
            return (200, [:])
        }

        // Pièces jointes & fichiers pour preview web/SVG
        if method == "PUT", path.hasPrefix("/repos/\(repo)/contents/.atelier/attachments/") {
            return (201, ["content": ["download_url": "https://raw.githubusercontent.com/\(repo)/main/\(path.dropFirst("/repos/\(repo)/contents/".count))"]])
        }
        if path == "/repos/\(repo)/git/trees/atelier-captures" {
            return (200, ["tree": ["mobile", "ordinateur"].map { ["path": "pr-15/1/\($0).jpg", "type": "blob", "sha": "cap-\($0)", "size": 1000] }])
        }
        if path.hasPrefix("/repos/\(repo)/git/blobs/cap-") {
            let taille = path.hasSuffix("mobile") ? CGSize(width: 390, height: 844) : CGSize(width: 1280, height: 800)
            return (200, ["content": Self.captureDemo(taille).base64EncodedString()])
        }
        if method == "GET", path.hasPrefix("/repos/\(repo)/git/trees/") {
            // Le logo n'existe que sur la branche de la PR #15.
            let avecLogo = path.hasSuffix("/agent/13-agy-1")
            let fichiers = ["index.html": avecLogo ? "html-logo" : "html-actuel", "styles/tokens.css": "css1", "deploy/README.md": "doc1", "deploy/site-perso.service": "svc1"]
                .merging(avecLogo ? ["assets/logo.svg": "svg1"] : [:]) { a, _ in a }
            return (200, ["tree": fichiers.map { ["path": $0.key, "type": "blob", "sha": $0.value, "size": 1000] }])
        }
        if method == "GET", path.hasPrefix("/repos/\(repo)/git/blobs/") {
            let texte: String? = switch url.lastPathComponent {
            case "html-logo": Self.pageAvecLogo
            case "html-actuel": Self.pageActuelle
            case "svg1": Self.logo
            case "css1": Self.jetonsCSS
            default: nil
            }
            return texte.map { (200, ["content": Data($0.utf8).base64EncodedString()]) } ?? (404, ["message": "Not Found"])
        }
        if method == "GET", path == "/repos/\(repo)/contents/assets/logo.svg" {
            return (200, ["content": Data(Self.logo.utf8).base64EncodedString(), "sha": "svg1"])
        }
        if method == "GET", path == "/repos/\(repo)/contents/deploy/README.md" {
            let doc = "## Mise à jour\n\n```bash\ncd /opt/site-perso\ngit pull --ff-only\nsystemctl restart site-perso\n```\n"
            return (200, ["content": Data(doc.utf8).base64EncodedString(), "sha": "doc1"])
        }
        if method == "GET", path == "/repos/\(repo)/contents/index.html" {
            return (200, ["content": Data(Self.pageAvecLogo.utf8).base64EncodedString(), "sha": "html1"])
        }
        if method == "GET", path == "/repos/\(repo)/contents/styles/tokens.css" {
            return (200, ["content": Data(Self.jetonsCSS.utf8).base64EncodedString(), "sha": "css1"])
        }

        // Détail, fichiers, merge et fermeture de PR
        if path.hasPrefix("/repos/\(repo)/pulls/") {
            let suffix = String(path.dropFirst("/repos/\(repo)/pulls/".count))
            let parts = suffix.split(separator: "/").map(String.init)
            if let num = parts.first.flatMap(Int.init) {
                if method == "GET", parts.count == 1 {
                    if let pr = pulls.first(where: { ($0["number"] as? Int) == num }) { return (200, pr) }
                    return (404, ["message": "Not Found"])
                }
                if method == "GET", parts.count == 2, parts[1] == "files" {
                    return (200, demoFiles(for: num))
                }
                if method == "PUT", parts.count == 2, parts[1] == "merge" {
                    if let idx = pulls.firstIndex(where: { ($0["number"] as? Int) == num }) {
                        pulls[idx]["state"] = "closed"
                        pulls[idx]["merged"] = true
                        pulls[idx]["merged_at"] = ISO8601DateFormatter().string(from: Date())
                        return (200, ["merged": true])
                    }
                    return (404, ["message": "Not Found"])
                }
                if method == "PATCH", parts.count == 1 {
                    if let idx = pulls.firstIndex(where: { ($0["number"] as? Int) == num }) {
                        if let st = body["state"] as? String { pulls[idx]["state"] = st }
                        return (200, pulls[idx])
                    }
                    return (404, ["message": "Not Found"])
                }
            }
        }

        // Commentaires d'issue
        if method == "GET", path.hasPrefix("/repos/\(repo)/issues/"), path.hasSuffix("/comments") {
            let trimmed = path.dropFirst("/repos/\(repo)/issues/".count).dropLast("/comments".count)
            let num = Int(trimmed) ?? 0
            return (200, demoComments(for: num))
        }

        switch (method, path) {
        case ("GET", "/repos/\(repo)"): return (200, ["default_branch": "main", "has_pages": false])
        case ("GET", "/user"): return (200, ["login": "nolansvt"])
        case ("GET", "/user/repos"):
            return (200, [repo, "nolansvt/maestro", "nolansvt/cutepets-site", "nolansvt/notes"].map { ["full_name": $0] })
        case ("GET", "/repos/\(repo)/contents/.github/workflows/agents.yml"),
             ("GET", "/repos/nolansvt/cutepets-site/contents/.github/workflows/agents.yml"):
            return (200, ["sha": "x"])
        case ("GET", "/repos/nolansvt/maestro/contents/atelier.config.json"):
            return (200, ["content": encode(defauts), "sha": "d1"])
        case ("PUT", "/repos/nolansvt/maestro/contents/atelier.config.json"):
            if let updated = (body["content"] as? String).flatMap({ Data(base64Encoded: $0) }).flatMap({ try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }) {
                defauts = updated
            }
            return (200, ["content": ["sha": "d2"]])
        case ("GET", "/repos/\(repo)/contents/.atelier.json"):
            return surcharge.map { (200, ["content": encode($0), "sha": "p1"]) } ?? (404, ["message": "Not Found"])
        case ("PUT", "/repos/\(repo)/contents/.atelier.json"):
            surcharge = (body["content"] as? String).flatMap { Data(base64Encoded: $0) }.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            return (200, ["content": ["sha": "p2"]])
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
        case ("GET", "/repos/\(repo)/pulls"): return (200, pulls)
        case ("GET", "/repos/\(repo)/commits"):
            let fmt = ISO8601DateFormatter()
            return (200, [
                [
                    "sha": "e8a1b4c9d2f013579bdf",
                    "html_url": "https://github.com/\(repo)/commit/e8a1b4c",
                    "commit": ["message": "feat: ajoute les animations du hero", "author": ["name": "Nolan", "date": fmt.string(from: Date().addingTimeInterval(-2400))]],
                    "author": ["login": "nolansvt"],
                ],
                [
                    "sha": "7c3f90a2b1d4e5678901",
                    "html_url": "https://github.com/\(repo)/commit/7c3f90a",
                    "commit": ["message": "fix: corrige l'espacement mobile du footer", "author": ["name": "Nolan", "date": fmt.string(from: Date().addingTimeInterval(-9000))]],
                    "author": ["login": "nolansvt"],
                ],
                [
                    "sha": "4b2d81e6f3a098765432",
                    "html_url": "https://github.com/\(repo)/commit/4b2d81e",
                    "commit": ["message": "agent(agy): #13 crée un logo pour la page d'accueil", "author": ["name": "Maestro", "date": fmt.string(from: Date().addingTimeInterval(-18000))]],
                    "author": ["login": "github-actions[bot]"],
                ],
                [
                    "sha": "1f0e9d8c7b6a54321098",
                    "html_url": "https://github.com/\(repo)/commit/1f0e9d8",
                    "commit": ["message": "refactor: simplifie le routeur de navigation", "author": ["name": "Nolan", "date": fmt.string(from: Date().addingTimeInterval(-86400))]],
                    "author": ["login": "nolansvt"],
                ],
            ])
        case ("GET", let p) where p.hasSuffix("/issues") || p.hasSuffix("/pulls") || p.hasSuffix("/commits"): return (200, [])
        default: return (404, ["message": "Not Found"])
        }
    }

    private func marqueur(_ moteur: String, _ date: Date, tokens: Int = 0, fenetres: String = "[]") -> String {
        "<!-- atelier-usage {\"moteur\":\"\(moteur)\",\"releve\":\"\(ISO8601DateFormatter().string(from: date))\",\"tokens\":\(tokens),\"fenetres\":\(fenetres)} -->\n"
    }

    private func relevesDemo() -> String {
        let reset = { (heures: Double) in Int(Date().addingTimeInterval(heures * 3600).timeIntervalSince1970) }
        return marqueur("codex", releve.date, fenetres: "[{\"minutes\":300,\"utilise\":12,\"reset\":\(reset(4))},{\"minutes\":10080,\"utilise\":81,\"reset\":\(reset(50))}]")
            + marqueur("claude", releve.date, tokens: 900, fenetres: "[{\"minutes\":300,\"utilise\":62,\"reset\":\(reset(2.4))},{\"minutes\":10080,\"utilise\":8,\"reset\":\(reset(90))}]")
    }

    private static func captureDemo(_ taille: CGSize) -> Data {
        UIGraphicsImageRenderer(size: taille).jpegData(withCompressionQuality: 0.7) { ctx in
            UIColor(red: 0.31, green: 0.27, blue: 0.9, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: taille))
            ("Site Perso" as NSString).draw(at: CGPoint(x: 32, y: 60), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 44), .foregroundColor: UIColor.white])
        }
    }

    private static let etapesDemo = """
    <!-- atelier-etapes {"moteur":"claude","duree":84,"etapes":[{"type":"note","texte":"Je lis d'abord les conventions du projet."},{"type":"lu","texte":"AGENTS.md"},{"type":"recherche","texte":"logo.svg"},{"type":"lu","texte":"index.html"},{"type":"note","texte":"Le logo n'est pas cliquable : j'ajoute un lien vers l'accueil."},{"type":"modifie","texte":"index.html"},{"type":"commande","texte":"Vérifie que la page est valide"},{"type":"modifie","texte":"AGENTS.md"}]} -->
    """

    private func demoComments(for issue: Int) -> [[String: Any]] {
        let fmt = ISO8601DateFormatter()
        switch issue {
        case 13:
            return [[
                "id": 1000,
                "user": ["login": "github-actions[bot]"],
                "created_at": fmt.string(from: Date().addingTimeInterval(-1700)),
                "body": "Captures de la PR #15\n<!-- atelier-captures {\"pr\":15,\"fichiers\":[\"pr-15/1/mobile.jpg\",\"pr-15/1/ordinateur.jpg\"]} -->",
            ], [
                "id": 1001,
                "user": ["login": "github-actions[bot]"],
                "created_at": fmt.string(from: Date().addingTimeInterval(-1800)),
                "body": "Pull request prête : https://github.com/nolansvt/site-perso/pull/15\nMoteur : Antigravity — design (logo)",
            ], [
                "id": 1004,
                "user": ["login": "github-actions[bot]"],
                "created_at": fmt.string(from: Date().addingTimeInterval(-900)),
                "body": "Pull request mise à jour : https://github.com/nolansvt/site-perso/pull/15\nMoteur : Claude — choix manuel\n\nLe logo mène maintenant à l'accueil.\n- `index.html` : lien ajouté autour du logo.\n- `AGENTS.md` : une ligne dans le Journal.\n" + Self.etapesDemo,
            ]]
        case 12:
            return [[
                "id": 1002,
                "user": ["login": "github-actions[bot]"],
                "created_at": fmt.string(from: Date().addingTimeInterval(-7200)),
                "body": "Échec d'Antigravity : quota Gemini temporairement atteint (HTTP 429). Utilise « Continuer » pour relancer ou basculer sur Claude.",
            ]]
        case 14:
            return [[
                "id": 1003,
                "user": ["login": "github-actions[bot]"],
                "created_at": fmt.string(from: Date().addingTimeInterval(-300)),
                "body": "Claude : grosse tâche (refonte, authentification). Exécution en cours…",
            ]]
        default:
            return []
        }
    }

    private func demoFiles(for pr: Int) -> [[String: Any]] {
        if pr == 15 {
            return [
                [
                    "filename": "assets/logo.svg",
                    "status": "added",
                    "additions": 34,
                    "deletions": 0,
                    "patch": "@@ -0,0 +1,6 @@\n+<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 32 32\">\n+  <rect width=\"32\" height=\"32\" rx=\"8\" fill=\"#4F46E5\"/>\n+  <path d=\"M9 22L16 9l7 13\" stroke=\"#FFF\" stroke-width=\"2.5\" fill=\"none\"/>\n+</svg>",
                ],
                [
                    "filename": "index.html",
                    "status": "modified",
                    "additions": 8,
                    "deletions": 4,
                    "patch": "@@ -12,7 +12,11 @@\n   <header class=\"topbar\">\n-    <span class=\"brand\">Site Perso</span>\n+    <a href=\"/\" class=\"brand\">\n+      <img src=\"assets/logo.svg\" alt=\"Logo\" width=\"28\" height=\"28\" />\n+      <span>Site Perso</span>\n+    </a>\n   </header>",
                ],
            ]
        }
        return [
            [
                "filename": "styles/tokens.css",
                "status": "modified",
                "additions": 12,
                "deletions": 7,
                "patch": "@@ -1,8 +1,13 @@\n :root {\n-  --font-sans: system-ui, sans-serif;\n+  --font-sans: 'Inter', system-ui, sans-serif;\n+  --radius-card: 16px;\n }",
            ],
            [
                "filename": "index.html",
                "status": "modified",
                "additions": 6,
                "deletions": 4,
                "patch": "@@ -4,4 +4,6 @@\n   <title>Site Perso</title>\n+  <link rel=\"preconnect\" href=\"https://fonts.googleapis.com\">\n   <link rel=\"stylesheet\" href=\"styles/tokens.css\">",
            ],
        ]
    }

    private func gemini(_ body: [String: Any]) -> [String: Any] {
        let prompt = ((body["contents"] as? [[String: Any]])?.first?["parts"] as? [[String: Any]])?.first?["text"] as? String ?? ""
        let demande = prompt.components(separatedBy: "Demande :\n").last?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Demande"
        let premiere = draftWithoutAssistant(demande).title
        let titre = premiere.prefix(1).uppercased() + premiere.dropFirst()
        let issue: [String: Any] = [
            "type": "issue",
            "title": titre,
            "body": "## Contexte\n\(demande)\n\n## Attendu\nLa modification décrite, dans le style existant du site.\n\n## Critères de fin\n- Le changement est visible sur la page concernée\n- Rien d'autre n'est modifié",
        ]
        let text = String(decoding: try! JSONSerialization.data(withJSONObject: issue), as: UTF8.self)
        return ["candidates": [["content": ["parts": [["text": text]]]]]]
    }
}
