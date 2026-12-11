import Foundation

// Content checks done before anything is decoded (spec §1, §8.1, §8.4).

/// The image formats the spec allows (spec §1).
public enum ImageType: String, Hashable, Sendable {
    /// WebP (lossy, lossless or extended).
    case webp = "image/webp"
    /// PNG.
    case png = "image/png"
    /// JPEG.
    case jpeg = "image/jpeg"

    /// The media type, such as `image/webp`.
    public var mimeType: String { rawValue }
}

/// What an image header tells, read without decoding the image.
public struct ImageInfo: Hashable, Sendable {
    /// The format.
    public var type: ImageType
    /// Pixel width from the header.
    public var width: Int
    /// Pixel height from the header.
    public var height: Int
    /// An animated WebP or APNG; only allowed to be shown as its first frame (spec §1).
    public var animated: Bool
    /// Creates image info.
    public init(type: ImageType, width: Int, height: Int, animated: Bool) {
        self.type = type
        self.width = width
        self.height = height
        self.animated = animated
    }
}

/// Byte access for header sniffing, in memory or fetched lazily from an archive.
protocol ByteAccess {
    var count: Int { get }
    func byte(_ i: Int) throws -> UInt8
}

struct ArrayBytes: ByteAccess {
    let bytes: [UInt8]
    var count: Int { bytes.count }
    func byte(_ i: Int) throws -> UInt8 { bytes[i] }
}

/// An entry's bytes, fetched from the source in pages as the sniffer asks for them, so headers
/// can be read without loading the image.
final class LazyEntryBytes: ByteAccess {
    let source: any OMCByteSource
    let base: Int
    let count: Int
    private var pages: [Int: [UInt8]] = [:]
    private let pageSize = 16 * 1024

    init(source: any OMCByteSource, entry: ZipEntry) {
        self.source = source
        base = entry.offset
        count = entry.size
    }

    func byte(_ i: Int) throws -> UInt8 {
        let page = i / pageSize
        if let p = pages[page] { return p[i - page * pageSize] }
        let start = page * pageSize
        let p = [UInt8](try source.read(at: base + start, count: Swift.min(pageSize, count - start)))
        pages[page] = p
        return p[i - start]
    }
}

private func startsWith(_ d: ByteAccess, _ sig: [UInt8], at: Int = 0) throws -> Bool {
    guard at + sig.count <= d.count else { return false }
    for (k, b) in sig.enumerated() where try d.byte(at + k) != b { return false }
    return true
}

private let riff = Array("RIFF".utf8)
private let webpTag = Array("WEBP".utf8)
private let pngSig: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

func sniffImage(_ d: ByteAccess) throws -> ImageType? {
    if d.count >= 12, try startsWith(d, riff), try startsWith(d, webpTag, at: 8) { return .webp }
    if try startsWith(d, pngSig) { return .png }
    if d.count >= 3, try startsWith(d, [0xFF, 0xD8, 0xFF]) { return .jpeg }
    return nil
}

func imageInfo(_ d: ByteAccess) throws -> ImageInfo? {
    guard let type = try sniffImage(d) else { return nil }
    let has = { (i: Int, n: Int) in i + n <= d.count }
    let b = { (i: Int) throws -> Int in Int(try d.byte(i)) }
    let u16le = { (i: Int) throws -> Int in try b(i) | b(i + 1) << 8 }
    let u24 = { (i: Int) throws -> Int in try b(i) | b(i + 1) << 8 | b(i + 2) << 16 }
    let u32le = { (i: Int) throws -> Int in try u24(i) | b(i + 3) << 24 }
    let u32be = { (i: Int) throws -> Int in try b(i) << 24 | b(i + 1) << 16 | b(i + 2) << 8 | b(i + 3) }
    let ascii4 = { (i: Int) throws -> String in try String(decoding: [d.byte(i), d.byte(i + 1), d.byte(i + 2), d.byte(i + 3)], as: UTF8.self) }
    switch type {
    case .webp:
        if !has(12, 18) { return nil }
        let chunk = try ascii4(12)
        if chunk == "VP8 " { return try ImageInfo(type: type, width: u16le(26) & 0x3FFF, height: u16le(28) & 0x3FFF, animated: false) }
        if chunk == "VP8L" {
            if !has(21, 4) { return nil }
            let bits = try u32le(21)
            return ImageInfo(type: type, width: (bits & 0x3FFF) + 1, height: ((bits >> 14) & 0x3FFF) + 1, animated: false)
        }
        if chunk == "VP8X" { return try ImageInfo(type: type, width: u24(24) + 1, height: u24(27) + 1, animated: (b(20) & 0x02) != 0) }
        return nil
    case .png:
        if !has(16, 8) { return nil }
        // APNG: an acTL chunk before the first IDAT.
        var animated = false
        var p = 8
        while p + 8 <= d.count {
            let n = try u32be(p)
            let name = try ascii4(p + 4)
            if name == "acTL" { animated = true }
            if name == "IDAT" || name == "IEND" { break }
            p += 12 + n
        }
        return try ImageInfo(type: type, width: u32be(16), height: u32be(20), animated: animated)
    case .jpeg:
        var i = 2
        while i + 9 < d.count {
            if try b(i) != 0xFF {
                i += 1
                continue
            }
            let m = try b(i + 1)
            if m >= 0xC0 && m <= 0xCF && m != 0xC4 && m != 0xC8 && m != 0xCC {
                return try ImageInfo(type: type, width: b(i + 7) << 8 | b(i + 8), height: b(i + 5) << 8 | b(i + 6), animated: false)
            }
            let segment = try b(i + 2) << 8 | b(i + 3)
            i += m == 0xD8 || m == 0x01 || (m >= 0xD0 && m <= 0xD7) ? 2 : 2 + segment
        }
        return nil
    }
}

/// The image type from its signature, or nil when it is not WebP, PNG or JPEG.
public func sniffImage(_ data: Data) -> ImageType? {
    (try? sniffImage(ArrayBytes(bytes: [UInt8](data.prefix(16))))) ?? nil
}

/// Type, pixel size and animation flag from the image header alone. Nil when the header is not
/// a supported image or gives no size.
public func imageInfo(_ data: Data) -> ImageInfo? {
    (try? imageInfo(ArrayBytes(bytes: [UInt8](data)))) ?? nil
}

/// A font's leading bytes must match its declared format (spec §8.4).
public func fontMagicMatches(_ format: FontFormat, _ data: Data) -> Bool {
    let d = ArrayBytes(bytes: [UInt8](data.prefix(4)))
    switch format {
    case .woff2: return (try? startsWith(d, Array("wOF2".utf8))) ?? false
    case .ttf: return ((try? startsWith(d, [0, 1, 0, 0])) ?? false) || ((try? startsWith(d, Array("true".utf8))) ?? false)
    case .otf: return (try? startsWith(d, Array("OTTO".utf8))) ?? false
    default: return false
    }
}
