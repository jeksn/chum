import Foundation

/// A case/spacing/cleanup transformation applied to selected text by the
/// launcher's Text Transformer tool. Pure logic — the launcher captures and
/// replaces the selection; this type only computes the result.
public enum TextTransform: String, CaseIterable, Identifiable, Sendable {
    case clearFormatting
    case uppercase
    case lowercase
    case titleCase
    case sentenceCase
    case camelCase
    case pascalCase
    case snakeCase
    case kebabCase
    case constantCase
    case toggleCase

    public var id: String { rawValue }

    /// The label shown in the transformer list, styled as its own result.
    public var name: String {
        switch self {
        case .clearFormatting: return "Clear formatting"
        case .uppercase: return "UPPERCASE"
        case .lowercase: return "lowercase"
        case .titleCase: return "Title Case"
        case .sentenceCase: return "Sentence case"
        case .camelCase: return "camelCase"
        case .pascalCase: return "PascalCase"
        case .snakeCase: return "snake_case"
        case .kebabCase: return "kebab-case"
        case .constantCase: return "CONSTANT_CASE"
        case .toggleCase: return "tOGGLE cASE"
        }
    }

    public func apply(to text: String) -> String {
        switch self {
        case .clearFormatting:
            return Self.clearFormatting(text)
        case .uppercase:
            return text.uppercased()
        case .lowercase:
            return text.lowercased()
        case .titleCase:
            return Self.titleCase(text)
        case .sentenceCase:
            return Self.sentenceCase(text)
        case .camelCase:
            return Self.joinedCase(text, capitalizeFirst: false)
        case .pascalCase:
            return Self.joinedCase(text, capitalizeFirst: true)
        case .snakeCase:
            return Self.words(text).joined(separator: "_")
        case .kebabCase:
            return Self.words(text).joined(separator: "-")
        case .constantCase:
            return Self.words(text).map { $0.uppercased() }.joined(separator: "_")
        case .toggleCase:
            return Self.toggleCase(text)
        }
    }

    /// Strips the formatting that rides along with copied text: HTML tags and
    /// entities, tabs, runs of spaces, and stacked blank lines. Line and
    /// paragraph structure survives — block-level tags become line breaks
    /// before the tags themselves are removed, so paragraphs don't collapse
    /// onto one line. This is the default set of a "clear formatting" cleaner
    /// (convertcase.net's Remove Text Formatting) without its opt-in extras
    /// (joining all lines, stripping emoji/accents/punctuation).
    static func clearFormatting(_ text: String) -> String {
        // Normalize line endings first: Swift treats "\r\n" as ONE grapheme
        // cluster, so a CRLF line break survives a split on "\n".
        let decoded = decodingHTMLEntities(strippingHTMLTags(text))
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = decoded
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        // Collapse runs of blank lines to one: paragraph breaks survive,
        // stacked blank lines don't.
        var collapsed: [String] = []
        for line in lines where !(line.isEmpty && collapsed.last?.isEmpty == true) {
            collapsed.append(line)
        }
        return collapsed.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Removes `<...>` tags, turning block-level ones into line breaks first.
    /// A `<` that isn't a tag (`5 < 6`) is left as literal text.
    static func strippingHTMLTags(_ text: String) -> String {
        var result = ""
        var index = text.startIndex
        while let open = text[index...].firstIndex(of: "<") {
            result += text[index..<open]
            guard let close = text[open...].firstIndex(of: ">"),
                  let name = tagName(text[text.index(after: open)..<close]) else {
                result += "<"
                index = text.index(after: open)
                continue
            }
            if blockTags.contains(name) { result += "\n" }
            index = text.index(after: close)
        }
        result += text[index...]
        return result
    }

    /// The bare name of an HTML tag (`<p class="x">` → `p`, `</div>` → `div`),
    /// or nil when the `<...>` is literal prose rather than a tag.
    private static func tagName(_ content: Substring) -> String? {
        var name = content.trimmingCharacters(in: .whitespaces)
        if name.hasPrefix("/") { name.removeFirst() }
        let bare = name.prefix { !$0.isWhitespace && $0 != "/" }
        guard let first = bare.first, first.isASCII, first.isLetter else { return nil }
        guard bare.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else { return nil }
        return bare.lowercased()
    }

    /// Tags that imply a line break once the markup is gone.
    private static let blockTags: Set<String> = [
        "br", "p", "div", "li", "tr", "h1", "h2", "h3", "h4", "h5", "h6",
        "blockquote", "ul", "ol", "table", "section", "article", "header",
        "footer", "pre", "hr",
    ]

    /// The named entities that show up in copied web text. `&amp;` is last so
    /// `&amp;lt;` decodes to `&lt;` rather than `<`.
    private static let namedEntities: [(String, String)] = [
        ("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""),
        ("&apos;", "'"), ("&mdash;", "\u{2014}"), ("&ndash;", "\u{2013}"),
        ("&hellip;", "\u{2026}"), ("&lsquo;", "\u{2018}"), ("&rsquo;", "\u{2019}"),
        ("&ldquo;", "\u{201C}"), ("&rdquo;", "\u{201D}"), ("&copy;", "\u{00A9}"),
        ("&reg;", "\u{00AE}"), ("&trade;", "\u{2122}"), ("&deg;", "\u{00B0}"),
        ("&middot;", "\u{00B7}"), ("&bull;", "\u{2022}"), ("&amp;", "&"),
    ]

    /// Decodes the named entities above plus numeric `&#8212;` / `&#x2014;`.
    static func decodingHTMLEntities(_ text: String) -> String {
        var result = text
        for (entity, replacement) in namedEntities {
            result = result.replacingOccurrences(of: entity, with: replacement)
        }
        return replacingNumericEntities(result)
    }

    private static func replacingNumericEntities(_ text: String) -> String {
        var result = ""
        var index = text.startIndex
        while let amp = text[index...].range(of: "&#")?.lowerBound {
            result += text[index..<amp]
            let bodyStart = text.index(amp, offsetBy: 2)
            guard let semi = text[bodyStart...].firstIndex(of: ";"),
                  let scalar = numericScalar(text[bodyStart..<semi]) else {
                result += "&#"
                index = bodyStart
                continue
            }
            result.append(Character(scalar))
            index = text.index(after: semi)
        }
        result += text[index...]
        return result
    }

    private static func numericScalar(_ body: Substring) -> Unicode.Scalar? {
        let value: UInt32?
        if body.first == "x" || body.first == "X" {
            value = UInt32(body.dropFirst(), radix: 16)
        } else {
            value = UInt32(body, radix: 10)
        }
        guard let value, let scalar = Unicode.Scalar(value) else { return nil }
        return scalar
    }

    /// Capitalizes the first letter of every word in place, preserving all
    /// original separators and whitespace.
    static func titleCase(_ text: String) -> String {
        var result = ""
        var inWord = false
        for character in text {
            if character.isLetter || character.isNumber {
                result += inWord ? String(character).lowercased() : String(character).uppercased()
                inWord = true
            } else {
                result.append(character)
                inWord = false
            }
        }
        return result
    }

    /// Lowercases everything, then capitalizes the first letter of each
    /// sentence (after `.`, `!`, `?`, and newlines).
    static func sentenceCase(_ text: String) -> String {
        var result = ""
        var capitalizeNext = true
        for character in text.lowercased() {
            if capitalizeNext, character.isLetter {
                result += String(character).uppercased()
                capitalizeNext = false
            } else {
                result.append(character)
                if ".!?\n".contains(character) {
                    capitalizeNext = true
                } else if character.isLetter || character.isNumber {
                    capitalizeNext = false
                }
            }
        }
        return result
    }

    /// camelCase / PascalCase: words from any input, joined without
    /// separators, each capitalized except (optionally) the first.
    static func joinedCase(_ text: String, capitalizeFirst: Bool) -> String {
        let words = words(text)
        guard !words.isEmpty else { return "" }
        var result = ""
        for (index, word) in words.enumerated() {
            if index == 0 && !capitalizeFirst {
                result += word
            } else {
                result += word.prefix(1).uppercased() + word.dropFirst()
            }
        }
        return result
    }

    static func toggleCase(_ text: String) -> String {
        return text.map { character -> String in
            if character.isLowercase { return String(character).uppercased() }
            if character.isUppercase { return String(character).lowercased() }
            return String(character)
        }.joined()
    }

    /// Splits text into lowercase words from any input shape: non
    /// alphanumeric characters are separators, and camel/Pascal humps and
    /// acronym boundaries split too (`XMLHttpRequest` → xml, http, request;
    /// `error 404-handled` → error, 404, handled).
    static func words(_ text: String) -> [String] {
        var result: [String] = []
        for chunk in text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            let characters = Array(chunk)
            var start = 0
            for index in characters.indices.dropFirst() {
                let previous = characters[index - 1]
                let current = characters[index]
                // lower/digit → Upper starts a new word (camel hump).
                let humpBoundary = current.isUppercase && (previous.isLowercase || previous.isNumber)
                // Upper followed by upper-lower means the acronym ended:
                // the last Upper belongs to the next word (XML|HttpRequest).
                let acronymBoundary = current.isLowercase && previous.isUppercase
                    && index - 2 >= start && characters[index - 2].isUppercase
                if humpBoundary {
                    result.append(String(characters[start..<index]).lowercased())
                    start = index
                } else if acronymBoundary, index - 1 > start {
                    result.append(String(characters[start..<index - 1]).lowercased())
                    start = index - 1
                }
            }
            if start < characters.count {
                result.append(String(characters[start...]).lowercased())
            }
        }
        return result
    }
}
