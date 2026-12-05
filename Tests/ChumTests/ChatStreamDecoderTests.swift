import Foundation
import ChumCore

enum ChatStreamDecoderTests {
    static func runAll(_ t: TestRunner) {
        t.run("ChatStreamDecoder.openAI") {
            var decoder = ChatStreamDecoder(provider: .openAI)
            let chunk = "data: {\"choices\":[{\"delta\":{\"content\":\"Hel\"}}]}\n\ndata: {\"choices\":[{\"delta\":{\"content\":\"lo\"}}]}\n\ndata: [DONE]\n\n"
            let deltas = decoder.append(chunk)
            t.check(deltas == ["Hel", "lo"], "two deltas, [DONE] ignored, got \(deltas)")
            t.check(decoder.finish().isEmpty, "nothing left over")
        }

        t.run("ChatStreamDecoder.fragmentedChunks") {
            // The same payload split byte-by-byte: no delta may be lost or
            // duplicated, and no partial JSON may be parsed.
            var decoder = ChatStreamDecoder(provider: .openAI)
            let payload = "data: {\"choices\":[{\"delta\":{\"content\":\"abc\"}}]}\n"
            var deltas: [String] = []
            for character in payload {
                deltas += decoder.append(String(character))
            }
            t.check(deltas == ["abc"], "one delta after reassembly, got \(deltas)")
        }

        t.run("ChatStreamDecoder.anthropic") {
            var decoder = ChatStreamDecoder(provider: .anthropic)
            let chunk = """
            event: content_block_delta
            data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hi"}}

            event: message_stop
            data: {"type":"message_stop"}

            """
            let deltas = decoder.append(chunk)
            t.check(deltas == ["Hi"], "text_delta only, got \(deltas)")
        }

        t.run("ChatStreamDecoder.google") {
            var decoder = ChatStreamDecoder(provider: .google)
            let chunk = "data: {\"candidates\":[{\"content\":{\"parts\":[{\"text\":\"Yo\"},{\"text\":\"!\"}]}}]}\n"
            t.check(decoder.append(chunk) == ["Yo!"], "parts joined")
        }

        t.run("ChatStreamDecoder.ignoresNoise") {
            var decoder = ChatStreamDecoder(provider: .openAI)
            let chunk = """
            : keep-alive
            event: ping

            data: not json
            data:

            data: {"choices":[]}
            data: {"choices":[{"delta":{}}]}

            """
            t.check(decoder.append(chunk).isEmpty, "comments, bad JSON and empty deltas are ignored")
        }

        t.run("ChatStreamDecoder.crlfAndTrailingLine") {
            var decoder = ChatStreamDecoder(provider: .openAI)
            let crlf = "data: {\"choices\":[{\"delta\":{\"content\":\"A\"}}]}\r\n"
            t.check(decoder.append(crlf) == ["A"], "CRLF lines parse")
            // A final line without a newline is flushed by `finish()`.
            let tail = "data: {\"choices\":[{\"delta\":{\"content\":\"B\"}}]}"
            t.check(decoder.append(tail).isEmpty, "incomplete line held back")
            t.check(decoder.finish() == ["B"], "finish flushes the tail")
            t.check(decoder.finish().isEmpty, "finish is idempotent")
        }

        t.run("ChatStreamDecoder.providerSettingMapping") {
            t.check(ChatStreamDecoder.Provider(providerSetting: "mistral") == .openAI, "mistral is OpenAI-compatible")
            t.check(ChatStreamDecoder.Provider(providerSetting: "openrouter") == .openAI, "openrouter is OpenAI-compatible")
            t.check(ChatStreamDecoder.Provider(providerSetting: "anthropic") == .anthropic, "anthropic")
            t.check(ChatStreamDecoder.Provider(providerSetting: "google") == .google, "google")
            t.check(ChatStreamDecoder.Provider(providerSetting: "nope") == nil, "unknown provider")
        }
    }
}
