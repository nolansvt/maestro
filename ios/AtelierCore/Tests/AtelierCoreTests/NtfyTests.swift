import Foundation
import Testing
@testable import AtelierCore

@Suite("Notifications immédiates") struct NtfyTests {
    /// Le nom du sujet est la seule protection : il doit être impossible à deviner.
    @Test func sujetsImprevisibles() {
        let sujets = Set((0..<50).map { _ in Ntfy.newTopic() })
        #expect(sujets.count == 50)
        #expect(sujets.allSatisfy { $0.wholeMatch(of: /maestro-[0-9a-f]{32}/) != nil })
    }

    @Test func essaiEnvoyeSansSujetDansLAdresse() async throws {
        let t = FakeTransport.always(200)
        try await Ntfy(transport: t).sendTest(topic: "maestro-abc")
        #expect(t.requests[0].url?.absoluteString == "https://ntfy.sh")
        #expect(t.requests[0].httpMethod == "POST")
        #expect(t.requests[0].value(forHTTPHeaderField: "Authorization") == nil)
        #expect(t.jsonBody()["topic"] as? String == "maestro-abc")
    }

    @Test func refusDuServiceSignale() async {
        await #expect(throws: GitHubError.self) { try await Ntfy(transport: FakeTransport.always(429)).sendTest(topic: "maestro-abc") }
    }

    @Test func suppressionDUnSecretDejaAbsent() async throws {
        let t = FakeTransport.always(404)
        try await GitHubClient(token: "t", transport: t).deleteActionSecret("a/b", name: "NTFY_TOPIC")
        #expect(t.requests[0].httpMethod == "DELETE")
        #expect(t.requests[0].url?.path == "/repos/a/b/actions/secrets/NTFY_TOPIC")
    }
}
