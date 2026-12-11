import Foundation

/// Format identifiers of Open Manga Chapter.
public enum OMCSpec {
    /// The specification version this library implements and writes into new manifests.
    public static let version = "1.0.0"
    /// Contents of the `mimetype` entry, and the media type of `.omc` files.
    public static let mimeType = "application/vnd.open-manga-chapter+zip"
    /// File extension, without the dot.
    public static let fileExtension = "omc"
}

/// Resource limits (spec §8.1). Readers accept everything within them; writers stay within them.
public enum OMCLimits {
    /// Archive file size: 2 GiB.
    public static let archiveBytes = 2 * 1024 * 1024 * 1024
    /// Number of archive entries.
    public static let entries = 10_000
    /// Size of any single entry: 256 MiB.
    public static let entryBytes = 256 * 1024 * 1024
    /// Size of `manifest.json`: 16 MiB.
    public static let manifestBytes = 16 * 1024 * 1024
    /// Pages per chapter.
    public static let pages = 2_000
    /// Bubbles per page.
    public static let bubblesPerPage = 1_000
    /// Image side, in pixels.
    public static let imageSide = 16_384
    /// Image area, in pixels (100 megapixels).
    public static let imagePixels = 100_000_000
    /// Font file size: 32 MiB.
    public static let fontBytes = 32 * 1024 * 1024
    /// Entry name length, in bytes.
    public static let nameBytes = 255
    /// JSON nesting depth.
    public static let jsonDepth = 64
}

/// The pseudo-tracks of the rendering model (spec §4, §4.1).
public enum OMCTrack {
    /// The pseudo-track that shows the page images alone (spec §4).
    public static let raw = "raw"
    /// The learner view (spec §4.1). It is not a language track.
    public static let learner = "learner"
}
