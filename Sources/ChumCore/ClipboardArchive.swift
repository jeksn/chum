import Foundation

/// On-disk format of the clipboard history.
///
/// **Version 2** keeps image bytes in sibling blob files (`imageFile` is a
/// file name in the store's blob directory) instead of base64 inside the
/// JSON. The history used to reach ~9 MB for 5.5 MB of images, which cost
/// ~125 ms to decode at launch and ~38 ms to encode on every copy.
///
/// **Version 1** (still read, then rewritten as v2 by the store) carried
/// `imageData` inline on each item. `ClipboardItem`'s synthesized Codable
/// *is* that shape, so `LegacyArchive` decodes it directly.
///
/// Pure: no file access. The caller resolves blob names to bytes.
public enum ClipboardArchive {
    public static let currentVersion = 2

    /// One history entry as stored: images reference a blob file instead of
    /// carrying their bytes.
    public struct StoredItem: Codable, Equatable, Sendable {
        public var id: UUID
        public var kind: ClipboardItem.Kind
        public var textContent: String?
        public var imageFile: String?
        public var fileURLString: String?
        public var pinned: Bool
        public var timestamp: Date

        public init(
            id: UUID,
            kind: ClipboardItem.Kind,
            textContent: String? = nil,
            imageFile: String? = nil,
            fileURLString: String? = nil,
            pinned: Bool = false,
            timestamp: Date
        ) {
            self.id = id
            self.kind = kind
            self.textContent = textContent
            self.imageFile = imageFile
            self.fileURLString = fileURLString
            self.pinned = pinned
            self.timestamp = timestamp
        }

        /// Rebuilds the in-memory item; `imageData` is the resolved blob.
        public func clipboardItem(imageData: Data?) -> ClipboardItem {
            ClipboardItem(
                id: id,
                kind: kind,
                textContent: textContent,
                imageData: imageData,
                fileURLString: fileURLString,
                pinned: pinned,
                timestamp: timestamp
            )
        }
    }

    /// Version 2 payload.
    public struct Archive: Codable, Equatable, Sendable {
        public var version: Int
        public var items: [StoredItem]

        public init(items: [StoredItem], version: Int = ClipboardArchive.currentVersion) {
            self.version = version
            self.items = items
        }
    }

    /// Version 1 payload: images inline as base64.
    public struct LegacyArchive: Codable, Sendable {
        public var version: Int
        public var items: [ClipboardItem]

        public init(version: Int = 1, items: [ClipboardItem]) {
            self.version = version
            self.items = items
        }
    }

    public struct InvalidData: Error {}

    private struct VersionProbe: Codable {
        var version: Int
    }

    /// The blob file a stored image references. PNG is what the monitor
    /// captures and what legacy TIFF entries are transcoded to.
    public static func blobFileName(for id: UUID) -> String {
        "\(id.uuidString).png"
    }

    /// The blobs the archive references — the file store's keep set when it
    /// garbage-collects orphans.
    public static func blobNames(in items: [ClipboardItem]) -> Set<String> {
        Set(items.compactMap { item in
            item.kind == .image && item.imageData != nil ? blobFileName(for: item.id) : nil
        })
    }

    public static func stored(from items: [ClipboardItem]) -> Archive {
        Archive(items: items.map { item in
            StoredItem(
                id: item.id,
                kind: item.kind,
                textContent: item.textContent,
                imageFile: item.kind == .image && item.imageData != nil ? blobFileName(for: item.id) : nil,
                fileURLString: item.fileURLString,
                pinned: item.pinned,
                timestamp: item.timestamp
            )
        })
    }

    /// Encodes the current (v2) format.
    public static func encode(_ items: [ClipboardItem]) throws -> Data {
        try JSONEncoder().encode(stored(from: items))
    }

    /// The archive format version of the data, or nil when it isn't an
    /// archive at all.
    public static func version(of data: Data) -> Int? {
        (try? JSONDecoder().decode(VersionProbe.self, from: data))?.version
    }

    /// Decodes either format by inspecting `version` first.
    ///
    /// The probe matters: `Archive` decodes a v1 payload "successfully" too
    /// (every v1 field it knows about is present, `imageData` is simply
    /// ignored), which would silently drop every image.
    ///
    /// `imageData` resolves a blob file name to its bytes.
    public static func decode(_ data: Data, imageData: (String) -> Data?) -> [ClipboardItem]? {
        let decoder = JSONDecoder()
        let version = (try? decoder.decode(VersionProbe.self, from: data))?.version ?? 1
        if version >= currentVersion, let archive = try? decoder.decode(Archive.self, from: data) {
            return archive.items.map { stored in
                stored.clipboardItem(imageData: stored.imageFile.flatMap(imageData))
            }
        }
        return (try? decoder.decode(LegacyArchive.self, from: data))?.items
    }
}
