import Foundation
@testable import AtelierCore

/// Faux transport : répond selon le chemin, garde les requêtes.
final class FakeTransport: HTTPTransport, @unchecked Sendable {
    typealias Route = (pattern: String, status: Int, body: Any?)
    private let routes: [Route]
    private let error: Error?
    private let lock = NSLock()
    private(set) var requests: [URLRequest] = []

    init(_ routes: [Route] = [], error: Error? = nil) {
        self.routes = routes
        self.error = error
    }

    /// Même réponse pour tout.
    static func always(_ status: Int, _ body: Any? = [String: Any]()) -> FakeTransport {
        FakeTransport([(".*", status, body)])
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.withLock { requests.append(request) }
        if let error { throw error }
        let path = request.url!.path
        let route = routes.first { path.range(of: $0.pattern, options: .regularExpression) != nil }
        let status = route?.status ?? 404
        let body: Any? = route == nil ? ["message": "Not Found"] : route!.body
        // Un texte est rendu tel quel, comme un journal d'exécution.
        let data = (body as? String).map { Data($0.utf8) } ?? body.map { try! JSONSerialization.data(withJSONObject: $0, options: [.fragmentsAllowed]) } ?? Data()
        return (data, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }

    func jsonBody(_ index: Int = 0) -> [String: Any] {
        guard requests.indices.contains(index), let data = requests[index].httpBody else { return [:] }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }
}

/// Faux Gemini : renvoie `object` en JSON et garde le dernier prompt.
final class FakeGemini: HTTPTransport, @unchecked Sendable {
    let object: Any
    private(set) var lastRequest: URLRequest?
    var lastPrompt: String {
        guard let data = lastRequest?.httpBody,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let contents = json["contents"] as? [[String: Any]] else { return "" }
        return contents.compactMap { ($0["parts"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined() }.joined(separator: "\n")
    }

    init(_ object: Any) { self.object = object }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lastRequest = request
        let text = String(data: try JSONSerialization.data(withJSONObject: object), encoding: .utf8)!
        let body: [String: Any] = ["candidates": [["content": ["parts": [["text": text]]]]]]
        return (try JSONSerialization.data(withJSONObject: body), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}
