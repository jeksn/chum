import AppKit

enum ClipboardImage {
    /// PNG bytes for pasteboard image data.
    ///
    /// Screenshots arrive as uncompressed TIFF (~1 MB each on this machine)
    /// while PNG of the same image is roughly a tenth of that, and the
    /// history stores the bytes verbatim. Already-PNG data is returned
    /// unchanged (no decode/re-encode).
    static func pngData(from data: Data) -> Data? {
        if isPNG(data) { return data }
        guard let rep = NSBitmapImageRep(data: data) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    static func isPNG(_ data: Data) -> Bool {
        data.starts(with: pngMagic)
    }

    private static let pngMagic = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
}
