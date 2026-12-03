import Foundation
import ChumCore

enum ClipboardArchiveTests {
    static func runAll(_ t: TestRunner) {
        let text = ClipboardItem(kind: .text, textContent: "hello")
        let image = ClipboardItem(kind: .image, imageData: Data([0x89, 0x50, 0x4E, 0x47]))
        let pinned = ClipboardItem(kind: .text, textContent: "keep", pinned: true)

        t.run("ClipboardArchive.legacyInlineImagesStillDecode") {
            // v1 shape: images inline as base64 on the item itself.
            let legacy = ClipboardArchive.LegacyArchive(version: 1, items: [text, image, pinned])
            let data = try! JSONEncoder().encode(legacy)
            t.check(ClipboardArchive.version(of: data) == 1, "legacy data reports version 1")
            let decoded = ClipboardArchive.decode(data) { _ in nil }
            t.check(decoded?.count == 3, "legacy items decode")
            // The version probe matters: without it the v2 reader matches the
            // v1 payload and silently drops every image.
            t.check(decoded?[1].imageData == image.imageData, "legacy image bytes survive")
            t.check(decoded?[2].pinned == true, "legacy pinned flag survives")
        }

        t.run("ClipboardArchive.v2RoundTrip") {
            let encoded = try! ClipboardArchive.encode([text, image, pinned])
            t.check(ClipboardArchive.version(of: encoded) == ClipboardArchive.currentVersion, "encodes the current version")
            let name = ClipboardArchive.blobFileName(for: image.id)
            let decoded = ClipboardArchive.decode(encoded) { fileName in
                fileName == name ? Data("blob".utf8) : nil
            }
            t.check(decoded?.count == 3, "items decode")
            t.check(decoded?[1].kind == .image, "image kind survives")
            t.check(decoded?[1].imageData == Data("blob".utf8), "image bytes come from the blob")
            t.check(decoded?[0].textContent == "hello", "text survives")
            t.check(decoded?[0].timestamp == text.timestamp, "timestamp survives")
            t.check(decoded?[2].pinned == true, "pinned survives")
        }

        t.run("ClipboardArchive.v2DoesNotInlineImageBytes") {
            let encoded = try! ClipboardArchive.encode([image])
            let json = String(decoding: encoded, as: UTF8.self)
            t.check(!json.contains("imageData"), "no inline image payload")
            t.check(json.contains(ClipboardArchive.blobFileName(for: image.id)), "references the blob file")
        }

        t.run("ClipboardArchive.missingBlobYieldsItemWithoutBytes") {
            let encoded = try! ClipboardArchive.encode([image])
            let decoded = ClipboardArchive.decode(encoded) { _ in nil }
            t.check(decoded?.count == 1, "item still decodes")
            t.check(decoded?[0].imageData == nil, "missing blob resolves to nil")
        }

        t.run("ClipboardArchive.blobNamesIsTheKeepSet") {
            let names = ClipboardArchive.blobNames(in: [text, image])
            t.check(names == [ClipboardArchive.blobFileName(for: image.id)], "only image items reference blobs, got \(names)")
            t.check(ClipboardArchive.blobNames(in: [text]).isEmpty, "text-only history references no blobs")
        }

        t.run("ClipboardArchive.invalidData") {
            t.check(ClipboardArchive.decode(Data("not json".utf8)) { _ in nil } == nil, "garbage is rejected")
            t.check(ClipboardArchive.version(of: Data()) == nil, "empty data has no version")
        }
    }
}
