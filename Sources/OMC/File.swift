import Foundation

// Reading and writing whole `.omc` files.

/// An opened chapter. Entries are read in place from the source: nothing is extracted or
/// decompressed, and nothing but the manifest and image headers is read on open.
public final class OMCFile: Sendable {
    /// The normalised manifest (spec §7.2 fallbacks applied, missing optional assets removed).
    public let manifest: OMCManifest
    /// Things a reader should tolerate and may report (spec §7.1), as sentences.
    public let warnings: [String]
    /// Archive entries in central-directory order, with their data offsets.
    public let entries: [ZipEntry]
    /// Header info of every page, cover and patch image, by path.
    public let images: [String: ImageInfo]
    /// Where the archive's bytes come from.
    public let source: any OMCByteSource
    private let byName: [String: ZipEntry]

    init(source: any OMCByteSource, manifest: OMCManifest, entries: [ZipEntry], images: [String: ImageInfo], warnings: [String]) {
        self.source = source
        self.manifest = manifest
        self.entries = entries
        self.images = images
        self.warnings = warnings
        var map: [String: ZipEntry] = [:]
        for e in entries { map[e.name] = e }
        byName = map
    }

    /// Whether the archive has an entry with this exact name.
    public func has(_ path: String) -> Bool { byName[path] != nil }

    /// The entry with this exact name, or nil.
    public func entry(_ path: String) -> ZipEntry? { byName[path] }

    /// The bytes of an entry, read from the source (bounded by the size in the central directory).
    /// Throws ``OMCError`` with code `invalid` when the path is not in the archive.
    public func read(_ path: String) throws -> Data {
        guard let e = byName[path] else { throw OMCError(.invalid, "No entry \"\(path)\" in the archive.") }
        return try source.read(at: e.offset, count: e.size)
    }

    /// The media type of an entry: the sniffed image type, the font format's type, or
    /// `application/octet-stream`.
    public func mimeType(of path: String) -> String {
        if let info = images[path] { return info.type.mimeType }
        if let font = manifest.fonts.first(where: { $0.filePath == path }), let t = font.format.mimeType { return t }
        return "application/octet-stream"
    }
}

/// Opens an `.omc` file and applies every check of spec §7.1 and §8 before anything is decoded.
/// Throws ``OMCError`` for files a reader must reject; everything recoverable becomes a
/// warning. Only the central directory, `mimetype`, `manifest.json` and image and font headers
/// are read. Call it off the main thread for large files.
public func readOMC(_ source: any OMCByteSource) throws -> OMCFile {
    let entries = try readZipEntries(source)
    var warnings: [String] = []
    var byName: [String: ZipEntry] = [:]
    for e in entries { byName[e.name] = e }
    func data(_ e: ZipEntry) throws -> Data { try source.read(at: e.offset, count: e.size) }

    guard let mimeEntry = byName["mimetype"] else { throw OMCError(.mimetype, "Not an .omc file: the mimetype entry is missing.") }
    let mimeBytes = try source.read(at: mimeEntry.offset, count: Swift.min(mimeEntry.size, 4096))
    let mime = decodeUTF8Lenient(mimeBytes)
    if mimeEntry.size > 4096 || mime != OMCSpec.mimeType { throw OMCError(.mimetype, "Not an .omc file: unexpected mimetype \"\(mime)\".") }
    if entries.first != mimeEntry || mimeEntry.offset != 38 { warnings.append("The mimetype entry is not first or has an extra field.") }

    guard let manifestEntry = byName["manifest.json"] else { throw OMCError(.manifest, "manifest.json is missing.") }
    if manifestEntry.size > OMCLimits.manifestBytes { throw OMCError(.limit, "manifest.json is larger than 16 MiB.") }
    let manifestBytes = [UInt8](try data(manifestEntry))
    // Strict UTF-8 (the reference decodes with `fatal: true`): decoding must not have replaced anything.
    let text = String(decoding: manifestBytes, as: UTF8.self)
    guard text.utf8.elementsEqual(manifestBytes) else { throw OMCError(.manifest, "manifest.json is not valid UTF-8.") }
    if text.unicodeScalars.first == "\u{FEFF}" { warnings.append("manifest.json starts with a byte-order mark.") }
    if jsonNestingDepth(manifestBytes) > OMCLimits.jsonDepth { throw OMCError(.limit, "manifest.json nests deeper than \(OMCLimits.jsonDepth) levels.") }
    let raw: JSONValue
    let dup: String?
    do {
        (raw, dup) = try parseJSONReportingDuplicates(text, maxDepth: OMCLimits.jsonDepth + 1)
    } catch {
        throw OMCError(.manifest, "manifest.json is not valid JSON.")
    }
    if let dup { warnings.append("manifest.json repeats the key \"\(dup)\" in one object.") }
    guard case .object(let top) = raw, jsTruthy(top["series"]), jsTruthy(top["chapter"]), let rawPages = top["pages"]?.arrayValue else {
        throw OMCError(.manifest, "manifest.json is incomplete.")
    }
    let versionValue = top["specVersion"] ?? .null
    let versionText = versionValue == .null ? "" : jsString(versionValue)
    let major = jsToNumber(String(versionText.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""))
    if major != 1 {
        throw OMCError(.version, "Format version \(versionValue == .null ? "(none)" : versionText) is not supported; this library reads 1.x.")
    }
    if rawPages.count > OMCLimits.pages { throw OMCError(.limit, "\(rawPages.count) pages; the limit is \(OMCLimits.pages).") }
    for (i, p) in rawPages.enumerated() {
        let bubbles = p.objectValue?["bubbles"]
        let n = bubbles?.arrayValue?.count ?? bubbles?.stringValue?.utf16.count ?? 0
        if n > OMCLimits.bubblesPerPage { throw OMCError(.limit, "Page \(i + 1) has more than \(OMCLimits.bubblesPerPage) bubbles.") }
    }
    var manifest = normalizeManifest(OMCManifest(json: raw))

    func present(_ p: String?) -> Bool {
        guard let p, !p.isEmpty else { return false }
        return isValidEntryName(p) && byName[p] != nil
    }

    var images: [String: ImageInfo] = [:]
    @discardableResult
    func checkImage(_ path: String, _ what: String) throws -> ImageInfo {
        let entry = byName[path]!
        guard let info = try imageInfo(LazyEntryBytes(source: source, entry: entry)) else {
            throw OMCError(.image, "\(what) \(path) is not a WebP, PNG or JPEG image.")
        }
        if info.width > OMCLimits.imageSide || info.height > OMCLimits.imageSide || info.width * info.height > OMCLimits.imagePixels {
            throw OMCError(.limit, "\(what) \(path) is \(info.width)×\(info.height) px, over the image limit.")
        }
        if info.animated { warnings.append("\(path) is animated; only its first frame is shown.") }
        images[path] = info
        return info
    }

    for (i, p) in manifest.pages.enumerated() {
        if !isValidEntryName(p.imagePath) { throw OMCError(.entryName, "Page \(i + 1) has an invalid image path \"\(p.imagePath)\".") }
        if byName[p.imagePath] == nil { throw OMCError(.missingImage, "Page \(i + 1): \(p.imagePath) is missing from the archive.") }
        let info = try images[p.imagePath] ?? checkImage(p.imagePath, "Page \(i + 1)")
        let ratio = p.width / p.height
        if p.width > 0 && p.height > 0 && Swift.abs(ratio - Double(info.width) / Double(info.height)) / ratio > 0.01 {
            warnings.append("Page \(i + 1): the image is \(info.width)×\(info.height) but the manifest says \(jsNumber(p.width))×\(jsNumber(p.height)); the aspect ratios differ.")
        }
    }
    if let cover = manifest.series.coverPath, !cover.isEmpty {
        if !present(cover) {
            warnings.append("Series cover \(cover) is missing.")
            manifest.series.coverPath = nil
        } else {
            try checkImage(cover, "Series cover")
        }
    }
    if let cover = manifest.chapter.coverPath, !cover.isEmpty {
        if !present(cover) {
            warnings.append("Chapter cover \(cover) is missing.")
            manifest.chapter.coverPath = nil
        } else {
            try checkImage(cover, "Chapter cover")
        }
    }
    for p in manifest.pages.indices {
        for j in manifest.pages[p].bubbles.indices {
            guard let patch = manifest.pages[p].bubbles[j].patchPath, !patch.isEmpty else { continue }
            if !present(patch) {
                warnings.append("Patch \(patch) is missing; that mask falls back to a fill.")
                manifest.pages[p].bubbles[j].patchPath = nil
                if manifest.pages[p].bubbles[j].maskMode == .patch { manifest.pages[p].bubbles[j].maskMode = .fill }
            } else {
                try checkImage(patch, "Patch")
            }
        }
    }
    var fonts: [OMCFont] = []
    for f in manifest.fonts {
        if !present(f.filePath) {
            warnings.append("Font \"\(f.id)\" (\(f.filePath)) is missing; a system font is used.")
            continue
        }
        let e = byName[f.filePath]!
        if e.size > OMCLimits.fontBytes {
            warnings.append("Font \"\(f.id)\" is larger than 32 MiB; dropped.")
            continue
        }
        if !fontMagicMatches(f.format, try source.read(at: e.offset, count: Swift.min(e.size, 4))) {
            warnings.append("Font \"\(f.id)\" does not match its declared format; dropped.")
            continue
        }
        fonts.append(f)
    }
    manifest.fonts = fonts
    // Problems a writer must not make but a reader tolerates (spec §7.1): reported, never fatal.
    for issue in validateManifest(manifest) { warnings.append("manifest\(issue.path): \(issue.message)") }
    return OMCFile(source: source, manifest: manifest, entries: entries, images: images, warnings: warnings)
}

/// ``readOMC(_:)`` for bytes in memory.
public func readOMC(data: Data) throws -> OMCFile {
    try readOMC(DataByteSource(data))
}

/// ``readOMC(_:)`` for a file on disk, read in place (the file is not loaded whole).
public func readOMC(contentsOf url: URL) throws -> OMCFile {
    try readOMC(FileByteSource(url: url))
}

extension OMCFile {
    /// Opens a chapter from bytes in memory. See ``readOMC(_:)``.
    public convenience init(data: Data) throws {
        let f = try readOMC(data: data)
        self.init(source: f.source, manifest: f.manifest, entries: f.entries, images: f.images, warnings: f.warnings)
    }

    /// Opens a chapter from a file on disk, read in place. See ``readOMC(_:)``.
    public convenience init(contentsOf url: URL) throws {
        let f = try readOMC(contentsOf: url)
        self.init(source: f.source, manifest: f.manifest, entries: f.entries, images: f.images, warnings: f.warnings)
    }
}

/// Options of ``writeOMC(_:files:options:)``.
public struct WriteOptions: Sendable {
    /// Fill `requires` from what the tracks use (default true).
    public var autoRequires: Bool
    /// Write even when validation reports errors (default false).
    public var force: Bool
    /// Creates options.
    public init(autoRequires: Bool = true, force: Bool = false) {
        self.autoRequires = autoRequires
        self.force = force
    }
}

/// What ``writeOMC(_:files:options:)`` returns.
public struct WriteResult: Sendable {
    /// The archive.
    public var bytes: Data
    /// Validation warnings (and errors, when `force` was set).
    public var issues: [Issue]
}

/// Packs a chapter into a conforming `.omc` archive: `mimetype` first, every entry STORE, then
/// `manifest.json`, then the files in the order the manifest references them, then any other
/// files in the order given. Throws ``OMCError`` with code `invalid` when the manifest has
/// errors or a referenced file is missing (unless `force`). The same input always gives the
/// same bytes.
public func writeOMC(_ manifest: OMCManifest, files: OrderedMap<Data>, options: WriteOptions = WriteOptions()) throws -> WriteResult {
    var m = manifest
    if m.specVersion.isEmpty { m.specVersion = OMCSpec.version }
    if options.autoRequires {
        let used = requiredFeatures(m)
        m.requires = used.isEmpty ? nil : used
    }
    var issues = validateManifest(m)
    let order = referencedPaths(m)
    for p in order where files[p] == nil {
        issues.append(Issue(level: .error, path: p, message: "is referenced by the manifest but was not given"))
    }
    for page in m.pages {
        guard let f = files[page.imagePath] else { continue }
        if let info = imageInfo(f) {
            if info.animated {
                issues.append(Issue(level: .error, path: page.imagePath, message: "is animated"))
            } else if info.width > OMCLimits.imageSide || info.height > OMCLimits.imageSide || info.width * info.height > OMCLimits.imagePixels {
                issues.append(Issue(level: .error, path: page.imagePath, message: "is over the image size limit"))
            }
        } else {
            issues.append(Issue(level: .error, path: page.imagePath, message: "is not a WebP, PNG or JPEG image"))
        }
    }
    for font in m.fonts {
        if let f = files[font.filePath], !fontMagicMatches(font.format, f) {
            issues.append(Issue(level: .error, path: font.filePath, message: "does not look like a \(font.format.rawValue) font"))
        }
    }
    let errors = issues.filter { $0.level == .error }
    if !errors.isEmpty && !options.force {
        throw OMCError(.invalid, "The chapter is not valid:\n" + errors.map { "\($0.path) \($0.message)" }.joined(separator: "\n"))
    }
    let json = Data(m.jsonText.utf8)
    if json.count > OMCLimits.manifestBytes { throw OMCError(.limit, "manifest.json would be larger than 16 MiB.") }
    let referenced = Set(order.map(ExactKey.init))
    let extra = files.keys.filter { !referenced.contains(ExactKey($0)) && $0 != "manifest.json" && $0 != "mimetype" }
    var entries: [(name: String, data: Data)] = [("manifest.json", json)]
    for p in order + extra { if let d = files[p] { entries.append((p, d)) } }
    return WriteResult(bytes: try writeZip(entries), issues: issues)
}

/// ``writeOMC(_:files:options:)`` with files in a dictionary. Files the manifest does not
/// reference are written in name order, so the output stays deterministic.
public func writeOMC(_ manifest: OMCManifest, files: [String: Data], options: WriteOptions = WriteOptions()) throws -> WriteResult {
    try writeOMC(manifest, files: OrderedMap(files.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }), options: options)
}
