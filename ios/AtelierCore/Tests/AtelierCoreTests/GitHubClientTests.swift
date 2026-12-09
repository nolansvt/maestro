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
        let t = FakeTransport.always(204, nil)
        try await GitHubClient(token: "t", transport: t, atelierRepo: "maestro").activate("moi/projet")
        #expect(t.requests[0].url!.path == "/repos/moi/maestro/actions/workflows/activer-projet.yml/dispatches")
        #expect(t.jsonBody()["ref"] as? String == "main")
        #expect((t.jsonBody()["inputs"] as? [String: String])?["repo"] == "moi/projet")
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
}
