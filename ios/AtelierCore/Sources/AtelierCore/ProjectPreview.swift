import Foundation

/// Ce que la carte d'aperçu peut montrer : la version actuelle du projet ou une PR ouverte.
public enum PreviewTarget: Hashable, Sendable, Identifiable {
    case project
    case pull(number: Int, issueNumber: Int?)
    public var id: Self { self }
}

extension ProjectActivity {
    /// La version actuelle, puis les PR ouvertes de la plus récente à la plus ancienne.
    public var previewTargets: [PreviewTarget] {
        let agents = requests.compactMap { r in r.isPullOpen ? r.prNumber.map { (number: $0, issue: Optional(r.number)) } : nil }
        let externes = externalPRs.filter { $0.state == "open" }.map { (number: $0.number, issue: Int?.none) }
        let pulls = (agents + externes).sorted { $0.number > $1.number }
        return [.project] + pulls.map { .pull(number: $0.number, issueNumber: $0.issue) }
    }

    /// Dernier commit de ce qui est montré ; il change dès que l'aperçu est à refaire.
    public func revision(of target: PreviewTarget) -> String? {
        switch target {
        case .project: commits.first?.sha
        case .pull(let number, .some): requests.first { $0.prNumber == number }?.pullHead
        case .pull(let number, .none): externalPRs.first { $0.number == number }?.head
        }
    }
}

/// Fichiers d'une branche, avec de quoi lire leur contenu (dépôts privés compris).
struct RepoTree: Sendable {
    struct Blob: Sendable { let sha: String; let size: Int }
    let blobs: [String: Blob]
    var paths: [String] { Array(blobs.keys) }
}

extension GitHubClient {
    private enum Limite {
        static let captures = 4
        static let fichiersIntegres = 30
        static let tailleFichier = 3_000_000
    }

    // MARK: Aperçus

    /// Aperçu de la branche par défaut. `site` : adresse donnée par l'utilisateur, prioritaire.
    /// Site : adresse en ligne, sinon page statique. App native : captures, site de présentation, page, puis README et icône.
    public func buildProjectPreview(_ fullName: String, site: URL? = nil) async throws -> PreviewContent {
        if let site { return PreviewContent(projectType: .web, liveURL: site) }
        struct R: Decodable { let default_branch: String?; let homepage: String?; let has_pages: Bool? }
        let repo = try decode(R.self, try await request("/repos/\(fullName)"))

        if let site = Self.secureURL(repo.homepage) ?? (repo.has_pages == true ? Self.pagesURL(for: fullName) : nil) {
            return PreviewContent(projectType: .web, liveURL: site)
        }

        let tree = try await loadTree(fullName, ref: repo.default_branch ?? "main")
        let type = Self.detectProjectType(files: tree.paths)
        if !type.isNative, let page = try await staticPage(fullName, tree: tree) { return PreviewContent(projectType: type, inlineHTML: page) }
        if let images = try await gallery(fullName, tree: tree) { return PreviewContent(projectType: type, inlineHTML: images) }
        // Le README d'un site ne montre pas le site : la carte propose plutôt d'indiquer son adresse.
        if type == .web { return PreviewContent(projectType: type) }
        if type.isNative {
            if let site = try? await presentationSite(for: fullName) { return PreviewContent(projectType: type, liveURL: site) }
            if let page = try await staticPage(fullName, tree: tree) { return PreviewContent(projectType: type, inlineHTML: page) }
        }
        return PreviewContent(projectType: type, inlineHTML: try await readme(fullName, tree: tree))
    }

    /// Site en ligne d'un dépôt voisin nommé comme le projet, suivi de « site » : `boringnotch` et `boring-notch-site`.
    private func presentationSite(for fullName: String) async throws -> URL? {
        struct R: Decodable { let full_name: String; let homepage: String?; let has_pages: Bool? }
        let simple = { (nom: String) in nom.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "/" } }
        let voisins = try decode([R].self, try await request("/user/repos?per_page=100&affiliation=owner&sort=updated"))
        guard let voisin = voisins.first(where: { simple($0.full_name) == simple(fullName) + "site" }) else { return nil }
        return Self.secureURL(voisin.homepage) ?? (voisin.has_pages == true ? Self.pagesURL(for: voisin.full_name) : nil)
    }

    /// README mis en forme par GitHub, sous l'icône de l'app ; l'icône seule sans README.
    private func readme(_ fullName: String, tree: RepoTree) async throws -> String? {
        let icone = tree.blobs.filter { path, blob in
            (WebAssets.mime(path) ?? "").hasPrefix("image/") && blob.size <= Limite.tailleFichier && ["appicon", "ic_launcher"].contains(where: path.lowercased().contains)
        }.max { ($0.value.size, $0.key) < ($1.value.size, $1.key) }?.key
        let texte = try await request("/repos/\(fullName)/readme", allow404: true, accept: "application/vnd.github.html+json")
        guard icone != nil || texte != nil else { return nil }
        let logo = if let icone { "<img class=\"icone\" alt=\"\" src=\"\(try await dataURI(icone, fullName: fullName, tree: tree))\">" } else { "" }
        let corps = try await embed(String(decoding: texte ?? Data(), as: UTF8.self), pattern: WebAssets.htmlReference, page: "README.md", fullName: fullName, tree: tree)
        return """
        <!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <style>:root{color-scheme:light dark}body{margin:0;padding:18px;font:15px/1.5 -apple-system,system-ui,sans-serif;background:Canvas;color:CanvasText;overflow-wrap:anywhere}
        img{max-width:100%;height:auto}.icone{width:72px;height:72px;border-radius:16px;display:block}h1{font-size:24px}h2{font-size:19px}
        pre{overflow-x:auto;padding:12px;border-radius:10px;background:rgba(127,127,127,.14)}table{border-collapse:collapse;display:block;overflow-x:auto}td,th{padding:6px 10px;border:1px solid rgba(127,127,127,.35)}a{color:#6366f1}</style>
        \(logo)\(corps)
        """
    }

    /// Page statique d'une branche, ses fichiers intégrés. `preferred` : pages à montrer en premier (celles modifiées par une PR).
    func staticPage(_ fullName: String, ref: String, preferred: [String]) async throws -> String? {
        try await staticPage(fullName, tree: try await loadTree(fullName, ref: ref), preferred: preferred)
    }

    static func pagesURL(for fullName: String) -> URL? {
        let parts = fullName.split(separator: "/").map(String.init)
        guard parts.count == 2 else { return nil }
        let host = "\(parts[0].lowercased()).github.io"
        return URL(string: parts[1].lowercased() == host ? "https://\(host)/" : "https://\(host)/\(parts[1])/")
    }

    private static func secureURL(_ raw: String?) -> URL? {
        guard let url = raw.flatMap(URL.init(string:)), url.scheme?.lowercased() == "https", url.host != nil else { return nil }
        return url
    }

    // MARK: Lecture du dépôt

    func loadTree(_ fullName: String, ref: String) async throws -> RepoTree {
        struct E: Decodable { let path: String; let type: String; let sha: String; let size: Int? }
        struct T: Decodable { let tree: [E] }
        let encoded = ref.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ref
        let data: Data?
        do {
            data = try await request("/repos/\(fullName)/git/trees/\(encoded)?recursive=1")
        } catch let e as GitHubError where e.status == 409 {
            return RepoTree(blobs: [:]) // dépôt vide
        }
        let entries = try decode(T.self, data).tree.filter { $0.type == "blob" }
        return RepoTree(blobs: Dictionary(entries.map { ($0.path, .init(sha: $0.sha, size: $0.size ?? 0)) }, uniquingKeysWith: { a, _ in a }))
    }

    private func loadBlob(_ fullName: String, _ blob: RepoTree.Blob) async throws -> Data {
        struct B: Decodable { let content: String }
        let base64 = try decode(B.self, try await request("/repos/\(fullName)/git/blobs/\(blob.sha)")).content
        return Data(base64Encoded: base64, options: .ignoreUnknownCharacters) ?? Data()
    }

    // MARK: Page statique

    private func staticPage(_ fullName: String, tree: RepoTree, preferred: [String] = []) async throws -> String? {
        for path in preferred + ["index.html", "docs/index.html", "public/index.html", "dist/index.html"] {
            guard let blob = tree.blobs[path] else { continue }
            let html = String(decoding: try await loadBlob(fullName, blob), as: UTF8.self)
            if WebAssets.needsBuild(html) { continue }
            return try await embed(html, pattern: WebAssets.htmlReference, page: path, fullName: fullName, tree: tree)
        }
        return nil
    }

    /// Remplace les fichiers locaux cités par leur contenu, pour un rendu sans serveur.
    /// `parents` : fichiers en cours d'intégration, à ne pas reprendre (feuilles CSS qui s'importent mutuellement).
    private func embed(_ text: String, pattern: String, page: String, parents: Set<String> = [], fullName: String, tree: RepoTree) async throws -> String {
        let references = WebAssets.references(in: text, pattern: pattern)
        var cibles: [String: String] = [:]
        for ref in references where cibles.count < Limite.fichiersIntegres {
            guard let path = WebAssets.resolve(ref.value, from: page), WebAssets.mime(path) != nil, !parents.contains(path),
                  let blob = tree.blobs[path], blob.size <= Limite.tailleFichier else { continue }
            cibles[ref.value] = path
        }
        let uris = try await withThrowingTaskGroup(of: (String, String).self) { group in
            for (reference, path) in cibles {
                group.addTask { (reference, try await self.dataURI(path, parents: parents, fullName: fullName, tree: tree)) }
            }
            var resultat: [String: String] = [:]
            for try await (reference, uri) in group { resultat[reference] = uri }
            return resultat
        }
        return references.reversed().reduce(text) { rendu, ref in
            uris[ref.value].map { (rendu as NSString).replacingCharacters(in: ref.range, with: $0) } ?? rendu
        }
    }

    private func dataURI(_ path: String, parents: Set<String> = [], fullName: String, tree: RepoTree) async throws -> String {
        guard let blob = tree.blobs[path], let mime = WebAssets.mime(path) else { return path }
        var data = try await loadBlob(fullName, blob)
        if mime == "text/css" {
            let css = try await embed(String(decoding: data, as: UTF8.self), pattern: WebAssets.cssReference, page: path,
                                      parents: parents.union([path]), fullName: fullName, tree: tree)
            data = Data(css.utf8)
        }
        return "data:\(mime);base64,\(data.base64EncodedString())"
    }

    // MARK: Captures d'une PR

    static let capturesBranch = "atelier-captures"

    /// Dernières captures annoncées par le workflow pour cette PR.
    func loadCaptures(_ fullName: String, pr: Int, comments: [IssueComment]) async throws -> [PreviewCapture] {
        struct M: Decodable { let pr: Int; let fichiers: [String] }
        let annonces = comments.filter { $0.author == Self.botLogin }
            .flatMap { HiddenMarker.values(named: "atelier-captures", in: $0.body, as: M.self) }
        guard let derniere = annonces.last(where: { $0.pr == pr }) else { return [] }
        let tree = try await loadTree(fullName, ref: Self.capturesBranch)
        var captures: [PreviewCapture] = []
        for path in derniere.fichiers {
            guard let blob = tree.blobs[path] else { continue }
            let nom = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
            captures.append(PreviewCapture(name: nom, data: try await loadBlob(fullName, blob)))
        }
        return captures
    }

    // MARK: Captures du dépôt

    private func gallery(_ fullName: String, tree: RepoTree) async throws -> String? {
        let images = tree.blobs.filter { (WebAssets.mime($0.key) ?? "").hasPrefix("image/") && $0.value.size <= Limite.tailleFichier }
        let captures = images.keys.filter { path in ["screenshot", "capture", "apercu", "preview"].contains { path.lowercased().contains($0) } }.sorted()
        guard !captures.isEmpty else { return nil }

        var balises: [String] = []
        for path in captures.prefix(Limite.captures) {
            balises.append("<img alt=\"\" src=\"\(try await dataURI(path, fullName: fullName, tree: tree))\">")
        }
        return """
        <!doctype html><meta name="viewport" content="width=device-width,initial-scale=1">
        <style>body{margin:0;min-height:100vh;display:flex;gap:12px;padding:16px;box-sizing:border-box;align-items:center;overflow-x:auto}
        img{height:calc(100vh - 32px);max-width:100%;object-fit:contain;flex:none;margin:auto;border-radius:12px}</style>
        \(balises.joined())
        """
    }
}

extension ProjectType {
    var isNative: Bool { self == .ios || self == .android }
}
