import Foundation

// The `.omc` container: a ZIP archive whose entries are all STORE (spec §1, §8.2).
// Every entry is a plain byte range of the file, so reading needs no decompression.

/// Random access to the bytes of an archive. Readers fetch only the ranges they need, so a big
/// chapter never has to be loaded whole.
public protocol OMCByteSource: Sendable {
    /// Total size in bytes.
    var size: Int { get }
    /// Exactly `count` bytes at `offset`. Must throw rather than return fewer (spec §8.2).
    func read(at offset: Int, count: Int) throws -> Data
}

/// Bytes already in memory.
public struct DataByteSource: OMCByteSource {
    /// The bytes.
    public let data: Data
    /// Wraps bytes in memory.
    public init(_ data: Data) { self.data = data }
    /// Total size in bytes.
    public var size: Int { data.count }
    /// Reads exactly `count` bytes at `offset`; throws if they are not there.
    public func read(at offset: Int, count: Int) throws -> Data {
        guard offset >= 0, count >= 0, offset <= data.count, count <= data.count - offset else {
            throw OMCError(.corrupt, "A read runs past the end of the file.")
        }
        let start = data.startIndex + offset
        return data.subdata(in: start..<start + count)
    }
}

/// A file on disk, read in place with positioned reads. Safe to use from several threads.
public final class FileByteSource: OMCByteSource, @unchecked Sendable {
    private let handle: FileHandle
    private let lock = NSLock()
    /// Total size in bytes.
    public let size: Int

    /// Opens a file for reading.
    public init(url: URL) throws {
        handle = try FileHandle(forReadingFrom: url)
        let end = try handle.seekToEnd()
        size = Int(end)
    }

    deinit { try? handle.close() }

    /// Reads exactly `count` bytes at `offset`; throws if they are not there.
    public func read(at offset: Int, count: Int) throws -> Data {
        guard offset >= 0, count >= 0, offset <= size, count <= size - offset else {
            throw OMCError(.corrupt, "A read runs past the end of the file.")
        }
        if count == 0 { return Data() }
        lock.lock()
        defer { lock.unlock() }
        try handle.seek(toOffset: UInt64(offset))
        var out = Data()
        out.reserveCapacity(count)
        while out.count < count {
            guard let chunk = try handle.read(upToCount: count - out.count), !chunk.isEmpty else { break }
            out.append(chunk)
        }
        // Spec §8.2: check that exactly the recorded number of bytes was read.
        guard out.count == count else { throw OMCError(.corrupt, "The file ended before the expected data.") }
        return out
    }
}

/// One archive entry from the central directory, checked against spec §8.2.
public struct ZipEntry: Hashable, Sendable {
    /// Entry name.
    public let name: String
    /// Byte offset of the entry's data in the archive.
    public let offset: Int
    /// Size in bytes (stored, so the same compressed and uncompressed).
    public let size: Int
    /// Creates an entry.
    public init(name: String, offset: Int, size: Int) {
        self.name = name
        self.offset = offset
        self.size = size
    }
}

let eocdSig: UInt32 = 0x0605_4B50
let cenSig: UInt32 = 0x0201_4B50
let locSig: UInt32 = 0x0403_4B50
private let mib = 1024 * 1024

@inline(__always) func le16(_ b: [UInt8], _ i: Int) -> Int { Int(b[i]) | Int(b[i + 1]) << 8 }
@inline(__always) func le32(_ b: [UInt8], _ i: Int) -> Int { Int(b[i]) | Int(b[i + 1]) << 8 | Int(b[i + 2]) << 16 | Int(b[i + 3]) << 24 }

/// The entry-name rules of spec §1. Also applies to every path a manifest references.
public func isValidEntryName(_ name: String) -> Bool {
    let u = Array(name.unicodeScalars)
    if u.isEmpty || name.utf16.count > OMCLimits.nameBytes { return false }
    var segment: [Unicode.Scalar] = []
    var segments: [[Unicode.Scalar]] = []
    for c in u {
        if c == "/" {
            segments.append(segment)
            segment = []
            continue
        }
        switch c {
        case "A"..."Z", "a"..."z", "0"..."9", ".", "_", "-": segment.append(c)
        default: return false
        }
    }
    segments.append(segment)
    for s in segments {
        if s.isEmpty || s == ["."] || s == [".", "."] { return false }
    }
    return true
}

/// Decodes bytes as UTF-8 the way `new TextDecoder().decode()` does: invalid sequences become
/// U+FFFD and a leading byte-order mark is dropped.
func decodeUTF8Lenient<C: Collection>(_ bytes: C) -> String where C.Element == UInt8 {
    var b = Array(bytes)
    if b.count >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF { b.removeFirst(3) }
    return String(decoding: b, as: UTF8.self)
}

/// Reads a source through a window, so walking the central directory costs few reads.
struct WindowReader {
    let source: any OMCByteSource
    var window: [UInt8] = []
    var start = 0

    init(_ source: any OMCByteSource) { self.source = source }

    /// `count` bytes at `offset`, which the caller has checked lie within the source.
    mutating func bytes(_ offset: Int, _ count: Int) throws -> ArraySlice<UInt8> {
        if offset < start || offset + count > start + window.count {
            let n = Swift.min(Swift.max(count, 64 * 1024), source.size - offset)
            window = [UInt8](try source.read(at: offset, count: n))
            start = offset
        }
        return window[(offset - start)..<(offset - start + count)]
    }

    mutating func array(_ offset: Int, _ count: Int) throws -> [UInt8] { Array(try bytes(offset, count)) }
}

/// Lists the archive's file entries through the central directory and applies every
/// structural rule of spec §8.2. Directory entries are skipped. Throws ``OMCError``.
public func readZipEntries(_ source: any OMCByteSource) throws -> [ZipEntry] {
    let len = source.size
    if len > OMCLimits.archiveBytes { throw OMCError(.limit, "The file is larger than the 2 GiB limit.") }
    if len < 22 { throw OMCError(.notZip, "The file is too small to be an .omc archive.") }

    // End of central directory: the last 22 bytes, plus a comment of up to 64 KiB.
    let tailStart = Swift.max(0, len - 22 - 0xFFFF)
    let tail = [UInt8](try source.read(at: tailStart, count: len - tailStart))
    var eocd = -1
    var i = len - 22
    while i >= tailStart {
        if le32(tail, i - tailStart) == Int(eocdSig) {
            eocd = i - tailStart
            break
        }
        i -= 1
    }
    if eocd < 0 { throw OMCError(.notZip, "Not a ZIP archive (no central directory).") }
    let count = le16(tail, eocd + 10)
    let cdOffset = le32(tail, eocd + 16)
    if count == 0xFFFF || cdOffset == 0xFFFF_FFFF { throw OMCError(.zip64, "ZIP64 archives are not allowed.") }
    if count > OMCLimits.entries { throw OMCError(.limit, "The archive has \(count) entries; the limit is \(OMCLimits.entries).") }

    var cd = WindowReader(source)
    var loc = WindowReader(source)
    var entries: [ZipEntry] = []
    var seen = Set<String>()
    var p = cdOffset
    for _ in 0..<count {
        if p + 46 > len { throw OMCError(.corrupt, "Corrupt central directory.") }
        let h = try cd.array(p, 46)
        if le32(h, 0) != Int(cenSig) { throw OMCError(.corrupt, "Corrupt central directory.") }
        let madeByHost = h[5]
        let flags = le16(h, 8)
        let method = le16(h, 10)
        let compSize = le32(h, 20)
        let size = le32(h, 24)
        let nameLen = le16(h, 28)
        let extraLen = le16(h, 30)
        let commentLen = le16(h, 32)
        let externalAttrs = le32(h, 38)
        let localOffset = le32(h, 42)
        if p + 46 + nameLen > len { throw OMCError(.corrupt, "Corrupt central directory.") }
        let nameBytes = try cd.array(p + 46, nameLen)
        let name = decodeUTF8Lenient(nameBytes)
        p += 46 + nameLen + extraLen + commentLen

        let isDir = name.hasSuffix("/")
        if !isValidEntryName(isDir ? String(name.dropLast()) : name) { throw OMCError(.entryName, "Unsafe or invalid entry name \"\(name)\".") }
        let key = name.lowercased()
        if seen.contains(key) { throw OMCError(.entryName, "Duplicate entry \"\(name)\".") }
        seen.insert(key)
        if flags & 0x0001 != 0 { throw OMCError(.encrypted, "\(name) is encrypted.") }
        if madeByHost == 3 && ((externalAttrs >> 16) & 0o170000) == 0o120000 { throw OMCError(.symlink, "\(name) is a symbolic link.") }
        if method != 0 || compSize != size { throw OMCError(.compressed, "\(name) is compressed; .omc entries must use STORE.") }
        if size > OMCLimits.entryBytes { throw OMCError(.limit, "\(name) is larger than the \(OMCLimits.entryBytes / mib) MiB entry limit.") }
        if isDir { continue }

        if localOffset + 30 > len { throw OMCError(.corrupt, "\(name): bad local header.") }
        let lh = try loc.array(localOffset, 30)
        if le32(lh, 0) != Int(locSig) { throw OMCError(.corrupt, "\(name): bad local header.") }
        let localFlags = le16(lh, 6)
        let localMethod = le16(lh, 8)
        let localNameLen = le16(lh, 26)
        let localExtraLen = le16(lh, 28)
        if localFlags & 0x0001 != 0 { throw OMCError(.encrypted, "\(name) is encrypted.") }
        if localFlags & 0x0008 != 0 { throw OMCError(.dataDescriptor, "\(name) uses a data descriptor.") }
        if localMethod != 0 { throw OMCError(.compressed, "\(name) is compressed; .omc entries must use STORE.") }
        var sameName = false
        if localOffset + 30 + localNameLen <= len { sameName = try loc.array(localOffset + 30, localNameLen) == nameBytes }
        if !sameName { throw OMCError(.corrupt, "\(name): the local header names a different file.") }
        let dataStart = localOffset + 30 + localNameLen + localExtraLen
        if dataStart + size > len { throw OMCError(.corrupt, "\(name) runs past the end of the file.") }
        entries.append(ZipEntry(name: name, offset: dataStart, size: size))
    }
    return entries
}

/// `readZipEntries(_:)` for bytes in memory.
public func readZipEntries(_ data: Data) throws -> [ZipEntry] {
    try readZipEntries(DataByteSource(data))
}

private let crcTable: [UInt32] = (0..<256).map { n -> UInt32 in
    var c = UInt32(n)
    for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
    return c
}

/// CRC-32 (ISO-HDLC), as ZIP uses it.
public func crc32<C: Sequence>(_ data: C) -> UInt32 where C.Element == UInt8 {
    var crc: UInt32 = 0xFFFF_FFFF
    for b in data { crc = crcTable[Int((crc ^ UInt32(b)) & 0xFF)] ^ (crc >> 8) }
    return crc ^ 0xFFFF_FFFF
}

/// Writes a STORE-only ZIP: `mimetype` first with no extra field (its data at byte 38), sizes and
/// CRC in every local header, no data descriptors, no ZIP64, a fixed timestamp so the same input
/// gives the same bytes. Entries keep the given order after `mimetype`; a `mimetype` among them
/// is replaced.
public func writeZip(_ files: [(name: String, data: Data)]) throws -> Data {
    let all: [(name: String, data: Data)] = [("mimetype", Data(OMCSpec.mimeType.utf8))] + files.filter { $0.name != "mimetype" }
    if all.count > OMCLimits.entries { throw OMCError(.limit, "\(all.count) entries; the limit is \(OMCLimits.entries).") }
    var seen = Set<String>()
    var prepared: [(name: [UInt8], data: Data, crc: UInt32)] = []
    for f in all {
        if !isValidEntryName(f.name) { throw OMCError(.entryName, "Invalid entry name \"\(f.name)\".") }
        let key = f.name.lowercased()
        if seen.contains(key) { throw OMCError(.entryName, "Duplicate entry \"\(f.name)\".") }
        seen.insert(key)
        if f.data.count > OMCLimits.entryBytes { throw OMCError(.limit, "\(f.name) is larger than the 256 MiB entry limit.") }
        prepared.append((Array(f.name.utf8), f.data, crc32(f.data)))
    }
    let localSize = prepared.reduce(0) { $0 + 30 + $1.name.count + $1.data.count }
    let centralSize = prepared.reduce(0) { $0 + 46 + $1.name.count }
    let total = localSize + centralSize + 22
    if total > OMCLimits.archiveBytes { throw OMCError(.limit, "The archive would be larger than the 2 GiB limit.") }

    var out = Data()
    out.reserveCapacity(total)
    func u16(_ v: Int) { out.append(UInt8(v & 0xFF)); out.append(UInt8((v >> 8) & 0xFF)) }
    func u32(_ v: Int) { u16(v & 0xFFFF); u16((v >> 16) & 0xFFFF) }
    let dosTime = 0
    let dosDate = (0 << 9) | (1 << 5) | 1 // 1980-01-01
    var offsets: [Int] = []
    for f in prepared {
        offsets.append(out.count)
        u32(Int(locSig))
        u16(10) // version needed: 1.0
        u16(0) // flags: no encryption, no data descriptor
        u16(0) // STORE
        u16(dosTime)
        u16(dosDate)
        u32(Int(f.crc))
        u32(f.data.count)
        u32(f.data.count)
        u16(f.name.count)
        u16(0) // no extra field
        out.append(contentsOf: f.name)
        out.append(f.data)
    }
    let cdStart = out.count
    for (i, f) in prepared.enumerated() {
        u32(Int(cenSig))
        u16(20) // made by: MS-DOS host, spec 2.0
        u16(10)
        u16(0)
        u16(0)
        u16(dosTime)
        u16(dosDate)
        u32(Int(f.crc))
        u32(f.data.count)
        u32(f.data.count)
        u16(f.name.count)
        u16(0)
        u16(0)
        u16(0)
        u16(0)
        u32(0)
        u32(offsets[i])
        out.append(contentsOf: f.name)
    }
    let cdEnd = out.count
    u32(Int(eocdSig))
    u16(0)
    u16(0)
    u16(prepared.count)
    u16(prepared.count)
    u32(cdEnd - cdStart)
    u32(cdStart)
    u16(0)
    return out
}
