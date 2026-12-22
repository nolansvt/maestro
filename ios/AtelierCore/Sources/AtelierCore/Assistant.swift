import Foundation

public struct IssueDraft: Equatable, Sendable {
    public var title: String
    public var body: String
    public init(title: String, body: String) { self.title = title; self.body = body }
}

public struct ChatMessage: Equatable, Sendable, Identifiable {
    public enum Role: String, Sendable { case user, assistant }
    public let id = UUID()
    public let role: Role
    public let text: String
    public init(role: Role, text: String) { self.role = role; self.text = text }
    public static func == (a: Self, b: Self) -> Bool { a.role == b.role && a.text == b.text }
}

public enum AssistantStep: Equatable, Sendable {
    case question(String)
    case issue(IssueDraft)
}

public struct AssistantError: LocalizedError, Sendable {
    public enum Kind: Sendable { case quota, cle, reseau }
    public let kind: Kind
    public let message: String
    public var errorDescription: String? { message }

    static let inattendue = AssistantError(kind: .reseau, message: "Réponse inattendue de l'assistant. Réessaie, ou rédige sans assistant.")
}

/// Assistant de rédaction : transforme une demande libre en issue claire, avec Gemini (clé gratuite).
public struct Assistant: Sendable {
    public static let defaultModel = "gemini-flash-latest"

    let apiKey: String
    let model: String
    let transport: HTTPTransport

    public init(apiKey: String, model: String = Assistant.defaultModel, transport: HTTPTransport = URLSession.shared) {
        self.apiKey = apiKey
        self.model = model.isEmpty ? Assistant.defaultModel : model
        self.transport = transport
    }

    private static let consignes = """
    Tu aides à rédiger une demande de travail pour un agent de code (Claude Code ou Antigravity) sur un dépôt GitHub.
    Écris en français. L'issue doit être concise et actionnable :
    - un titre court à l'impératif (moins de 70 caractères) ;
    - un corps en Markdown avec trois sections : « Contexte », « Attendu », « Critères de fin » (liste à puces).
    N'invente pas de détails techniques que l'utilisateur n'a pas donnés ; reste fidèle à sa demande.
    """

    private func call(_ prompt: String) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "contents": [["role": "user", "parts": [["text": prompt]]]],
            "generationConfig": ["responseMimeType": "application/json", "temperature": 0.3],
        ])
        let data: Data, response: HTTPURLResponse
        do { (data, response) = try await transport.send(req) } catch {
            throw AssistantError(kind: .reseau, message: "Assistant injoignable : vérifie la connexion réseau.")
        }
        switch response.statusCode {
        case 200..<300: break
        case 429: throw AssistantError(kind: .quota, message: "Quota gratuit de Gemini épuisé pour l'instant. Réessaie plus tard, ou rédige sans assistant.")
        case 404: throw AssistantError(kind: .cle, message: "Modèle « \(model) » inconnu de Gemini : change-le dans Réglages.")
        case 400, 401, 403: throw AssistantError(kind: .cle, message: "Clé Gemini refusée : vérifie-la dans Réglages.")
        default: throw AssistantError(kind: .reseau, message: "Assistant indisponible (Gemini \(response.statusCode)). Réessaie, ou rédige sans assistant.")
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let parts = (candidates.first?["content"] as? [String: Any])?["parts"] as? [[String: Any]],
              let text = Optional(parts.compactMap { $0["text"] as? String }.joined()),
              let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
        else { throw AssistantError.inattendue }
        return object
    }

    private func draft(_ r: [String: Any]) throws -> IssueDraft {
        guard let title = (r["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else {
            throw AssistantError.inattendue
        }
        return IssueDraft(title: title, body: ((r["body"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Mode « Reformuler » : une proposition d'issue à valider.
    public func reformulate(_ text: String) async throws -> IssueDraft {
        try draft(try await call("""
        \(Self.consignes)

        Reformule cette demande en issue. Réponds uniquement en JSON : {"title": "...", "body": "..."}.

        Demande :
        \(text)
        """))
    }

    /// Mode « Poser des questions » : une question à la fois, puis l'issue.
    public func nextStep(_ history: [ChatMessage], maxQuestions: Int) async throws -> AssistantStep {
        let asked = history.filter { $0.role == .assistant }.count
        let limitReached = asked >= maxQuestions
        let transcript = history.map { "\($0.role == .user ? "Utilisateur" : "Assistant") : \($0.text)" }.joined(separator: "\n")
        let regle = limitReached
            ? "Tu as déjà posé \(asked) question(s) : n'en pose plus. Rédige l'issue maintenant avec ce que tu sais."
            : "Si une information indispensable manque, pose UNE question courte (il t'en reste \(maxQuestions - asked)). Sinon, rédige l'issue."
        let r = try await call("""
        \(Self.consignes)

        \(regle)
        Réponds uniquement en JSON, soit {"type": "question", "question": "..."}, soit {"type": "issue", "title": "...", "body": "..."}.

        Conversation :
        \(transcript)
        """)
        if r["type"] as? String == "question" {
            if !limitReached, let q = (r["question"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty {
                return .question(q)
            }
            // Limite atteinte mais l'assistant insiste : l'issue est tirée de la conversation.
            let first = history.first { $0.role == .user }?.text ?? "Demande"
            return .issue(IssueDraft(title: String(first.split(separator: "\n").first ?? "Demande").prefix(70).description, body: transcript))
        }
        return .issue(try draft(r))
    }

    /// Reformule si l'assistant répond à temps ; sinon garde le texte tel quel (Siri n'attend pas longtemps).
    public func quickDraft(_ text: String, within limit: Duration) async -> IssueDraft {
        guard !apiKey.isEmpty else { return draftWithoutAssistant(text) }
        return await withTaskGroup(of: IssueDraft?.self) { group in
            group.addTask { try? await reformulate(text) }
            group.addTask { try? await Task.sleep(for: limit); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first ?? draftWithoutAssistant(text)
        }
    }

    /// Vérifie que la clé Gemini et le modèle répondent correctement.
    public func testConnection() async throws {
        var req = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model)")!)
        req.httpMethod = "GET"
        req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        let response: HTTPURLResponse
        do { (_, response) = try await transport.send(req) } catch {
            throw AssistantError(kind: .reseau, message: "Gemini injoignable : vérifie la connexion réseau.")
        }
        switch response.statusCode {
        case 200..<300: return
        case 429: throw AssistantError(kind: .quota, message: "Quota Gemini temporairement épuisé.")
        case 404: throw AssistantError(kind: .cle, message: "Modèle « \(model) » introuvable sur Gemini.")
        case 400, 401, 403: throw AssistantError(kind: .cle, message: "Clé Gemini refusée.")
        default: throw AssistantError(kind: .reseau, message: "Erreur Gemini (\(response.statusCode)).")
        }
    }
}

/// Issue tirée du texte brut : première ligne en titre, coupée au dernier mot entier.
public func draftWithoutAssistant(_ text: String) -> IssueDraft {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let lines = trimmed.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
    let first = String(lines.first ?? "")
    guard first.count > 70 else {
        return IssueDraft(title: first, body: lines.count > 1 ? String(lines[1]).trimmingCharacters(in: .whitespacesAndNewlines) : "")
    }
    var cut = String(first.prefix(70))
    if let space = cut.lastIndex(of: " ") { cut = String(cut[..<space]) }
    return IssueDraft(title: cut + "…", body: trimmed)
}
