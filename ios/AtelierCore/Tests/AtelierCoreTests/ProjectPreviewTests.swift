import Foundation
import Testing
@testable import AtelierCore

@Suite("Aperçu du projet") struct ProjectPreviewTests {
    private func depot(homepage: String? = nil, pages: Bool = false) -> FakeTransport.Route {
        ("^/repos/a/b$", 200, ["default_branch": "main", "homepage": homepage as Any? ?? NSNull(), "has_pages": pages])
    }

    /// Arbre et contenus d'un faux dépôt ; le SHA de chaque fichier est son rang.
    private func fichiers(_ contenus: [(path: String, text: String)], branche: String = "main") -> [FakeTransport.Route] {
        let arbre = contenus.enumerated().map { rang, f in
            ["path": f.path, "type": "blob", "sha": "s\(rang)", "size": f.text.utf8.count] as [String: Any]
        }
        let blobs = contenus.enumerated().map { rang, f -> FakeTransport.Route in
            ("git/blobs/s\(rang)$", 200, ["content": Data(f.text.utf8).base64EncodedString()])
        }
        return [("git/trees/\(branche)$", 200, ["tree": arbre])] + blobs
    }

    private func apercu(_ routes: [FakeTransport.Route]) async throws -> PreviewContent {
        try await GitHubClient(token: "t", transport: FakeTransport(routes)).buildProjectPreview("a/b")
    }

    private func base64(_ text: String) -> String { Data(text.utf8).base64EncodedString() }

    // MARK: Site en ligne

    @Test func siteIndiqueSurLeDepotPrioritaire() async throws {
        let p = try await apercu([depot(homepage: "https://exemple.fr", pages: true)])
        #expect(p.liveURL?.absoluteString == "https://exemple.fr")
        #expect(p.projectType == .web)
    }

    @Test func githubPagesSansAdresseIndiquee() async throws {
        let p = try await apercu([depot(homepage: "", pages: true)])
        #expect(p.liveURL?.absoluteString == "https://a.github.io/b/")
    }

    @Test func githubPagesDuCompteALaRacine() {
        #expect(GitHubClient.pagesURL(for: "Nolan/nolan.github.io")?.absoluteString == "https://nolan.github.io/")
    }

    @Test func adresseNonSecuriseeIgnoree() async throws {
        let p = try await apercu([depot(homepage: "http://exemple.fr")] + fichiers([]))
        #expect(p.liveURL == nil)
    }

    // MARK: Page statique

    @Test func pageStatiqueAvecFichiersIntegres() async throws {
        let html = #"<head><link rel="stylesheet" href="style/style.css?v=2"></head><img src='/img/a.png'><script src="js/app.js"></script><a href="about.html">x</a>"#
        let p = try await apercu([depot()] + fichiers([
            ("index.html", html), ("style/style.css", "body{color:red}"), ("img/a.png", "PNG"), ("js/app.js", "go()"), ("about.html", "x"),
        ]))
        let rendu = try #require(p.inlineHTML)
        #expect(rendu.contains("href=\"data:text/css;base64,\(base64("body{color:red}"))\""))
        #expect(rendu.contains("src='data:image/png;base64,\(base64("PNG"))'"))
        #expect(rendu.contains("src=\"data:text/javascript;base64,\(base64("go()"))\""))
        #expect(rendu.contains("href=\"about.html\""))
    }

    @Test func imagesDuCSSIntegrees() async throws {
        let p = try await apercu([depot()] + fichiers([
            ("index.html", #"<link href="css/s.css">"#), ("css/s.css", "a{background:url(../img/f.png)}"), ("img/f.png", "PNG"),
        ]))
        let css = "a{background:url(data:image/png;base64,\(base64("PNG")))}"
        #expect(p.inlineHTML?.contains(base64(css)) == true)
    }

    @Test(.timeLimit(.minutes(1))) func feuillesCSSQuiSImportentMutuellementNeBouclentPas() async throws {
        let p = try await apercu([depot()] + fichiers([
            ("index.html", #"<link href="a.css">"#), ("a.css", "@import url(b.css);"), ("b.css", "@import url(a.css);p{}"),
        ]))
        let b = "@import url(a.css);p{}"
        #expect(p.inlineHTML?.contains(base64("@import url(data:text/css;base64,\(base64(b)));")) == true)
    }

    @Test func liensExternesEtFichiersAbsentsInchanges() async throws {
        let html = #"<link href="https://x.fr/a.css"><script src="//x.fr/b.js"></script><img src="absent.png">"#
        let p = try await apercu([depot()] + fichiers([("index.html", html)]))
        #expect(p.inlineHTML == html)
    }

    @Test func pageACompilerIgnoreeAuProfitDeLaVersionConstruite() async throws {
        let p = try await apercu([depot()] + fichiers([
            ("index.html", #"<div id="root"></div><script type="module" src="/src/main.tsx"></script>"#),
            ("dist/index.html", "<h1>Construit</h1>"),
        ]))
        #expect(p.inlineHTML == "<h1>Construit</h1>")
    }

    @Test func projetACompilerSansVisuelNAfficheRien() async throws {
        let p = try await apercu([depot()] + fichiers([
            ("index.html", #"<script type="module" src="/src/main.jsx"></script>"#), ("src/main.jsx", "x"),
        ]))
        #expect(p.hasVisualPreview == false)
        #expect(p.projectType == .web)
    }

    @Test func scriptSimpleDansUnDossierSrcResteAffiche() async throws {
        let p = try await apercu([depot()] + fichiers([("index.html", #"<script src="src/app.js"></script>"#), ("src/app.js", "go()")]))
        #expect(p.inlineHTML?.contains(base64("go()")) == true)
    }

    // MARK: Images du dépôt

    @Test func appNativeMontreSesCapturesAvantSonIcone() async throws {
        let p = try await apercu([depot()] + fichiers([
            ("App/Main.swift", "x"), ("Assets.xcassets/AppIcon.appiconset/icon.png", "ICONE"), ("AppStore/screenshots/1.png", "CAPTURE"),
        ]))
        #expect(p.projectType == .ios)
        #expect(p.inlineHTML?.contains(base64("CAPTURE")) == true)
        #expect(p.inlineHTML?.contains(base64("ICONE")) == false)
    }

    @Test func appNativeSansCaptureMontreSaPlusGrandeIcone() async throws {
        let p = try await apercu([depot()] + fichiers([
            ("App/Main.swift", "x"), ("AppIcon.appiconset/16.png", "PETITE"), ("AppIcon.appiconset/512.png", "GRANDE-ICONE"),
        ]))
        #expect(p.inlineHTML?.contains(base64("GRANDE-ICONE")) == true)
        #expect(p.inlineHTML?.contains(base64("PETITE")) == false)
    }

    // MARK: Ce que fait une app native

    private let presentation = [
        ["full_name": "a/b", "has_pages": false], ["full_name": "a/B_-Site", "has_pages": true], ["full_name": "a/autre-site", "has_pages": true],
    ]

    @Test func appNativeMontreSonSiteDePresentation() async throws {
        let p = try await apercu([depot(), ("^/user/repos$", 200, presentation)] + fichiers([("App/Main.swift", "x"), ("AppIcon.appiconset/1.png", "ICONE")]))
        #expect(p.liveURL?.absoluteString == "https://a.github.io/B_-Site/")
        #expect(p.projectType == .ios)
    }

    @Test func capturesDuDepotAvantLeSiteDePresentation() async throws {
        let p = try await apercu([depot(), ("^/user/repos$", 200, presentation)] + fichiers([("App/Main.swift", "x"), ("screenshots/1.png", "CAPTURE")]))
        #expect(p.liveURL == nil)
        #expect(p.inlineHTML?.contains(base64("CAPTURE")) == true)
    }

    @Test func appNativeSansSiteMontreSonReadmeEtSonIcone() async throws {
        let p = try await apercu([depot(), ("^/user/repos$", 200, []), ("^/repos/a/b/readme$", 200, "<h1>Mon app</h1><img src=\"docs/vue.png\">")] + fichiers([
            ("App/Main.swift", "x"), ("AppIcon.appiconset/1.png", "ICONE"), ("docs/vue.png", "VUE"),
        ]))
        let rendu = try #require(p.inlineHTML)
        #expect(rendu.contains("<h1>Mon app</h1>"))
        #expect(rendu.contains(base64("ICONE")))
        #expect(rendu.contains(base64("VUE")))
    }

    @Test func outilSansPageMontreSonReadme() async throws {
        let p = try await apercu([depot(), ("^/repos/a/b/readme$", 200, "<p>Un outil</p>")] + fichiers([("main.py", "x")]))
        #expect(p.inlineHTML?.contains("<p>Un outil</p>") == true)
    }

    /// Le README d'un site ne montre pas le site : mieux vaut proposer d'indiquer son adresse.
    @Test func siteAvecServeurSansAdresseNAfficheRien() async throws {
        let p = try await apercu([depot(), ("^/repos/a/b/readme$", 200, "<h1>site</h1>")] + fichiers([("web/templates/base.html", "{% block %}")]))
        #expect(p.hasVisualPreview == false)
        #expect(p.projectType == .web)
    }

    @Test func adresseChoisieAvantTout() async throws {
        let site = try #require(URL(string: "https://candidatures.exemple.fr"))
        let t = FakeTransport([depot(homepage: "https://ancien.fr")])
        let p = try await GitHubClient(token: "t", transport: t).buildProjectPreview("a/b", site: site)
        #expect(p.liveURL == site)
        #expect(t.requests.isEmpty)
    }

    // MARK: Erreurs

    @Test func depotVideSansApercu() async throws {
        let p = try await apercu([depot(), ("git/trees/", 409, ["message": "Git Repository is empty."])])
        #expect(p.hasVisualPreview == false)
    }

    @Test func erreurGitHubRemontee() async {
        await #expect(throws: GitHubError.self) { try await apercu([("^/repos/a/b$", 401, [:])]) }
    }

    // MARK: PR

    private func pull(_ files: [String], headSha: String? = nil) -> PullDetails {
        PullDetails(number: 4, title: "t", body: "", state: "open", mergeableState: nil, headBranch: "agent/4-agy-1", baseBranch: "main",
                    additions: 1, deletions: 0, changedFiles: files.count, url: nil,
                    files: files.map { PullFile(filename: $0, status: "modified", additions: 1, deletions: 0, patch: nil) },
                    headSha: headSha)
    }

    @Test func prQuiNeToucheQueLeCSSMontreLaPageDeSaBranche() async throws {
        let routes = fichiers([("index.html", #"<link href="s.css">"#), ("s.css", "b{}")], branche: "agent/4-agy-1")
        let p = try await GitHubClient(token: "t", transport: FakeTransport(routes)).buildPreview("a/b", pr: pull(["s.css"]), comments: [])
        #expect(p.inlineHTML?.contains(base64("b{}")) == true)
    }

    @Test func prMontreDAbordLaPageModifiee() async throws {
        let routes = fichiers([("index.html", "accueil"), ("contact.html", "contact")], branche: "agent/4-agy-1")
        let p = try await GitHubClient(token: "t", transport: FakeTransport(routes)).buildPreview("a/b", pr: pull(["contact.html"]), comments: [])
        #expect(p.inlineHTML == "contact")
    }

    /// La branche d'un fork peut porter le même nom qu'une branche du dépôt (« main »).
    @Test func prLueParSonCommitEtNonParLeNomDeSaBranche() async throws {
        let routes = fichiers([("index.html", "fork")], branche: "abc123")
        let p = try await GitHubClient(token: "t", transport: FakeTransport(routes)).buildPreview("a/b", pr: pull(["index.html"], headSha: "abc123"), comments: [])
        #expect(p.inlineHTML == "fork")
    }

    @Test func detailDUnePRDonneSonDernierCommit() async throws {
        let t = FakeTransport([
            ("/files$", 200, [Any]()),
            ("/pulls/4$", 200, ["number": 4, "title": "t", "state": "open", "head": ["ref": "main", "sha": "abc123"]]),
        ])
        #expect(try await GitHubClient(token: "t", transport: t).getPullDetail("a/b", prNumber: 4).headSha == "abc123")
    }

    @Test func erreurPendantLApercuDUnePRRemontee() async {
        let client = GitHubClient(token: "t", transport: FakeTransport.always(403))
        await #expect(throws: GitHubError.self) { try await client.buildPreview("a/b", pr: pull(["index.html"]), comments: []) }
    }

    // MARK: Pastilles

    @Test func pastillesProjetPuisPROuvertes() async throws {
        let t = FakeTransport([
            ("^/user$", 200, ["login": "a"]),
            ("/commits$", 200, [Any]()),
            ("/issues$", 200, [
                ["number": 1, "title": "x", "state": "open", "labels": [Any]()],
                ["number": 2, "title": "y", "state": "closed", "labels": [Any]()],
            ]),
            ("/pulls$", 200, [
                ["number": 5, "title": "x", "html_url": "https://g/5", "body": "Closes #1", "state": "open", "head": ["ref": "r", "sha": "tete5", "repo": ["full_name": "a/b"]]],
                ["number": 6, "title": "y", "html_url": "https://g/6", "body": "Closes #2", "state": "closed", "merged_at": "2026-12-01T00:00:00Z", "head": ["ref": "r", "repo": ["full_name": "a/b"]]],
                ["number": 7, "title": "z", "html_url": "https://g/7", "state": "open", "head": ["ref": "main", "sha": "tete7"]],
                ["number": 8, "title": "z", "html_url": "https://g/8", "state": "closed"],
            ]),
        ])
        let activite = try await GitHubClient(token: "t", transport: t).listActivity("a/b")
        #expect(activite.previewTargets == [.project, .pull(number: 7, issueNumber: nil), .pull(number: 5, issueNumber: 1)])
        // Un nouveau commit sur une PR change sa révision, donc recharge son aperçu.
        #expect(activite.revision(of: .pull(number: 5, issueNumber: 1)) == "tete5")
        #expect(activite.revision(of: .pull(number: 7, issueNumber: nil)) == "tete7")
        #expect(activite.revision(of: .project) == nil)
    }
}
