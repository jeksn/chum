import AppKit
import SwiftUI
import ChumCore

/// A fenced code block: language label and a copy button in a header strip,
/// code scrolling horizontally (line breaks the model produced stay
/// meaningful).
struct CodeBlockView: View {
    let language: String?
    let code: String

    @State private var copied = false
    @State private var hovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(language?.isEmpty == false ? language! : "code")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .textCase(.uppercase)
                Spacer(minLength: 0)
                if hovered || copied {
                    Button(action: copy) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(copied ? "Copied" : "Copy code")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Color.primary.opacity(0.04))

            Divider().opacity(0.5)

            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(Color.primary.opacity(0.12))
        )
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .onHover { hovered = $0 }
    }

    private func copy() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(code, forType: .string)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            copied = false
        }
    }
}

/// One parsed markdown block in an assistant chat bubble. Headings, lists,
/// quotes, and code fences get their own layout; inline styling (bold,
/// italic, code, links) renders through `ChatMarkdown.inlineAttributedString`.
struct ChatMarkdownBlock: View {
    let block: ChatMarkdown.Block

    var body: some View {
        switch block {
        case .paragraph(let text):
            MarkdownText(text)

        case .heading(let level, let text):
            MarkdownText(text)
                .font(.system(size: level <= 2 ? 14 : 13, weight: .semibold))

        case .bulletList(let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(items.indices, id: \.self) { index in
                    HStack(alignment: .top, spacing: 6) {
                        Text("•")
                        MarkdownText(items[index])
                    }
                }
            }

        case .orderedList(let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(items.indices, id: \.self) { index in
                    HStack(alignment: .top, spacing: 6) {
                        Text("\(index + 1).")
                            .monospacedDigit()
                        MarkdownText(items[index])
                    }
                }
            }

        case .codeBlock(let language, let code):
            CodeBlockView(language: language, code: code)

        case .blockQuote(let text):
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color.secondary.opacity(0.5))
                    .frame(width: 2)
                MarkdownText(text)
                    .foregroundStyle(.secondary)
            }
            .padding(.leading, 2)

        case .table(let header, let aligns, let rows):
            // Grid keeps columns aligned across rows; wide tables scroll
            // horizontally instead of crushing the cells.
            ScrollView(.horizontal, showsIndicators: false) {
                Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 6) {
                    GridRow {
                        ForEach(header.indices, id: \.self) { column in
                            MarkdownText(header[column])
                                .font(.system(size: 12, weight: .semibold))
                                .frame(maxWidth: .infinity, alignment: cellAlignment(aligns, column))
                        }
                    }
                    GridRow {
                        Divider().gridCellUnsizedAxes(.horizontal)
                    }
                    ForEach(rows.indices, id: \.self) { row in
                        GridRow {
                            ForEach(rows[row].indices, id: \.self) { column in
                                MarkdownText(rows[row][column])
                                    .font(.system(size: 12))
                                    .frame(maxWidth: .infinity, alignment: cellAlignment(aligns, column))
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    /// Column alignment from the delimiter row; missing entries lead.
    private func cellAlignment(_ aligns: [ChatMarkdown.ColumnAlign], _ column: Int) -> Alignment {
        guard column < aligns.count else { return .leading }
        switch aligns[column] {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
}

/// Inline-styled text with the bubble's default font and selectable copy.
private struct MarkdownText: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(MarkdownInlineCache.attributed(text))
    }
}

/// Inline (bold/italic/code/link) attributed strings, cached by source text.
/// `ChatMarkdown.inlineAttributedString` ran on every body evaluation of every
/// block — a long conversation paid it dozens of times per render, and that
/// cost landed on the main thread when opening AI Chat (blocking the panel
/// animation's start).
enum MarkdownInlineCache {
    private static var cache: [String: AttributedString] = [:]
    private static var order: [String] = []
    private static let limit = 400

    static func attributed(_ text: String) -> AttributedString {
        if let cached = cache[text] { return cached }
        let attributed = ChatMarkdown.inlineAttributedString(text)
        cache[text] = attributed
        order.append(text)
        if order.count > limit {
            let evicted = order.removeFirst()
            cache[evicted] = nil
        }
        return attributed
    }
}
