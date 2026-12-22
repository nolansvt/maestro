import Foundation
import Testing
@testable import AtelierCore

/// Défauts relevés par la revue.
@Suite("Revue")
struct RevueTests {
    @Test func issueFermeeSansPRTerminee() async throws {
        let t = FakeTransport([
            ("^/user$", 200, ["login": "a"]),
            ("issues$", 200, [
                ["number": 1, "title": "Fermée", "state": "closed", "labels": []],
                ["number": 2, "title": "Ouverte", "state": "open", "labels": []],
            ]),
            ("pulls$", 200, []),
        ])
        let r = try await GitHubClient(token: "t", transport: t).listRequests("a/b")
        #expect(r.map(\.state) == [.fermee, .enAttente])
    }

    @Test func annulationPasPrisePourPanneReseau() async {
        let client = GitHubClient(token: "t", transport: FakeTransport(error: CancellationError()))
        await #expect(throws: CancellationError.self) { try await client.listRepos() }
        let client2 = GitHubClient(token: "t", transport: FakeTransport(error: URLError(.cancelled)))
        await #expect(throws: CancellationError.self) { try await client2.listRepos() }
    }

    @Test func loginMisEnCache() async throws {
        let t = FakeTransport([("^/user$", 200, ["login": "a"]), ("issues$", 200, []), ("pulls$", 200, [])])
        let client = GitHubClient(token: "t", transport: t)
        _ = try await client.listRequests("a/b")
        _ = try await client.listRequests("a/b")
        #expect(t.requests.filter { $0.url!.path == "/user" }.count == 1)
    }

    @Test func marqueurEnErreurNeBloquePasLaListe() async throws {
        let t = FakeTransport([
            ("^/user/repos$", 200, [["full_name": "a/x"], ["full_name": "a/y"]]),
            ("^/repos/a/x/contents", 403, ["message": "rate limit"]),
            ("^/repos/a/y/contents", 200, ["sha": "s"]),
        ])
        let repos = try await GitHubClient(token: "t", transport: t).listRepos()
        #expect(repos == [Repo(fullName: "a/x", active: false), Repo(fullName: "a/y", active: true)])
    }

    @Test func nombresNonEntiersIgnores() {
        let c: JSONValue = ["tri": ["seuil": 2.5], "claude": ["etapesMax": 1e20]]
        #expect(c[path: "tri", "seuil"]?.intValue == nil)
        let f = MoteursForm(c)
        #expect(f.seuil == 3)
        #expect(f.etapesMax == 15)
    }

    @Test func moteurInconnuRamene() {
        #expect(MoteursForm(["moteurParDefaut": "gpt"]).moteur == "auto")
    }

    @Test func nomDeDepotAtelierFiltre() async throws {
        let t = FakeTransport([("^/user$", 200, ["login": "moi"]), ("runs$", 200, ["workflow_runs": []]), ("dispatches$", 204, nil)])
        try await GitHubClient(token: "t", transport: t, atelierRepo: "x/../../user#").activate("moi/p")
        #expect(t.requests.last!.url!.path == "/repos/moi/maestro/actions/workflows/activer-projet.yml/dispatches")
    }

    @Test func surchargeIllisibleRendueAvecSha() async throws {
        let t = FakeTransport.always(200, ["content": Data("{ pas du json".utf8).base64EncodedString(), "sha": "s1"])
        await #expect { try await GitHubClient(token: "t", transport: t).readJSON("a/b", path: ".atelier.json") } throws: {
            ($0 as? GitHubError)?.sha == "s1"
        }
    }
}
