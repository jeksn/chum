import Foundation
import ChumCore

/// Sends chat discussions to the configured BYOK provider and streams the
/// reply. Three request shapes cover the five providers: OpenAI-compatible
/// (OpenAI, Mistral, OpenRouter), Anthropic, and Google. `ChatStreamDecoder`
/// (Core) owns the SSE framing, per provider.
enum ChatService {
    enum Provider: String {
        case openai
        case anthropic
        case google
        case mistral
        case openrouter
    }

    /// Sensible defaults per provider; the Settings model field overrides.
    /// Model names age fast — the field is free text on purpose.
    static func defaultModel(for provider: String) -> String {
        switch provider {
        case "anthropic": return "claude-sonnet-4-20250514"
        case "google": return "gemini-2.5-flash"
        case "mistral": return "mistral-large-latest"
        case "openrouter": return "openrouter/auto"
        default: return "gpt-4o-mini"
        }
    }

    static var model: String {
        let stored = UserDefaults.standard.string(forKey: AppSettings.aiModelKey) ?? ""
        return stored.isEmpty ? defaultModel(for: AppSettings.aiProvider) : stored
    }

    /// Curated model ids per provider for the composer's picker. The Settings
    /// field stays free text (model names age fast); this is the fast path.
    static func models(for provider: String) -> [String] {
        switch provider {
        case "anthropic":
            return ["claude-sonnet-4-20250514", "claude-opus-4-1-20250805", "claude-3-5-haiku-20241022"]
        case "google":
            return ["gemini-2.5-flash", "gemini-2.5-pro", "gemini-2.0-flash"]
        case "mistral":
            return ["mistral-large-latest", "mistral-small-latest", "open-mistral-nemo"]
        case "openrouter":
            return ["openrouter/auto", "anthropic/claude-sonnet-4", "openai/gpt-4o-mini"]
        default:
            return ["gpt-4o-mini", "gpt-4o", "o4-mini"]
        }
    }

    /// The model that will answer: the stored override, else the provider
    /// default. Shown in the composer chip and in Settings.
    static var displayModel: String { model }

    /// Streams the assistant reply as text deltas. Finishing is the caller's
    /// job (sum them, or drop the message when nothing arrived); cancellation
    /// propagates to the URLSession task through `onTermination`.
    static func stream(messages: [ChatMessage]) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    guard let key = APIKeyStore.read(), !key.isEmpty else {
                        throw chatError("No API key — add it in Settings → AI Chat")
                    }
                    let provider = AppSettings.aiProvider
                    guard let decoderProvider = ChatStreamDecoder.Provider(providerSetting: provider) else {
                        throw chatError("Unknown provider \(provider)")
                    }
                    let request = try buildRequest(
                        provider: provider,
                        apiKey: key,
                        messages: messages,
                        stream: true
                    )
                    let (bytes, response) = try await session().bytes(for: request)
                    guard let http = response as? HTTPURLResponse else {
                        throw chatError("Invalid response")
                    }
                    guard (200..<300).contains(http.statusCode) else {
                        var body = Data()
                        for try await byte in bytes {
                            body.append(byte)
                            if body.count > 4096 { break }
                        }
                        throw chatError("Provider returned \(http.statusCode): \(Self.errorBody(body))")
                    }
                    var decoder = ChatStreamDecoder(provider: decoderProvider)
                    for try await line in bytes.lines {
                        try Task.checkCancellation()
                        for delta in decoder.append(line + "\n") {
                            continuation.yield(delta)
                        }
                    }
                    for delta in decoder.finish() {
                        continuation.yield(delta)
                    }
                    continuation.finish()
                } catch {
                    // A user stop (or a switch away) must not read as a
                    // network failure in the chat.
                    if Task.isCancelled || (error as? URLError)?.code == .cancelled {
                        continuation.finish(throwing: CancellationError())
                    } else {
                        continuation.finish(throwing: error)
                    }
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Ephemeral session per call: no cookies, no cache, and the timeouts are
    /// ours, not the shared session's.
    private static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 300
        return URLSession(configuration: configuration)
    }

    // MARK: - Request building

    private static func buildRequest(
        provider: String,
        apiKey: String,
        messages: [ChatMessage],
        stream: Bool = false
    ) throws -> URLRequest {
        switch provider {
        case "anthropic":
            return try request(
                url: "https://api.anthropic.com/v1/messages",
                headers: [
                    "x-api-key": apiKey,
                    "anthropic-version": "2023-06-01",
                ],
                body: AnthropicBody(model: model, messages: messages.map(AnthropicMessage.init), stream: stream),
                stream: stream
            )
        case "google":
            let method = stream ? "streamGenerateContent" : "generateContent"
            let query = stream ? "?alt=sse" : ""
            return try request(
                url: "https://generativelanguage.googleapis.com/v1beta/models/\(model):\(method)\(query)",
                headers: ["x-goog-api-key": apiKey],
                body: GoogleBody(contents: messages.map(GoogleContent.init)),
                stream: stream
            )
        default:
            let base: String
            switch provider {
            case "mistral": base = "https://api.mistral.ai/v1"
            case "openrouter": base = "https://openrouter.ai/api/v1"
            default: base = "https://api.openai.com/v1"
            }
            return try request(
                url: "\(base)/chat/completions",
                headers: ["Authorization": "Bearer \(apiKey)"],
                body: OpenAIBody(model: model, messages: messages.map(OpenAIMessage.init), stream: stream),
                stream: stream
            )
        }
    }

    private static func request<T: Encodable>(
        url: String,
        headers: [String: String],
        body: T,
        stream: Bool = false
    ) throws -> URLRequest {
        guard let url = URL(string: url) else {
            throw chatError("Invalid provider URL")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if stream {
            request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        }
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        request.httpBody = try JSONEncoder().encode(body)
        return request
    }

    // MARK: - Wire types

    private struct OpenAIMessage: Encodable {
        let role: String
        let content: String
        init(_ message: ChatMessage) {
            role = message.role.rawValue
            content = message.text
        }
    }

    private struct OpenAIBody: Encodable {
        let model: String
        let messages: [OpenAIMessage]
        let stream: Bool
    }

    private struct AnthropicMessage: Encodable {
        let role: String
        let content: String
        init(_ message: ChatMessage) {
            role = message.role.rawValue
            content = message.text
        }
    }

    private struct AnthropicBody: Encodable {
        let model: String
        let max_tokens: Int
        let messages: [AnthropicMessage]
        let stream: Bool
        init(model: String, messages: [AnthropicMessage], stream: Bool) {
            self.model = model
            // Streaming made long answers common (explain/diff prompts); 1024
            // truncated them mid-sentence.
            self.max_tokens = 2048
            self.messages = messages
            self.stream = stream
        }
    }

    private struct GooglePart: Encodable {
        let text: String
    }

    private struct GoogleContent: Encodable {
        let role: String
        let parts: [GooglePart]
        init(_ message: ChatMessage) {
            role = message.role == .assistant ? "model" : "user"
            parts = [GooglePart(text: message.text)]
        }
    }

    private struct GoogleBody: Encodable {
        let contents: [GoogleContent]
    }

    // MARK: - Errors

    private struct ChatError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private static func chatError(_ message: String) -> ChatError {
        ChatError(message: message)
    }

    private static func errorBody(_ data: Data) -> String {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let message = json["error"] as? [String: Any],
              let text = message["message"] as? String else { return "no details" }
        return String(text.prefix(200))
    }
}
