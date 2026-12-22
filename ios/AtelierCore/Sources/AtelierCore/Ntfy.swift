import Foundation

/// Notifications immédiates par ntfy.sh. Quiconque connaît le sujet peut lire et écrire : il est donc tiré au hasard.
public struct Ntfy: Sendable {
    public static let appStore = URL(string: "https://apps.apple.com/app/ntfy/id1625396347")!
    /// Secret GitHub que les workflows lisent pour prévenir le téléphone.
    public static let secretName = "NTFY_TOPIC"
    private static let server = URL(string: "https://ntfy.sh")!
    private let transport: HTTPTransport

    public init(transport: HTTPTransport = URLSession.shared) { self.transport = transport }

    public static func newTopic() -> String {
        "maestro-" + (0..<16).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max)) }.joined()
    }

    public func sendTest(topic: String) async throws {
        var request = URLRequest(url: Self.server)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "topic": topic, "title": "Maestro", "message": "Les notifications immédiates fonctionnent.", "tags": ["bell"],
        ])
        let (_, response) = try await transport.send(request)
        guard (200..<300).contains(response.statusCode) else {
            throw GitHubError(message: "ntfy n'a pas accepté le message. Réessaie dans un moment.", status: response.statusCode)
        }
    }
}
