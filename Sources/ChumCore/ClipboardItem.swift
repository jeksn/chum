import Foundation

/// One captured clipboard entry.
///
/// The in-memory representation always carries image bytes in `imageData`;
/// on disk those bytes live in separate blob files (see `ClipboardArchive`)
/// — base64 image data inside the history JSON made every save re-encode
/// several megabytes and every launch decode them.
public struct ClipboardItem: Identifiable, Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Hashable, Sendable {
        case text
        case image
        case fileURL
    }

    public var id: UUID
    public var kind: Kind
    public var textContent: String?
    public var imageData: Data?
    public var fileURLString: String?
    public var pinned: Bool
    public var timestamp: Date

    public init(
        id: UUID = UUID(),
        kind: Kind,
        textContent: String? = nil,
        imageData: Data? = nil,
        fileURLString: String? = nil,
        pinned: Bool = false,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.textContent = textContent
        self.imageData = imageData
        self.fileURLString = fileURLString
        self.pinned = pinned
        self.timestamp = timestamp
    }

    public var fileURL: URL? {
        fileURLString.flatMap { URL(string: $0) }
    }

    public var displayName: String {
        switch kind {
        case .text:
            let text = textContent ?? ""
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return "(empty)" }
            let firstLine = trimmed.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? trimmed
            return firstLine
        case .image:
            return "Image"
        case .fileURL:
            return fileURL?.lastPathComponent ?? "File"
        }
    }

    public var preview: String {
        switch kind {
        case .text:
            return textContent ?? ""
        case .image:
            return "\(imageData?.count ?? 0) bytes"
        case .fileURL:
            return fileURL?.path ?? fileURLString ?? ""
        }
    }
}
