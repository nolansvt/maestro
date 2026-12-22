import Foundation
import Testing
@testable import AtelierCore

private func user() -> FakeTransport.Route { ("^/user$", 200, ["login": "a"]) }

@Suite("Client GitHub")
struct GitHubClientTests {
    @Test func jetonRefuse() async {
        await #expect { try await GitHubClient(token: "x", transport: FakeTransport.always(401)).listRepos() } throws: {
            ($0 as? GitHubError)?.localizedDescription.contains("Jeton GitHub refusé") == true
        }
    }

    @Test func enTetes() async throws {
        let t = FakeTransport([user(), ("issues$", 200, []), ("pulls$", 200, [])])
        _ = try await GitHubClient(token: "tok", transport: t).listRequests("a/b")
        #expect(t.requests[0].value(forHTTPHeaderField: "Authorization") == "Bearer tok")
        #expect(t.requests[0].value(forHTTPHeaderField: "Accept") == "application/vnd.github+json")
    }

    @Test func labelManuelTransmis() async throws {
        let t = FakeTransport.always(201, ["number": 7, "html_url": "u"])
        let issue = try await GitHubClient(token: "t", transport: t).createIssue("a/b", title: "T", body: "B", labels: ["agy"])
        #expect(issue.number == 7)
        #expect(t.jsonBody()["labels"] as? [String] == ["agy"])
    }

    @Test func listReposActif() async throws {
        let t = FakeTransport([
            ("^/user/repos$", 200, [["full_name": "a/on"], ["full_name": "a/off"]]),
            ("^/repos/a/on/contents/.github/workflows/agents.yml$", 200, ["sha": "s"]),
        ])
        let repos = try await GitHubClient(token: "t", transport: t).listRepos()
        #expect(repos == [Repo(fullName: "a/on", active: true), Repo(fullName: "a/off", active: false)])
    }

    @Test func activate() async throws {
        let t = FakeTransport([("^/user$", 200, ["login": "moi"]), ("runs$", 200, ["workflow_runs": [["id": 8, "name": "x", "status": "completed"]]]), ("dispatches$", 204, nil)])
        let precedente = try await GitHubClient(token: "t", transport: t, atelierRepo: "maestro").activate("moi/projet")
        #expect(precedente == 8)
        let envoi = try #require(t.requests.indices.last)
        #expect(t.requests[envoi].url!.path == "/repos/moi/maestro/actions/workflows/activer-projet.yml/dispatches")
        #expect(t.jsonBody(envoi)["ref"] as? String == "main")
        #expect((t.jsonBody(envoi)["inputs"] as? [String: String])?["repo"] == "moi/projet")
    }

    @Test func etats() async throws {
        let t = FakeTransport([
            user(),
            ("issues$", 200, [
                ["number": 1, "title": "PR", "labels": [["name": "agy"]]],
                ["number": 2, "title": "Cours", "labels": [["name": "agent:en-cours"], ["name": "claude"]]],
                ["number": 3, "title": "Échec", "labels": [["name": "agent:echec"]]],
                ["number": 4, "title": "Attente", "labels": []],
                ["number": 5, "title": "Une PR", "labels": [], "pull_request": [:]],
            ]),
            ("pulls$", 200, [["html_url": "https://pr/9", "body": "Closes #1", "state": "open", "head": ["repo": ["full_name": "a/b"]]]]),
        ])
        let r = try await GitHubClient(token: "t", transport: t).listRequests("a/b")
        #expect(r.map(\.state) == [.prPrete, .enCours, .echec, .enAttente])
        #expect(r[0].prURL?.absoluteString == "https://pr/9")
        #expect(r[0].engine == .agy)
        #expect(r[1].engine == .claude)
        #expect(r[3].engine == nil)
    }

    @Test func filtreCreateurEtForks() async throws {
        let t = FakeTransport([
            user(),
            ("issues$", 200, [["number": 3, "title": "T", "labels": []]]),
            ("pulls$", 200, [["html_url": "https://fork", "body": "Closes #3", "state": "open", "head": ["repo": ["full_name": "inconnu/b"]]]]),
        ])
        let r = try await GitHubClient(token: "t", transport: t).listRequests("a/b")
        #expect(t.requests.contains { $0.url!.query?.contains("creator=a") == true })
        #expect(r[0].state == .enAttente)
    }

    @Test func readJsonAbsent() async throws {
        #expect(try await GitHubClient(token: "t", transport: FakeTransport.always(404)).readJSON("a/b", path: ".atelier.json") == nil)
    }

    @Test func writeJsonBase64EtSha() async throws {
        let t = FakeTransport.always(200)
        try await GitHubClient(token: "t", transport: t).writeJSON("a/b", path: ".atelier.json", data: ["mot": "sécurité"], sha: "abc")
        #expect(t.jsonBody()["sha"] as? String == "abc")
        let content = Data(base64Encoded: t.jsonBody()["content"] as! String)!
        #expect(try JSONDecoder().decode(JSONValue.self, from: content) == ["mot": "sécurité"])
    }

    @Test func readJsonAccents() async throws {
        let b64 = Data(#"{"mot":"sécurité"}"#.utf8).base64EncodedString()
        let r = try await GitHubClient(token: "t", transport: FakeTransport.always(200, ["content": b64, "sha": "z"])).readJSON("a/b", path: "f.json")
        #expect(r?.data == ["mot": "sécurité"])
        #expect(r?.sha == "z")
    }

    @Test func reseauCoupe() async {
        await #expect { try await GitHubClient(token: "t", transport: FakeTransport(error: URLError(.notConnectedToInternet))).listRepos() } throws: {
            ($0 as? GitHubError)?.localizedDescription.contains("GitHub injoignable") == true
        }
    }

    @Test func listCommitsEtDepotVide() async throws {
        let t = FakeTransport([
            ("commits$", 200, [
                [
                    "sha": "abcdef1234567890",
                    "html_url": "https://github.com/a/b/commit/abcdef1",
                    "commit": ["message": "feat: nouveau header\n\ndetails", "author": ["name": "Nolan", "date": "2026-12-15T20:00:00Z"]],
                    "author": ["login": "nolansvt"],
                ],
                [
                    "sha": "1234567890abcdef",
                    "html_url": "https://github.com/a/b/commit/1234567",
                    "commit": ["message": "agent(claude): #14 auth", "author": ["name": "Bot", "date": "2026-12-15T19:00:00Z"]],
                ],
            ]),
        ])
        let commits = try await GitHubClient(token: "t", transport: t).listCommits("a/b")
        #expect(commits.count == 2)
        #expect(commits[0].shortSha == "abcdef1")
        #expect(commits[0].message == "feat: nouveau header")
        #expect(commits[0].author == "nolansvt")
        #expect(commits[0].isFromAgent == false)
        #expect(commits[1].isFromAgent == true)

        let vide = try await GitHubClient(token: "t", transport: FakeTransport.always(409)).listCommits("a/vide")
        #expect(vide.isEmpty)
    }

    @Test func listActivitySeparePRsExternes() async throws {
        let t = FakeTransport([
            user(),
            ("issues$", 200, [["number": 1, "title": "Logo", "labels": [["name": "agy"]]]]),
            ("pulls$", 200, [
                ["number": 10, "title": "Logo PR", "html_url": "https://pr/10", "body": "Closes #1", "state": "open", "head": ["ref": "agent/1", "repo": ["full_name": "a/b"]]],
                ["number": 11, "title": "Maj deps", "html_url": "https://pr/11", "body": "Manuel", "state": "closed", "merged_at": "2026-12-15T18:00:00Z", "user": ["login": "nolansvt"], "head": ["ref": "deps", "repo": ["full_name": "a/b"]]],
            ]),
            ("commits$", 200, [
                ["sha": "9999999aaaa", "commit": ["message": "fix: marge mobile", "author": ["name": "Nolan"]]],
            ]),
        ])
        let act = try await GitHubClient(token: "t", transport: t).listActivity("a/b")
        #expect(act.requests.count == 1)
        #expect(act.requests[0].prNumber == 10)
        #expect(act.externalPRs.count == 1)
        #expect(act.externalPRs[0].number == 11)
        #expect(act.externalPRs[0].state == "merged")
        #expect(act.commits.count == 1)
        #expect(act.commits[0].message == "fix: marge mobile")
    }

    @Test func detailEtMergePR() async throws {
        let t = FakeTransport([
            ("issues/1/comments$", 200, [
                ["id": 101, "body": "PR ouverte par Antigravity", "created_at": "2026-12-15T20:00:00Z", "user": ["login": "github-actions[bot]"]],
            ]),
            ("pulls/10$", 200, [
                "number": 10, "title": "Logo", "body": "Closes #1", "state": "open", "merged": false,
                "mergeable_state": "clean", "html_url": "https://pr/10",
                "additions": 24, "deletions": 3, "changed_files": 2,
                "head": ["ref": "agent/1-agy"], "base": ["ref": "main"],
            ]),
            ("pulls/10/files$", 200, [
                ["filename": "assets/logo.svg", "status": "added", "additions": 20, "deletions": 0, "patch": "+<svg/>"],
                ["filename": "index.html", "status": "modified", "additions": 4, "deletions": 3, "patch": "-old\n+new"],
            ]),
            ("pulls/10/merge$", 200, ["merged": true]),
        ])
        let client = GitHubClient(token: "t", transport: t)
        let detail = try await client.getRequestDetail("a/b", issueNumber: 1, prNumber: 10)
        #expect(detail.comments.count == 1)
        #expect(detail.comments[0].author == "github-actions[bot]")
        #expect(detail.pull?.files.count == 2)
        #expect(detail.pull?.additions == 24)
        #expect(detail.pull?.isOpen == true)

        try await client.mergePull("a/b", number: 10, method: "squash")
        #expect(t.requests.last?.httpMethod == "PUT")
        let mergeBody = try JSONSerialization.jsonObject(with: t.requests.last!.httpBody!) as? [String: Any]
        #expect(mergeBody?["merge_method"] as? String == "squash")

        let tClose = FakeTransport.always(200, ["state": "closed"])
        try await GitHubClient(token: "t", transport: tClose).closePull("a/b", number: 10)
        #expect(tClose.requests[0].httpMethod == "PATCH")
        #expect(tClose.jsonBody()["state"] as? String == "closed")
    }

    @Test func workflowRunsEtAnnulation() async throws {
        let t = FakeTransport([
            ("actions/runs$", 200, [
                "workflow_runs": [
                    ["id": 501, "name": "Agent Atelier", "status": "in_progress", "head_branch": "agent/14-claude", "html_url": "https://github.com/a/b/actions/runs/501"],
                ],
            ]),
            ("actions/runs/501/cancel$", 202, nil),
        ])
        let client = GitHubClient(token: "t", transport: t)
        let runs = try await client.listWorkflowRuns("a/b")
        #expect(runs.count == 1)
        #expect(runs[0].isActive == true)
        try await client.cancelWorkflowRun("a/b", runId: 501)
        #expect(t.requests.last?.httpMethod == "POST")
    }

    @Test func detectionTypeProjetEtPreview() async throws {
        #expect(GitHubClient.detectProjectType(files: ["ios/App/HomeView.swift"]) == .ios)
        #expect(GitHubClient.detectProjectType(files: ["index.html", "styles.css"]) == .web)
        #expect(GitHubClient.detectProjectType(files: ["router/route.mjs"]) == .backend)
        #expect(GitHubClient.extractPreviewURL(from: "Déployé sur https://site-pr-4.vercel.app/home !")?.absoluteString == "https://site-pr-4.vercel.app/home")

        let htmlB64 = Data("<html><head></head><body><img src=\"assets/logo.svg\"></body></html>".utf8).base64EncodedString()
        let svgB64 = Data("<svg><circle r=\"10\"/></svg>".utf8).base64EncodedString()
        let t = FakeTransport([
            ("contents/assets/logo.svg$", 200, ["content": svgB64]),
            ("git/trees/agent/13$", 200, ["tree": [
                ["path": "assets/logo.svg", "type": "blob", "sha": "svg1", "size": 40],
                ["path": "index.html", "type": "blob", "sha": "html1", "size": 60],
            ]]),
            ("git/blobs/svg1$", 200, ["content": svgB64]),
            ("git/blobs/html1$", 200, ["content": htmlB64]),
        ])
        let pr = PullDetails(
            number: 15, title: "Logo", body: "", state: "open", mergeableState: "clean",
            headBranch: "agent/13", baseBranch: "main", additions: 10, deletions: 1, changedFiles: 2, url: nil,
            files: [
                PullFile(filename: "assets/logo.svg", status: "added", additions: 5, deletions: 0, patch: nil),
                PullFile(filename: "index.html", status: "modified", additions: 5, deletions: 1, patch: nil),
            ]
        )
        let preview = try await GitHubClient(token: "t", transport: t).buildPreview("a/b", pr: pr, comments: [])
        #expect(preview.projectType == .web)
        #expect(preview.svgMarkup?.contains("<svg>") == true)
        #expect(preview.inlineHTML?.contains("data:image/svg+xml;base64,") == true)
    }
}
