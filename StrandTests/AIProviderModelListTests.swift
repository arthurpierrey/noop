import XCTest
@testable import Strand

/// Pins each provider client's pure model-list parser. Each provider returns a differently-shaped
/// "list models" body; the parser unwraps the right envelope, strips Gemini's "models/" id prefix,
/// and applies the per-provider relevance filter (chat-capable gemini-* only). Pure logic — no
/// network — so the wire-shape contracts stay covered without hitting a live API.
final class AIProviderModelListTests: XCTestCase {

    // MARK: - Gemini

    func testGeminiStripsModelsPrefixAndKeepsChatModels() {
        // Real shape: {"models":[{"name":"models/gemini-..."}]}. Non-chat ids (embeddings, AQA)
        // and non-gemini ids must be filtered out; the "models/" prefix must be stripped.
        let body: [String: Any] = [
            "models": [
                ["name": "models/gemini-2.5-pro"],
                ["name": "models/gemini-2.5-flash"],
                ["name": "models/gemini-embedding-001"],   // embeddings — drop
                ["name": "models/aqa"],                     // AQA — drop
                ["name": "models/text-embedding-004"],      // not gemini-* — drop
                ["name": "models/imagen-3.0-generate-002"]  // not gemini-* — drop
            ]
        ]
        let ids = GeminiClient().parseModels(body)
        XCTAssertEqual(ids, ["gemini-2.5-pro", "gemini-2.5-flash"])
    }

    func testGeminiToleratesNameWithoutModelsPrefix() {
        // Defensive: an id that already lacks the "models/" prefix is still accepted as-is.
        let body: [String: Any] = ["models": [["name": "gemini-2.0-flash"]]]
        XCTAssertEqual(GeminiClient().parseModels(body), ["gemini-2.0-flash"])
    }

    func testGeminiDropsEmptyAndMalformedRows() {
        let body: [String: Any] = [
            "models": [
                ["name": ""],                 // empty — drop
                ["id": "gemini-2.5-flash"],   // wrong key for gemini — drop
                ["name": "models/gemini-2.5-flash-lite"]
            ]
        ]
        XCTAssertEqual(GeminiClient().parseModels(body), ["gemini-2.5-flash-lite"])
    }

    func testGeminiWrongEnvelopeKeyYieldsEmpty() {
        // Gemini reads "models", not "data" — an OpenAI-shaped body must parse to nothing.
        let body: [String: Any] = ["data": [["id": "gemini-2.5-flash"]]]
        XCTAssertTrue(GeminiClient().parseModels(body).isEmpty)
    }

    // MARK: - existing providers unchanged

    func testOpenAIFiltersToGptAndOFamilies() {
        let body: [String: Any] = [
            "data": [
                ["id": "gpt-4o"],
                ["id": "o3-mini"],
                ["id": "text-embedding-3-large"], // not gpt/o — drop
                ["id": ""]                         // empty — drop
            ]
        ]
        XCTAssertEqual(OpenAIClient().parseModels(body), ["gpt-4o", "o3-mini"])
    }

    func testAnthropicKeepsAllNonEmptyIds() {
        let body: [String: Any] = [
            "data": [
                ["id": "claude-sonnet-4-6"],
                ["id": "claude-opus-4-8"],
                ["id": ""] // empty — drop
            ]
        ]
        XCTAssertEqual(AnthropicClient().parseModels(body), ["claude-sonnet-4-6", "claude-opus-4-8"])
    }

    // MARK: - Anthropic request and reply shape

    private func anthropicBody(model: String, stream: Bool = false) throws -> (URLRequest, [String: Any]) {
        let req = try AnthropicClient.messagesRequest(key: "k", model: model, systemPrompt: "s",
                                                      messages: [(.user, "hi")], stream: stream)
        let data = try XCTUnwrap(req.httpBody)
        return (req, try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any]))
    }

    func testAnthropicDefaultModelIsOfferedAndLeavesRoomForThinking() throws {
        let model = AIProvider.anthropic.defaultModel
        XCTAssertEqual(model, "claude-sonnet-5-6")
        XCTAssertTrue(AIProvider.anthropic.modelOptions.contains(model))
        let (req, body) = try anthropicBody(model: model, stream: true)
        XCTAssertEqual(body["max_tokens"] as? Int, 16_000)
        XCTAssertEqual((body["output_config"] as? [String: String])?["effort"], "medium")
        XCTAssertEqual(body["fallbacks"] as? String, "default")
        XCTAssertEqual(body["stream"] as? Bool, true)
        XCTAssertNotNil(req.value(forHTTPHeaderField: "anthropic-beta"))
    }

    /// Haiku 4.5 rejects `effort`, so an older id must go out without the newer fields.
    func testAnthropicOlderModelsKeepThePlainRequest() throws {
        let (req, body) = try anthropicBody(model: "claude-haiku-4-5-20251001")
        XCTAssertEqual(body["max_tokens"] as? Int, 4096)
        XCTAssertNil(body["output_config"])
        XCTAssertNil(body["fallbacks"])
        XCTAssertNil(body["stream"])
        XCTAssertNil(req.value(forHTTPHeaderField: "anthropic-beta"))
    }

    func testAnthropicReplySkipsTheThinkingBlock() {
        let body: [String: Any] = ["content": [
            ["type": "thinking", "thinking": "", "signature": "x"],
            ["type": "text", "text": "Easy day. "],
            ["type": "text", "text": "Walk."]
        ]]
        XCTAssertEqual(AnthropicClient.replyText(body), "Easy day. Walk.")
        XCTAssertNil(AnthropicClient.replyText(["content": [["type": "thinking", "thinking": ""]]]))
        XCTAssertNil(AnthropicClient.replyText(["content": [[String: Any]](), "stop_reason": "refusal"]))
    }

    // MARK: - Custom (OpenAI-compatible / local LLM)

    func testCustomKeepsAllNonEmptyIdsUnfiltered() {
        // A local server (Ollama / LM Studio) names models freely — none start with gpt/o, so unlike
        // OpenAI the Custom parser must keep them all (dropping only empties).
        let body: [String: Any] = [
            "data": [
                ["id": "llama3.1:8b"],
                ["id": "qwen2.5-coder"],
                ["id": "phi4"],
                ["id": ""] // empty — drop
            ]
        ]
        XCTAssertEqual(CustomClient().parseModels(body),
                       ["llama3.1:8b", "qwen2.5-coder", "phi4"])
    }

    func testCustomWrongEnvelopeKeyYieldsEmpty() {
        // Custom reads the OpenAI "data" envelope — a Gemini-shaped body parses to nothing.
        let body: [String: Any] = ["models": [["name": "models/llama3.1"]]]
        XCTAssertTrue(CustomClient().parseModels(body).isEmpty)
    }

    func testCustomKeepsGatewayCatalogModels() {
        let body: [String: Any] = [
            "service": "Gateway",
            "catalog": [
                ["tool": "OpenAI", "models": ["gpt-5", "gpt-5.5"]],
                ["tool": "Other", "models": ["claude-sonnet-4-6@default", "gpt-5"]]
            ]
        ]
        XCTAssertEqual(CustomClient().parseModels(body),
                       ["gpt-5", "gpt-5.5", "claude-sonnet-4-6@default"])
    }
}
