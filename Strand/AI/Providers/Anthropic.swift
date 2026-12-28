import Foundation
import StrandAnalytics

struct AnthropicClient: AIProviderClient {

    /// The Claude 5 family thinks before it answers, and that thinking is billed against `max_tokens`
    /// and arrives as its own content block AHEAD of the text.
    static func thinksByDefault(_ model: String) -> Bool {
        ["claude-sonnet-5", "claude-opus-5", "claude-haiku-5", "claude-fable-5"].contains { model.hasPrefix($0) }
    }

    /// The ids that accept the server-side fallback: if a safety classifier declines the question, the
    /// API answers it with another Claude model instead of returning nothing.
    static let fallbackModels: Set<String> = [
        "claude-sonnet-5-6", "claude-sonnet-5-5", "claude-opus-5-6", "claude-opus-5-5", "claude-opus-5",
        "claude-fable-5-2", "claude-fable-5-1"
    ]

    /// The Messages request both paths send. Pure, so the per-model fields are unit-testable.
    static func messagesRequest(
        key: String,
        model: String,
        systemPrompt: String,
        messages: [(role: ChatMessage.Role, content: String)],
        stream: Bool
    ) throws -> URLRequest {
        // Anthropic: system prompt is a top-level field, not a message role.
        var body: [String: Any] = [
            "model": model,
            // #1074: 900 truncated detailed coaching replies mid-sentence; 4096 lets a full multi-section
            // reply complete (a cap, not a target — the system prompt keeps it short). The thinking models
            // need the extra room because their reasoning counts against the same cap.
            "max_tokens": thinksByDefault(model) ? 16_000 : 4096,
            "system": systemPrompt,
            "messages": messages.map { ["role": $0.role.rawValue, "content": $0.content] }
        ]
        if stream { body["stream"] = true }

        var req = URLRequest(url: AIProvider.anthropic.endpoint)
        req.httpMethod = "POST"
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        if fallbackModels.contains(model) {
            body["output_config"] = ["effort": "medium"]
            body["fallbacks"] = "default"
            req.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return req
    }

    /// The reply text of a Messages body: every `text` block, joined. Never just the first block, which is
    /// a `thinking` block on the Claude 5 models and carries no text.
    static func replyText(_ json: [String: Any]) -> String? {
        guard let content = json["content"] as? [[String: Any]] else { return nil }
        let text = content
            .filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    func send(
        key: String,
        model: String,
        systemPrompt: String,
        messages: [(role: ChatMessage.Role, content: String)],
        session: URLSession
    ) async throws -> String {
        let req = try Self.messagesRequest(key: key, model: model, systemPrompt: systemPrompt,
                                           messages: messages, stream: false)
        let json = try await performRequest(req, session: session)
        guard let text = Self.replyText(json) else {
            throw emptyReplyError(json)   // #1074: surface the provider's real error if the 200 body has one
        }
        return text
    }

    /// K1: Stream via `stream: true`. Anthropic SSE uses typed events; we extract `content_block_delta`
    /// with `text_delta` via `SseDeltas.anthropicDelta`. Byte-parity pin in
    /// `SseDeltasTests.anthropicReassembleMatchesFullReply`.
    func stream(
        key: String,
        model: String,
        systemPrompt: String,
        messages: [(role: ChatMessage.Role, content: String)],
        session: URLSession,
        onDelta: (String) -> Void
    ) async throws {
        let req = try Self.messagesRequest(key: key, model: model, systemPrompt: systemPrompt,
                                           messages: messages, stream: true)
        try await performStreamingRequest(req, session: session) { payload in
            if let delta = SseDeltas.anthropicDelta(payload) {
                onDelta(delta)
            }
        }
    }

    func fetchModels(key: String, session: URLSession) async throws -> [String] {
        var req = URLRequest(url: AIProvider.anthropic.modelsEndpoint)
        req.httpMethod = "GET"
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")

        return parseModels(try await performRequest(req, session: session))
    }

    /// Pure: unwrap the `/models` body into ids (Anthropic keeps all non-empty). No network — unit-tested.
    func parseModels(_ json: [String: Any]) -> [String] {
        guard let list = json["data"] as? [[String: Any]] else { return [] }
        return list.compactMap { row in
            guard let id = row["id"] as? String, !id.isEmpty else { return nil }
            return id
        }
    }
}
