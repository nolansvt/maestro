import Foundation
import Testing
@testable import AtelierCore

@Suite("Amorce fenêtre 5 h")
struct AmorceConfigTests {
    @Test func calculCinqHeuresAvant() {
        let c = AmorceConfig(active: true, heurePointe: "14:00", fuseau: "Europe/Paris", jours: [1, 2, 3, 4, 5])
        #expect(c.heureAmorceFormatee == "09:00")
        #expect(c.heurePointeFormatee == "14:00")
        #expect(c.finDeuxiemeFenetreFormatee == "19:00")
        #expect(c.creneauPointeExemple == "13:30 – 14:30")
    }

    @Test func passageMinuit() {
        let c = AmorceConfig(active: true, heurePointe: "03:30", fuseau: "Europe/Paris")
        #expect(c.heureAmorceFormatee == "22:30")
        #expect(c.finDeuxiemeFenetreFormatee == "08:30")
    }

    @Test func allerRetourJSON() {
        let base: JSONValue = ["moteurParDefaut": "auto"]
        let config = AmorceConfig(active: true, heurePointe: "15:30", fuseau: "Europe/Paris", jours: [1, 3, 5])
        let written = config.apply(to: base)
        let read = AmorceConfig(from: written)
        #expect(read == config)
        #expect(written[path: "moteurParDefaut"] == "auto")
    }

    @Test func triggerAmorceDispatch() async throws {
        let t = FakeTransport([
            ("^/user$", 200, ["login": "nolan"]),
            ("actions/workflows/amorce.yml/dispatches$", 204, nil),
        ])
        try await GitHubClient(token: "t", transport: t, atelierRepo: "maestro").triggerAmorce()
        #expect(t.requests.last?.url?.path == "/repos/nolan/maestro/actions/workflows/amorce.yml/dispatches")
    }

    @Test func sealedBoxChiffreEnFormatNaCl() throws {
        let pub = Data(repeating: 7, count: 32)
        let msg = Data("sk-ant-oat-secret-123".utf8)
        let sealed = try SealedBox.seal(msg, recipientPublicKey: pub)
        // SealedBox = 32 (ephemeral pk) + 16 (Poly1305 tag) + msg.count
        #expect(sealed.count == 32 + 16 + msg.count)
        #expect(sealed != msg)
    }

    @Test func quotaEtFenetreCinqHeures() {
        let now = Date()
        let runs = [
            WorkflowRun(id: 1, name: "Atelier · Claude (#14)", status: "in_progress", conclusion: nil, headBranch: "agent/14-claude", createdAt: now.addingTimeInterval(-3600), url: nil),
            WorkflowRun(id: 2, name: "Atelier · Antigravity (#13)", status: "completed", conclusion: "success", headBranch: "agent/13-agy", createdAt: now.addingTimeInterval(-7200), url: nil),
        ]
        let win = QuotaEstimator.computeWindow(amorce: nil, runs: runs, now: now)
        #expect(win != nil)
        #expect(win!.remainingSeconds > 3.9 * 3600 && win!.remainingSeconds <= 4.0 * 3600 + 1)

        let quotas = QuotaEstimator.estimateQuotas(runs: runs, now: now)
        #expect(quotas.count == 3)
        #expect(quotas[0].runsInWindow == 1)
        #expect(quotas[0].remainingPercent == 86)
        #expect(quotas[1].runsInWindow == 1)
    }

    @Test func syncSecretEtJobsLogs() async throws {
        let pubB64 = Data(repeating: 9, count: 32).base64EncodedString()
        let t = FakeTransport([
            ("actions/secrets/public-key$", 200, ["key_id": "k1", "key": pubB64]),
            ("actions/secrets/GEMINI_API_KEY$", 204, nil),
            ("actions/runs/901/jobs$", 200, [
                "jobs": [[
                    "id": 77, "name": "agent", "status": "completed", "conclusion": "failure",
                    "steps": [["number": 1, "name": "Checkout", "status": "completed", "conclusion": "success"],
                              ["number": 2, "name": "Exécuter", "status": "completed", "conclusion": "failure"]],
                ]],
            ]),
        ])
        let client = GitHubClient(token: "t", transport: t)
        try await client.setActionSecret("a/maestro", name: "GEMINI_API_KEY", value: "AIza-test")
        #expect(t.requests[1].httpMethod == "PUT")
        let jobs = try await client.listRunJobs("a/b", runId: 901)
        #expect(jobs.count == 1)
        #expect(jobs[0].steps.count == 2)
        #expect(jobs[0].steps[1].conclusion == "failure")
    }
}
