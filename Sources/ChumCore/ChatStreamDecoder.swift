import Foundation

/// Incremental decoder for the three streaming shapes Chum talks to.
///
/// Server-sent events arrive as `data: {json}` lines (Anthropic also sends
/// `event:` lines, which are ignored). Chunks can split anywhere — mid-line,
/// mid-JSON — so the decoder keeps a line buffer and only parses complete
/// lines. Pure and Foundation-only, so the harness can test the fragmentation.
public struct ChatStreamDecoder: Sendable {
    public enum Provider: String, Sendable {
        /// OpenAI-compatible: OpenAI, Mistral, OpenRouter.
        case openAI
        /// Anthropic `/v1/messages` (content_block_delta events).
        case anthropic
        /// Google `:streamGenerateContent?alt=sse`.
        case google

        /// Maps the app's provider setting to a wire shape.
        public init?(providerSetting: String) {
            switch providerSetting {
            case "anthropic": self = .anthropic
            case "google": self = .google
            case "openai", "mistral", "openrouter": self = .openAI
            default: return nil
            }
        }
    }

    private let provider: Provider
    private var lineBuffer = ""

    public init(provider: Provider) {
        self.provider = provider
    }

    /// Feeds a chunk (any split point) and returns the text deltas it completed.
    public mutating func append(_ chunk: String) -> [String] {
        lineBuffer += chunk
        var deltas: [String] = []
        // Swift treats "\r\n" as ONE grapheme, so `firstIndex(of: "\n")` never
        // matches inside a CRLF break — match the three line endings as
        // characters instead.
        while let newline = lineBuffer.firstIndex(where: { $0 == "\n" || $0 == "\r" || $0 == "\r\n" }) {
            let line = String(lineBuffer[..<newline])
            lineBuffer = String(lineBuffer[lineBuffer.index(after: newline)...])
            if let delta = Self.delta(fromLine: line, provider: provider) {
                deltas.append(delta)
            }
        }
        return deltas
    }

    /// Flushes a final line that arrived without a trailing newline (some
    /// proxies drop it), plus any leftover text from an aborted stream.
    public mutating func finish() -> [String] {
        guard !lineBuffer.isEmpty else { return [] }
        let line = lineBuffer
        lineBuffer = ""
        return Self.delta(fromLine: line, provider: provider).map { [$0] } ?? []
    }

    private static func delta(fromLine rawLine: String, provider: Provider) -> String? {
        // Trailing `\r` from CRLF, and stray whitespace.
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.hasPrefix("data:") else { return nil }
        var payload = line.dropFirst("data:".count)
        if payload.hasPrefix(" ") { payload = payload.dropFirst() }
        guard !payload.isEmpty, payload != "[DONE]" else { return nil }
        guard let json = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any] else {
            return nil
        }

        switch provider {
        case .openAI:
            guard let choices = json["choices"] as? [[String: Any]] else { return nil }
            if let delta = choices.first?["delta"] as? [String: Any],
               let text = delta["content"] as? String {
                return text
            }
            // Some compatible servers put the token in `text` instead.
            return choices.first?["text"] as? String

        case .anthropic:
            guard json["type"] as? String == "content_block_delta",
                  let delta = json["delta"] as? [String: Any],
                  let text = delta["text"] as? String else { return nil }
            return text

        case .google:
            guard let candidates = json["candidates"] as? [[String: Any]],
                  let content = candidates.first?["content"] as? [String: Any],
                  let parts = content["parts"] as? [[String: Any]] else { return nil }
            let text = parts.compactMap { $0["text"] as? String }.joined()
            return text.isEmpty ? nil : text
        }
    }
}
