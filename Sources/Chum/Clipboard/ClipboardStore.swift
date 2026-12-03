import Foundation
import ChumCore

final class ClipboardStore: ObservableObject {
    private struct StoredClipboard: Codable {
        var version: Int
        var items: [ClipboardItem]
    }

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

    /// The history can be several megabytes (images), so the encode + disk
    /// write never runs on the caller's thread and never runs more than once
    /// per burst. Every mutation lands in memory immediately; the snapshot is
    /// written ~0.4s later on a serial utility queue, and `flush()` writes any
    /// pending snapshot synchronously at quit.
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

    /// Writes a pending snapshot synchronously. Called on termination (or
    /// before anything that must see the file on disk); a no-op when nothing
    /// is pending and the file is current.
    func flush() {
        pendingSave?.cancel()
        pendingSave = nil
        // Snapshot on the caller's thread; the write owns its own copy.
        let snapshot = items
        Self.saveQueue.sync { Self.write(snapshot) }
    }

    private static var fileURL: URL {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Chum", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("clipboard.json")
    }

    private static func load() -> [ClipboardItem]? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        guard let stored = try? JSONDecoder().decode(StoredClipboard.self, from: data) else { return nil }
        return stored.items
    }

    private static func write(_ items: [ClipboardItem]) {
        let encoder = JSONEncoder()
        // Machine-only file: the pretty-printed/sorted layout bought nothing
        // and made encoding a multi-megabyte history visibly slower.
        guard let data = try? encoder.encode(StoredClipboard(version: 1, items: items)) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
