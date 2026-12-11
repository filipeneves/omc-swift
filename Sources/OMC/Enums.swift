import Foundation

/// A string-valued manifest field with known values. Unknown values are kept as they are, so a
/// manifest round-trips and validation can report them (spec §7.2).
public protocol OMCStringValue: RawRepresentable, Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible
where RawValue == String {
    /// Creates a value from its string.
    init(rawValue: String)
    /// The values the specification defines.
    static var known: [Self] { get }
}

extension OMCStringValue {
    /// Creates a value from a string literal.
    public init(stringLiteral value: String) { self.init(rawValue: value) }
    /// The raw string.
    public var description: String { rawValue }
    /// Whether the specification defines this value.
    public var isKnown: Bool { Self.known.contains(self) }
}

/// Page order and panel flow: right to left (manga) or left to right.
public struct ReadingDirection: OMCStringValue {
    /// The string as written in the manifest.
    public let rawValue: String
    /// Wraps a string, known or not.
    public init(rawValue: String) { self.rawValue = rawValue }
    /// Right to left (manga).
    public static let rtl: Self = "rtl"
    /// Left to right.
    public static let ltr: Self = "ltr"
    /// Values the specification defines.
    public static let known: [Self] = [.rtl, .ltr]
}

/// Whether the first page stands alone in a two-page view (spec §2.4).
public struct SpreadStart: OMCStringValue {
    /// The string as written in the manifest.
    public let rawValue: String
    /// Wraps a string, known or not.
    public init(rawValue: String) { self.rawValue = rawValue }
    /// The first page is shown alone (default).
    public static let alone: Self = "alone"
    /// The first page is paired with the second.
    public static let paired: Self = "paired"
    /// Values the specification defines.
    public static let known: [Self] = [.alone, .paired]
}

/// What a bubble is; it picks the default font style (spec §5.2).
public struct BubbleRole: OMCStringValue {
    /// The string as written in the manifest.
    public let rawValue: String
    /// Wraps a string, known or not.
    public init(rawValue: String) { self.rawValue = rawValue }
    /// Speech.
    public static let dialogue: Self = "dialogue"
    /// Thought (italic outside CJK).
    public static let thought: Self = "thought"
    /// Captions.
    public static let narration: Self = "narration"
    /// Shouting (heavier, upper-cased).
    public static let shout: Self = "shout"
    /// Sound effects (heavier, upper-cased, letter-spaced).
    public static let sfx: Self = "sfx"
    /// Bubble roles (spec §2).
    public static let known: [Self] = [.dialogue, .thought, .narration, .shout, .sfx]
}

/// The bubbles a font is meant for; `general` means any role.
public struct FontRole: OMCStringValue {
    /// The string as written in the manifest.
    public let rawValue: String
    /// Wraps a string, known or not.
    public init(rawValue: String) { self.rawValue = rawValue }
    /// Any role.
    public static let general: Self = "general"
    /// Speech.
    public static let dialogue: Self = "dialogue"
    /// Thought.
    public static let thought: Self = "thought"
    /// Captions.
    public static let narration: Self = "narration"
    /// Shouting.
    public static let shout: Self = "shout"
    /// Sound effects.
    public static let sfx: Self = "sfx"
    /// Values the specification defines.
    public static let known: [Self] = [.general, .dialogue, .thought, .narration, .shout, .sfx]
}

/// Mask shape (spec §2).
public struct BubbleShape: OMCStringValue {
    /// The string as written in the manifest.
    public let rawValue: String
    /// Wraps a string, known or not.
    public init(rawValue: String) { self.rawValue = rawValue }
    /// The ellipse inscribed in the box.
    public static let ellipse: Self = "ellipse"
    /// The box itself.
    public static let rect: Self = "rect"
    /// The polygon through `points`.
    public static let polygon: Self = "polygon"
    /// Values the specification defines.
    public static let known: [Self] = [.ellipse, .rect, .polygon]
}

/// How the mask is painted before lettering: a fill colour, a patch image, or not at all (spec §4).
public struct MaskMode: OMCStringValue {
    /// The string as written in the manifest.
    public let rawValue: String
    /// Wraps a string, known or not.
    public init(rawValue: String) { self.rawValue = rawValue }
    /// Paint the mask with `fillColor`.
    public static let fill: Self = "fill"
    /// Draw `patchPath` clipped to the mask.
    public static let patch: Self = "patch"
    /// Leave the art untouched.
    public static let none: Self = "none"
    /// Values the specification defines.
    public static let known: [Self] = [.fill, .patch, .none]
}

/// Horizontal alignment of lines in the text box.
public struct TextAlign: OMCStringValue {
    /// The string as written in the manifest.
    public let rawValue: String
    /// Wraps a string, known or not.
    public init(rawValue: String) { self.rawValue = rawValue }
    /// Flush left (top, in vertical text).
    public static let left: Self = "left"
    /// Centred.
    public static let center: Self = "center"
    /// Flush right (bottom, in vertical text).
    public static let right: Self = "right"
    /// Values the specification defines.
    public static let known: [Self] = [.left, .center, .right]
}

/// Horizontal or vertical text; `auto` decides by language and shape (spec §5.4).
public struct WritingMode: OMCStringValue {
    /// The string as written in the manifest.
    public let rawValue: String
    /// Wraps a string, known or not.
    public init(rawValue: String) { self.rawValue = rawValue }
    /// Vertical for tall Japanese and Chinese bubbles, otherwise horizontal.
    public static let auto: Self = "auto"
    /// Always horizontal.
    public static let horizontal: Self = "horizontal"
    /// Always vertical.
    public static let vertical: Self = "vertical"
    /// Values the specification defines.
    public static let known: [Self] = [.auto, .horizontal, .vertical]
}

/// Editorial state of one bubble in one track; readers may mark drafts.
public struct ReviewState: OMCStringValue {
    /// The string as written in the manifest.
    public let rawValue: String
    /// Wraps a string, known or not.
    public init(rawValue: String) { self.rawValue = rawValue }
    /// Machine or unreviewed text.
    public static let draft: Self = "draft"
    /// Translated (the default).
    public static let translated: Self = "translated"
    /// Checked text.
    public static let proofread: Self = "proofread"
    /// Values the specification defines.
    public static let known: [Self] = [.draft, .translated, .proofread]
}

/// Embedded font formats (spec §1).
public struct FontFormat: OMCStringValue {
    /// The string as written in the manifest.
    public let rawValue: String
    /// Wraps a string, known or not.
    public init(rawValue: String) { self.rawValue = rawValue }
    /// TrueType.
    public static let ttf: Self = "ttf"
    /// OpenType (CFF).
    public static let otf: Self = "otf"
    /// WOFF 2.
    public static let woff2: Self = "woff2"
    /// Values the specification defines.
    public static let known: [Self] = [.ttf, .otf, .woff2]

    /// Media type of the format (`font/ttf`, `font/otf`, `font/woff2`), or nil for unknown ones.
    public var mimeType: String? {
        switch self {
        case .woff2: return "font/woff2"
        case .ttf: return "font/ttf"
        case .otf: return "font/otf"
        default: return nil
        }
    }
}

/// Names for ``OMCManifest/requires`` (spec §7.3).
public struct OMCFeature: OMCStringValue {
    /// The string as written in the manifest.
    public let rawValue: String
    /// Wraps a string, known or not.
    public init(rawValue: String) { self.rawValue = rawValue }
    /// A bubble has shape `polygon`.
    public static let polygon: Self = "polygon"
    /// A bubble has maskMode `patch`.
    public static let patch: Self = "patch"
    /// A bubble has a non-zero rotation.
    public static let rotation: Self = "rotation"
    /// A bubble has a stroke wider than 0.
    public static let stroke: Self = "stroke"
    /// A bubble has per-language `fontIds`.
    public static let fontIds: Self = "fontIds"
    /// A bubble has `textColor`.
    public static let textColor: Self = "textColor"
    /// A bubble has a writingMode other than auto.
    public static let writingMode: Self = "writingMode"
    /// A translation uses the markup of §2.1.
    public static let richText: Self = "richText"
    /// A bubble has `textBox`.
    public static let textBox: Self = "textBox"
    /// A translation uses ruby.
    public static let ruby: Self = "ruby"
    /// Feature names defined for `requires` (spec §7.3), in spec order.
    public static let known: [Self] = [.polygon, .patch, .rotation, .stroke, .fontIds, .textColor, .writingMode, .richText, .textBox, .ruby]
}

/// Who did what (spec §6). Unknown roles read as `other`.
public struct CreditRole: OMCStringValue {
    /// The string as written in the manifest.
    public let rawValue: String
    /// Wraps a string, known or not.
    public init(rawValue: String) { self.rawValue = rawValue }
    /// Wrote the story.
    public static let author: Self = "author"
    /// Drew the artwork.
    public static let artist: Self = "artist"
    /// Translated a track.
    public static let translator: Self = "translator"
    /// Proofread a track.
    public static let proofreader: Self = "proofreader"
    /// Edited a track.
    public static let editor: Self = "editor"
    /// Lettered a track.
    public static let letterer: Self = "letterer"
    /// Typeset a track.
    public static let typesetter: Self = "typesetter"
    /// Cleaned the artwork.
    public static let cleaner: Self = "cleaner"
    /// Redrew artwork under removed text.
    public static let redrawer: Self = "redrawer"
    /// Checked quality.
    public static let qualityChecker: Self = "qualityChecker"
    /// Published the chapter.
    public static let publisher: Self = "publisher"
    /// Anything else.
    public static let other: Self = "other"
    /// Credit roles (spec §6).
    public static let known: [Self] = [.author, .artist, .translator, .proofreader, .editor, .letterer, .typesetter, .cleaner, .redrawer, .qualityChecker, .publisher, .other]
}
