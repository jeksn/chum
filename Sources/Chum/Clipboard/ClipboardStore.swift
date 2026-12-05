import Foundation
import ChumCore

/// Persisted clipboard history.
///
/// Images live in blob files beside `clipboard.json` (see `ClipboardArchive`)
/// instead of base64 inside it: the archive used to reach ~9 MB for 5.5 MB of
/// images, costing ~125 ms to decode at launch and ~38 ms to encode on every
/// copy. Saves are debounced and written on a background queue, because the
/// file can still be a few megabytes once the images are blobs.
final class ClipboardStore: ObservableObject {
    static let shared = ClipboardStore()

    @Published private(set) var items: [ClipboardItem]

    private init() {
        if let loaded = Self.load() {
            items = loaded
        } else {
            items = []
            Self.write(items)
        }
    }

    var maxItems: Int {
        let value = UserDefaults.standard.integer(forKey: AppSettings.clipboardHistorySizeKey)
        return value > 0 ? value : 100
    }

    var autoClearSeconds: TimeInterval {
        let value = UserDefaults.standard.double(forKey: AppSettings.clipboardAutoClearKey)
        return value > 0 ? value : 0
    }

    func add(_ item: ClipboardItem) {
        if isDuplicate(item) { return }
        items.insert(item, at: 0)
        enforceMaxItems()
        purgeExpired()
        save()
    }

    func remove(_ item: ClipboardItem) {
        items.removeAll { $0.id == item.id }
        save()
    }

    func togglePin(_ item: ClipboardItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].pinned.toggle()
        save()
    }

    func clearAll() {
        items = items.filter { $0.pinned }
        save()
    }

    func clearExpired() {
        purgeExpired()
        save()
    }

    private func isDuplicate(_ item: ClipboardItem) -> Bool {
        guard let first = items.first else { return false }
        if first.kind != item.kind { return false }
        switch item.kind {
        case .text:
            return first.textContent == item.textContent
        case .image:
            return first.imageData == item.imageData
        case .fileURL:
            return first.fileURLString == item.fileURLString
        }
    }

    private func enforceMaxItems() {
        let nonPinned = items.filter { !$0.pinned }
        let pinned = items.filter { $0.pinned }
        let maxNonPinned = max(maxItems - pinned.count, 0)
        if nonPinned.count > maxNonPinned {
            let keptNonPinned = Array(nonPinned.prefix(maxNonPinned))
            items = keptNonPinned + pinned
        }
    }

    private func purgeExpired() {
        let seconds = autoClearSeconds
        guard seconds > 0 else { return }
        let cutoff = Date().addingTimeInterval(-seconds)
        items.removeAll { !$0.pinned && $0.timestamp < cutoff }
    }

    // MARK: - Persistence

    /// Every mutation lands in memory immediately; the snapshot is written
    /// ~0.4s later on a serial utility queue, so a copy burst costs one
    /// write. `flush()` covers the quit case.
    private static let saveQueue = DispatchQueue(label: "chum.clipboard.save", qos: .utility)
    private static let saveDelay: TimeInterval = 0.4
    private var pendingSave: DispatchWorkItem?

    private func save() {
        pendingSave?.cancel()
        let snapshot = items
        let work = DispatchWorkItem { Self.write(snapshot) }
        pendingSave = work
        Self.saveQueue.asyncAfter(deadline: .now() + Self.saveDelay, execute: work)
    }

    /// Writes a pending snapshot synchronously (called on termination).
    func flush() {
        pendingSave?.cancel()
        pendingSave = nil
        let snapshot = items
        Self.saveQueue.sync { Self.write(snapshot) }
    }

    private static var directory: URL {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Chum", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private static var fileURL: URL {
        directory.appendingPathComponent("clipboard.json")
    }

    private static var blobDirectory: URL {
        let blobs = directory.appendingPathComponent("Clipboard", isDirectory: true)
        try? FileManager.default.createDirectory(at: blobs, withIntermediateDirectories: true)
        return blobs
    }

    private static func readBlob(named name: String) -> Data? {
        try? Data(contentsOf: blobDirectory.appendingPathComponent(name))
    }

    private static func load() -> [ClipboardItem]? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        guard let items = ClipboardArchive.decode(data, imageData: readBlob(named:)) else { return nil }
        if ClipboardArchive.version(of: data) == ClipboardArchive.currentVersion {
            return items
        }
        // Version 1 stored images inline as base64 (and screenshots arrived
        // as TIFF). Rewrite once as v2 PNG blobs — a big file becomes a
        // small one, and this runs at most once per install.
        let migrated = items.map { item -> ClipboardItem in
            guard item.kind == .image,
                  let data = item.imageData,
                  let png = ClipboardImage.pngData(from: data) else { return item }
            var converted = item
            converted.imageData = png
            return converted
        }
        // Data-safety order: the v1 file stays the source of truth until every
        // blob is on disk. Only then is a backup kept and the JSON rewritten
        // — a failed blob write must never leave an archive pointing at a
        // missing file (that would drop the image on the next launch).
        guard writeBlobs(for: migrated) else { return items }
        backUpLegacyArchive(data)
        guard let encoded = try? ClipboardArchive.encode(migrated),
              (try? encoded.write(to: fileURL, options: .atomic)) != nil else { return items }
        collectGarbage(in: blobDirectory, keeping: ClipboardArchive.blobNames(in: migrated))
        return migrated
    }

    /// Writes the missing image blobs for `items`. Returns false when any write
    /// failed, so callers can keep the previous archive instead of publishing a
    /// JSON that references files that aren't there.
    @discardableResult
    private static func writeBlobs(for items: [ClipboardItem]) -> Bool {
        let blobs = blobDirectory
        for item in items where item.kind == .image {
            guard let data = item.imageData else { continue }
            let url = blobs.appendingPathComponent(ClipboardArchive.blobFileName(for: item.id))
            guard !FileManager.default.fileExists(atPath: url.path) else { continue }
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                NSLog("Chum: could not write clipboard blob \(url.lastPathComponent): \(error)")
                return false
            }
        }
        return true
    }

    /// Keeps the pre-migration history next to the new one, once, so a user
    /// (or a bug report) can recover from a bad migration.
    private static func backUpLegacyArchive(_ data: Data) {
        let backup = directory.appendingPathComponent("clipboard.v1.bak.json")
        guard !FileManager.default.fileExists(atPath: backup.path) else { return }
        try? data.write(to: backup, options: .atomic)
    }

    /// Encodes the archive and (re)writes the image blobs it references.
    /// Reuses blobs already on disk, so the common save only encodes the
    /// small metadata JSON, and garbage-collects orphans.
    private static func write(_ items: [ClipboardItem]) {
        // Never publish an archive whose blobs aren't on disk: leaving the
        // previous JSON in place keeps the history readable, and the next save
        // retries the blob.
        guard writeBlobs(for: items) else { return }
        guard let encoded = try? ClipboardArchive.encode(items) else { return }
        try? encoded.write(to: fileURL, options: .atomic)
        collectGarbage(in: blobDirectory, keeping: ClipboardArchive.blobNames(in: items))
    }

    private static func collectGarbage(in directory: URL, keeping referenced: Set<String>) {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        ) else { return }
        for file in files where !referenced.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
