import Foundation
import Testing
@testable import AtelierCore

private func assistant(_ t: HTTPTransport) -> Assistant { Assistant(apiKey: "k", model: "gemini-test", transport: t) }

@Suite("Assistant Gemini")
struct AssistantTests {
    @Test func reformule() async throws {
        #expect(try await assistant(FakeGemini(["title": "T", "body": "B"])).reformulate("change le bouton") == IssueDraft(title: "T", body: "B"))
    }

    @Test func question() async throws {
        let step = try await assistant(FakeGemini(["type": "question", "question": "Q ?"])).nextStep([.init(role: .user, text: "un site")], maxQuestions: 3)
        #expect(step == .question("Q ?"))
    }

    @Test func limiteDeQuestions() async throws {
        let f = FakeGemini(["type": "issue", "title": "T", "body": "B"])
        let h: [ChatMessage] = [.init(role: .user, text: "x")] + Array(repeating: .init(role: .assistant, text: "Q ?"), count: 3)
        _ = try await assistant(f).nextStep(h, maxQuestions: 3)
        #expect(f.lastPrompt.contains("n'en pose plus"))
    }

    @Test func questionApresLimite() async throws {
        let h: [ChatMessage] = [.init(role: .user, text: "Un site vitrine")] + Array(repeating: .init(role: .assistant, text: "Q ?"), count: 3)
        let step = try await assistant(FakeGemini(["type": "question", "question": "Encore ?"])).nextStep(h, maxQuestions: 3)
        guard case let .issue(draft) = step else { Issue.record("issue attendue"); return }
        #expect(draft.title.contains("Un site vitrine"))
    }

    @Test(arguments: [(429, AssistantError.Kind.quota), (400, .cle), (403, .cle), (404, .cle), (500, .reseau)])
    func erreurs(status: Int, kind: AssistantError.Kind) async {
        await #expect { try await assistant(FakeTransport.always(status)).reformulate("x") } throws: { ($0 as? AssistantError)?.kind == kind }
    }

    @Test func appel() async throws {
        let f = FakeGemini(["title": "T", "body": "B"])
        _ = try await assistant(f).reformulate("x")
        #expect(f.lastRequest?.url?.absoluteString == "https://generativelanguage.googleapis.com/v1beta/models/gemini-test:generateContent")
        #expect(f.lastRequest?.value(forHTTPHeaderField: "x-goog-api-key") == "k")
    }

    @Test func reponseIllisible() async {
        let t = FakeTransport.always(200, ["candidates": [["content": ["parts": [["text": "pas du json"]]]]]])
        await #expect { try await assistant(t).reformulate("x") } throws: { ($0 as? AssistantError)?.localizedDescription.contains("inattendue") == true }
    }

    @Test func reseau() async {
        await #expect { try await assistant(FakeTransport(error: URLError(.timedOut))).reformulate("x") } throws: { ($0 as? AssistantError)?.kind == .reseau }
    }
}
