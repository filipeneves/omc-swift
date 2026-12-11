import Foundation

/// Thrown for every file the spec says a reader must reject (spec §7.1, §8), and by the writer.
///
/// `code` is stable, so apps can show their own messages; `message` is an English sentence.
public struct OMCError: Error, Hashable, Sendable, CustomStringConvertible, LocalizedError {
    /// Why a file was rejected. Raw values are the same strings as the JavaScript library's.
    public enum Code: String, Hashable, Sendable, CaseIterable {
        /// The file is not a ZIP archive.
        case notZip = "not-zip"
        /// The archive structure is damaged.
        case corrupt
        /// The archive uses ZIP64.
        case zip64
        /// A limit of spec §8.1 is exceeded.
        case limit
        /// An entry name, or a page image path, is unsafe, invalid or a duplicate.
        case entryName = "entry-name"
        /// An entry is encrypted.
        case encrypted
        /// An entry is a symbolic link.
        case symlink
        /// An entry is compressed (not STORE), or its sizes differ.
        case compressed
        /// An entry uses a data descriptor.
        case dataDescriptor = "data-descriptor"
        /// The `mimetype` entry is missing or wrong.
        case mimetype
        /// `manifest.json` is missing, is not valid JSON, or lacks `series`, `chapter` or `pages`.
        case manifest
        /// `specVersion` is not 1.x.
        case version
        /// A page image is missing from the archive.
        case missingImage = "missing-image"
        /// An image is not WebP, PNG or JPEG.
        case image
        /// The writer found errors, or a path is not in the archive.
        case invalid
    }

    /// The stable reason.
    public let code: Code
    /// A readable English description.
    public let message: String

    /// Creates an error.
    public init(_ code: Code, _ message: String) {
        self.code = code
        self.message = message
    }

    /// A readable form.
    public var description: String { "OMCError(\(code.rawValue)): \(message)" }
    /// The message.
    public var errorDescription: String? { message }
}
