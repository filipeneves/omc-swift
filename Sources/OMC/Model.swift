import Foundation

// The `.omc` manifest model, specification 1.0.0 (spec §2).
//
// All geometry is in the page's image space (spec §3): origin at the top-left of the stored
// image, x to the right, y downwards, one unit per pixel of `width` × `height`.
//
// Every type converts to and from ``JSONValue`` leniently, as a JavaScript reader would see the
// JSON: members it does not know are kept in `unknown` and written back (spec §7.2); a required
// number of the wrong type reads as NaN, so validation reports it; a required string of the
// wrong type reads as "".

/// An axis-aligned rectangle in image space.
public struct OMCRect: Hashable, Sendable {
    /// Left edge.
    public var x: Double
    /// Top edge.
    public var y: Double
    /// Width.
    public var w: Double
    /// Height.
    public var h: Double
    /// Creates a rectangle.
    public init(x: Double, y: Double, w: Double, h: Double) {
        self.x = x
        self.y = y
        self.w = w
        self.h = h
    }
}

/// A point in image space.
public struct OMCPoint: Hashable, Sendable {
    /// Horizontal position.
    public var x: Double
    /// Vertical position.
    public var y: Double
    /// Creates a point.
    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }
}

/// An outline drawn behind the glyphs; `width` is in image pixels.
public struct TextStroke: Hashable, Sendable {
    /// `#RRGGBB` or `#RRGGBBAA`.
    public var color: String
    /// Visible outline width in image pixels.
    public var width: Double
    /// Members this library does not know (spec §7.2).
    public var unknown: OrderedMap<JSONValue>
    /// Creates a stroke.
    public init(color: String, width: Double, unknown: OrderedMap<JSONValue> = [:]) {
        self.color = color
        self.width = width
        self.unknown = unknown
    }
}

/// The series a chapter belongs to (spec §2).
public struct OMCSeries: Hashable, Sendable {
    /// Stable, URL-safe id shared by every chapter of the series.
    public var id: String
    /// Title in the reader's script.
    public var title: String
    /// Title in the original script, or "".
    public var originalTitle: String
    /// Writer, or "".
    public var author: String
    /// Artist, or "".
    public var artist: String
    /// Publisher, or "".
    public var publisher: String
    /// Free-form genres.
    public var genres: [String]
    /// Short description, or "".
    public var synopsis: String
    /// Page order and panel flow.
    public var readingDirection: ReadingDirection
    /// Series cover image path, if any.
    public var coverPath: String?
    /// Members this library does not know (spec §7.2).
    public var unknown: OrderedMap<JSONValue>

    /// Creates a series.
    public init(id: String = "", title: String = "", originalTitle: String = "", author: String = "", artist: String = "",
                publisher: String = "", genres: [String] = [], synopsis: String = "", readingDirection: ReadingDirection = .rtl,
                coverPath: String? = nil, unknown: OrderedMap<JSONValue> = [:]) {
        self.id = id
        self.title = title
        self.originalTitle = originalTitle
        self.author = author
        self.artist = artist
        self.publisher = publisher
        self.genres = genres
        self.synopsis = synopsis
        self.readingDirection = readingDirection
        self.coverPath = coverPath
        self.unknown = unknown
    }
}

/// The chapter itself and its language tracks (spec §2).
public struct OMCChapter: Hashable, Sendable {
    /// Fractional numbers (10.5) are allowed.
    public var number: Double
    /// Volume number, if any.
    public var volume: Double?
    /// Chapter title, or "".
    public var title: String
    /// ISO-8601 date or "".
    public var releaseDate: String
    /// Chapter cover image path, if any.
    public var coverPath: String?
    /// Must appear in `availableLanguages`.
    public var defaultLanguage: String
    /// The typeset language tracks (BCP 47 tags).
    public var availableLanguages: [String]
    /// Language of the original lettering (spec §2.2).
    public var sourceLanguage: String?
    /// Whether the first page stands alone in a two-page view (spec §2.4). Absent means `alone`.
    public var spreadStart: SpreadStart?
    /// Members this library does not know (spec §7.2).
    public var unknown: OrderedMap<JSONValue>

    /// Creates a chapter.
    public init(number: Double = 1, volume: Double? = nil, title: String = "", releaseDate: String = "", coverPath: String? = nil,
                defaultLanguage: String = "", availableLanguages: [String] = [], sourceLanguage: String? = nil,
                spreadStart: SpreadStart? = nil, unknown: OrderedMap<JSONValue> = [:]) {
        self.number = number
        self.volume = volume
        self.title = title
        self.releaseDate = releaseDate
        self.coverPath = coverPath
        self.defaultLanguage = defaultLanguage
        self.availableLanguages = availableLanguages
        self.sourceLanguage = sourceLanguage
        self.spreadStart = spreadStart
        self.unknown = unknown
    }
}

/// An embedded font (spec §2, §5.2).
public struct OMCFont: Hashable, Sendable {
    /// Id that bubbles refer to in `fontId` and `fontIds`.
    public var id: String
    /// Display name.
    public var name: String
    /// The bubbles the font is meant for.
    public var role: FontRole
    /// Empty means any language; `pt` covers `pt-BR` (spec §5.2).
    public var langCodes: [String]
    /// Path of the font file inside the archive.
    public var filePath: String
    /// The file's format.
    public var format: FontFormat
    /// Members this library does not know (spec §7.2).
    public var unknown: OrderedMap<JSONValue>

    /// Creates a font entry.
    public init(id: String, name: String = "", role: FontRole = .general, langCodes: [String] = [], filePath: String = "",
                format: FontFormat = .woff2, unknown: OrderedMap<JSONValue> = [:]) {
        self.id = id
        self.name = name
        self.role = role
        self.langCodes = langCodes
        self.filePath = filePath
        self.format = format
        self.unknown = unknown
    }
}

/// A balloon, caption or sound effect: its mask, its lettering per track, and its notes (spec §2).
public struct OMCBubble: Hashable, Sendable {
    /// Id, unique within the page.
    public var id: String
    /// 1-based reading order within the page.
    public var order: Int
    /// What the bubble is; picks the default style.
    public var role: BubbleRole
    /// Mask outline shape.
    public var shape: BubbleShape
    /// Mask box in image space. For polygons, the bounding box of `points`.
    public var x: Double
    /// Top of the mask box.
    public var y: Double
    /// Width of the mask box.
    public var w: Double
    /// Height of the mask box.
    public var h: Double
    /// `#RRGGBB` or `#RRGGBBAA`.
    public var fillColor: String
    /// Font for every track, unless `fontIds` names one.
    public var fontId: String?
    /// Em size in image pixels: the largest size layout may use (spec §5.5).
    public var fontSize: Double
    /// Horizontal alignment of lines (spec §5.4).
    public var align: TextAlign
    /// Typeset text per language track.
    public var translations: OrderedMap<String>
    /// Translator notes per language track.
    public var notes: OrderedMap<String>
    /// Transcription of the original lettering; never drawn in a track (spec §2.2).
    public var sourceText: String?
    /// Soft mask edge in image pixels.
    public var feather: Double?
    /// Polygon outline, absolute image-space points (at least three).
    public var points: [OMCPoint]?
    /// How the mask is painted; nil means `fill`.
    public var maskMode: MaskMode?
    /// Patch image path for maskMode `patch`.
    public var patchPath: String?
    /// Degrees, clockwise, about the centre of the text box.
    public var rotation: Double?
    /// Outline drawn behind the glyphs.
    public var stroke: TextStroke?
    /// Font per language track, overriding `fontId`.
    public var fontIds: OrderedMap<String>?
    /// Absent means `translated`.
    public var review: OrderedMap<ReviewState>?
    /// Writing mode; nil means `auto`.
    public var writingMode: WritingMode?
    /// `#RRGGBB`; absent means black or white by contrast with `fillColor`.
    public var textColor: String?
    /// Explicit text area in image space (spec §5.1).
    public var textBox: OMCRect?
    /// Members this library does not know (spec §7.2).
    public var unknown: OrderedMap<JSONValue>

    /// Creates a bubble.
    public init(id: String, order: Int = 1, role: BubbleRole = .dialogue, shape: BubbleShape = .ellipse,
                x: Double = 0, y: Double = 0, w: Double = 100, h: Double = 100, fillColor: String = "#FFFFFF",
                fontId: String? = nil, fontSize: Double = 20, align: TextAlign = .center,
                translations: OrderedMap<String> = [:], notes: OrderedMap<String> = [:], sourceText: String? = nil,
                feather: Double? = nil, points: [OMCPoint]? = nil, maskMode: MaskMode? = nil, patchPath: String? = nil,
                rotation: Double? = nil, stroke: TextStroke? = nil, fontIds: OrderedMap<String>? = nil,
                review: OrderedMap<ReviewState>? = nil, writingMode: WritingMode? = nil, textColor: String? = nil,
                textBox: OMCRect? = nil, unknown: OrderedMap<JSONValue> = [:]) {
        self.id = id
        self.order = order
        self.role = role
        self.shape = shape
        self.x = x
        self.y = y
        self.w = w
        self.h = h
        self.fillColor = fillColor
        self.fontId = fontId
        self.fontSize = fontSize
        self.align = align
        self.translations = translations
        self.notes = notes
        self.sourceText = sourceText
        self.feather = feather
        self.points = points
        self.maskMode = maskMode
        self.patchPath = patchPath
        self.rotation = rotation
        self.stroke = stroke
        self.fontIds = fontIds
        self.review = review
        self.writingMode = writingMode
        self.textColor = textColor
        self.textBox = textBox
        self.unknown = unknown
    }
}

/// One page image and its bubbles (spec §2, §3).
public struct OMCPage: Hashable, Sendable {
    /// 1-based position in `pages`. Readers order by the array, not by this.
    public var index: Int
    /// Path of the page image inside the archive.
    public var imagePath: String
    /// Width of image space (normally the image's pixel width).
    public var width: Double
    /// Height of image space (normally the image's pixel height).
    public var height: Double
    /// A double page stored as one image.
    public var isSpread: Bool
    /// The page is greyscale artwork.
    public var grayscale: Bool
    /// Bubbles of the page.
    public var bubbles: [OMCBubble]
    /// Members this library does not know (spec §7.2).
    public var unknown: OrderedMap<JSONValue>

    /// Creates a page.
    public init(index: Int, imagePath: String, width: Double, height: Double, isSpread: Bool = false, grayscale: Bool = false,
                bubbles: [OMCBubble] = [], unknown: OrderedMap<JSONValue> = [:]) {
        self.index = index
        self.imagePath = imagePath
        self.width = width
        self.height = height
        self.isSpread = isSpread
        self.grayscale = grayscale
        self.bubbles = bubbles
        self.unknown = unknown
    }
}

/// A named lettering preset for editors. Readers ignore it.
public struct OMCStyle: Hashable, Sendable {
    /// Style id.
    public var id: String
    /// Display name.
    public var name: String
    /// Bubble role it is meant for.
    public var role: BubbleRole
    /// Font id.
    public var fontId: String?
    /// Em size in image pixels.
    public var fontSize: Double
    /// Line alignment.
    public var align: TextAlign
    /// Mask colour.
    public var fillColor: String
    /// Mask mode.
    public var maskMode: MaskMode?
    /// Soft mask edge in image pixels.
    public var feather: Double?
    /// Text outline.
    public var stroke: TextStroke?
    /// Members this library does not know (spec §7.2).
    public var unknown: OrderedMap<JSONValue>

    /// Creates a style.
    public init(id: String, name: String = "", role: BubbleRole = .dialogue, fontId: String? = nil, fontSize: Double = 20,
                align: TextAlign = .center, fillColor: String = "#FFFFFF", maskMode: MaskMode? = nil, feather: Double? = nil,
                stroke: TextStroke? = nil, unknown: OrderedMap<JSONValue> = [:]) {
        self.id = id
        self.name = name
        self.role = role
        self.fontId = fontId
        self.fontSize = fontSize
        self.align = align
        self.fillColor = fillColor
        self.maskMode = maskMode
        self.feather = feather
        self.stroke = stroke
        self.unknown = unknown
    }
}

/// One credit line (spec §6).
public struct OMCCredit: Hashable, Sendable {
    /// What the person did.
    public var role: CreditRole
    /// Name as credited.
    public var name: String
    /// The track the work applies to; nil means the whole chapter.
    public var language: String?
    /// Members this library does not know (spec §7.2).
    public var unknown: OrderedMap<JSONValue>

    /// Creates a credit.
    public init(role: CreditRole, name: String, language: String? = nil, unknown: OrderedMap<JSONValue> = [:]) {
        self.role = role
        self.name = name
        self.language = language
        self.unknown = unknown
    }
}

/// Who holds the rights to something, and under which licence (spec §6).
public struct OMCRightsEntry: Hashable, Sendable {
    /// Who holds the rights.
    public var holder: String
    /// SPDX expression or short free text; nil means none stated.
    public var license: String?
    /// Members this library does not know (spec §7.2).
    public var unknown: OrderedMap<JSONValue>

    /// Creates a rights entry.
    public init(holder: String, license: String? = nil, unknown: OrderedMap<JSONValue> = [:]) {
        self.holder = holder
        self.license = license
        self.unknown = unknown
    }
}

/// Rights to the artwork and to each translation (spec §6).
public struct OMCRights: Hashable, Sendable {
    /// Rights to the artwork.
    public var artwork: OMCRightsEntry?
    /// Rights to each translation, by language track.
    public var translations: OrderedMap<OMCRightsEntry>?
    /// Members this library does not know (spec §7.2).
    public var unknown: OrderedMap<JSONValue>

    /// Creates rights.
    public init(artwork: OMCRightsEntry? = nil, translations: OrderedMap<OMCRightsEntry>? = nil, unknown: OrderedMap<JSONValue> = [:]) {
        self.artwork = artwork
        self.translations = translations
        self.unknown = unknown
    }
}

/// The whole `manifest.json` (spec §2).
public struct OMCManifest: Hashable, Sendable {
    /// Spec version the file was written for (`major.minor.patch`).
    public var specVersion: String
    /// The series.
    public var series: OMCSeries
    /// The chapter.
    public var chapter: OMCChapter
    /// Embedded fonts.
    public var fonts: [OMCFont]
    /// Pages in reading order.
    public var pages: [OMCPage]
    /// Lettering presets for editors.
    public var styles: [OMCStyle]?
    /// Features a reader must support to show the chapter (spec §7.3).
    public var requires: [OMCFeature]?
    /// Credits (spec §6).
    public var credits: [OMCCredit]?
    /// Rights (spec §6).
    public var rights: OMCRights?
    /// Members this library does not know (spec §7.2).
    public var unknown: OrderedMap<JSONValue>

    /// Creates a manifest.
    public init(specVersion: String = OMCSpec.version, series: OMCSeries, chapter: OMCChapter, fonts: [OMCFont] = [],
                pages: [OMCPage], styles: [OMCStyle]? = nil, requires: [OMCFeature]? = nil, credits: [OMCCredit]? = nil,
                rights: OMCRights? = nil, unknown: OrderedMap<JSONValue> = [:]) {
        self.specVersion = specVersion
        self.series = series
        self.chapter = chapter
        self.fonts = fonts
        self.pages = pages
        self.styles = styles
        self.requires = requires
        self.credits = credits
        self.rights = rights
        self.unknown = unknown
    }
}

// MARK: - JSON conversion

/// Lenient member access on a JSON object.
struct JSONObjectReader {
    let map: OrderedMap<JSONValue>

    init(_ value: JSONValue?) { map = value?.objectValue ?? [:] }

    func has(_ k: String) -> Bool { map.contains(k) }
    /// A string member, or "" when absent or not a string.
    func string(_ k: String) -> String { map[k]?.stringValue ?? "" }
    /// A string member, or nil when absent, null or not a string.
    func optString(_ k: String) -> String? { map[k]?.stringValue }
    /// A required number: NaN when absent or not a number.
    func number(_ k: String) -> Double { map[k]?.numberValue ?? .nan }
    /// An optional number: nil when absent, null or not a number.
    func optNumber(_ k: String) -> Double? { map[k]?.numberValue }
    /// An integer member (truncated); `fallback` when absent or not a finite number.
    func int(_ k: String, _ fallback: Int = 0) -> Int {
        guard let n = map[k]?.numberValue, n.isFinite, Swift.abs(n) < 9e15 else { return fallback }
        return Int(n)
    }
    /// JavaScript `!!value`.
    func truthy(_ k: String) -> Bool { jsTruthy(map[k]) }
    func strings(_ k: String) -> [String] { (map[k]?.arrayValue ?? []).compactMap(\.stringValue) }
    func stringMap(_ k: String) -> OrderedMap<String>? {
        guard let o = map[k]?.objectValue else { return nil }
        var out = OrderedMap<String>()
        for (key, v) in o { if let s = v.stringValue { out[key] = s } }
        return out
    }
    func objects(_ k: String) -> [JSONValue] { map[k]?.arrayValue ?? [] }
    func unknown(_ known: Set<String>) -> OrderedMap<JSONValue> { map.filter { k, _ in !known.contains(k) } }
    /// Members kept as unknown: those this library does not know, plus optional known members the
    /// typed model left out (an explicit `null`, a wrong type), so they are written back as they were.
    func unknown(_ known: Set<String>, absent: [(String, Bool)]) -> OrderedMap<JSONValue> {
        let keep = Set(absent.filter(\.1).map(\.0))
        return map.filter { k, _ in !known.contains(k) || keep.contains(k) }
    }
}

/// Builds a JSON object member by member.
struct JSONObjectWriter {
    var map = OrderedMap<JSONValue>()
    mutating func set(_ k: String, _ v: JSONValue) { map[k] = v }
    mutating func set(_ k: String, _ s: String) { map[k] = .string(s) }
    mutating func set(_ k: String, _ n: Double) { map[k] = .number(n) }
    mutating func set(_ k: String, _ b: Bool) { map[k] = .bool(b) }
    mutating func set(_ k: String, nullable s: String?) { map[k] = s.map(JSONValue.string) ?? .null }
    mutating func set(_ k: String, optional s: String?) { if let s { map[k] = .string(s) } }
    mutating func set(_ k: String, optional n: Double?) { if let n { map[k] = .number(n) } }
    mutating func set(_ k: String, optional v: JSONValue?) { if let v { map[k] = v } }
    mutating func set(_ k: String, strings: [String]) { map[k] = .array(strings.map(JSONValue.string)) }
    mutating func set(_ k: String, stringMap: OrderedMap<String>) { map[k] = .object(stringMap.mapValues(JSONValue.string)) }
    func finish(_ unknown: OrderedMap<JSONValue>) -> JSONValue {
        var out = map
        for (k, v) in unknown where !out.contains(k) { out[k] = v }
        return .object(out)
    }
}

/// A type that converts to and from JSON as the manifest stores it.
public protocol JSONConvertible {
    /// Reads the value leniently from JSON.
    init(json: JSONValue)
    /// The JSON form of the value.
    var json: JSONValue { get }
}

extension OMCRect: JSONConvertible {
    /// Reads the value leniently from JSON.
    public init(json: JSONValue) {
        let o = JSONObjectReader(json)
        self.init(x: o.number("x"), y: o.number("y"), w: o.number("w"), h: o.number("h"))
    }
    /// The JSON form of the value.
    public var json: JSONValue { .object(["x": .number(x), "y": .number(y), "w": .number(w), "h": .number(h)]) }
}

extension TextStroke: JSONConvertible {
    static let keys: Set<String> = ["color", "width"]
    /// Reads the value leniently from JSON.
    public init(json: JSONValue) {
        let o = JSONObjectReader(json)
        self.init(color: o.string("color"), width: o.number("width"), unknown: o.unknown(Self.keys))
    }
    /// The JSON form of the value.
    public var json: JSONValue {
        var w = JSONObjectWriter()
        w.set("color", color)
        w.set("width", width)
        return w.finish(unknown)
    }
}

extension OMCSeries: JSONConvertible {
    static let keys: Set<String> = ["id", "title", "originalTitle", "author", "artist", "publisher", "genres", "synopsis", "readingDirection", "coverPath"]
    /// Reads the value leniently from JSON.
    public init(json: JSONValue) {
        let o = JSONObjectReader(json)
        self.init(id: o.string("id"), title: o.string("title"), originalTitle: o.string("originalTitle"), author: o.string("author"),
                  artist: o.string("artist"), publisher: o.string("publisher"), genres: o.strings("genres"), synopsis: o.string("synopsis"),
                  readingDirection: ReadingDirection(rawValue: o.string("readingDirection")), coverPath: o.optString("coverPath"),
                  unknown: o.unknown(Self.keys))
    }
    /// The JSON form of the value.
    public var json: JSONValue {
        var w = JSONObjectWriter()
        w.set("id", id)
        w.set("title", title)
        w.set("originalTitle", originalTitle)
        w.set("author", author)
        w.set("artist", artist)
        w.set("publisher", publisher)
        w.set("genres", strings: genres)
        w.set("synopsis", synopsis)
        w.set("readingDirection", readingDirection.rawValue)
        w.set("coverPath", nullable: coverPath)
        return w.finish(unknown)
    }
}

extension OMCChapter: JSONConvertible {
    static let keys: Set<String> = ["number", "volume", "title", "releaseDate", "coverPath", "defaultLanguage", "availableLanguages", "sourceLanguage", "spreadStart"]
    /// Reads the value leniently from JSON.
    public init(json: JSONValue) {
        let o = JSONObjectReader(json)
        self.init(number: o.number("number"), volume: o.optNumber("volume"), title: o.string("title"), releaseDate: o.string("releaseDate"),
                  coverPath: o.optString("coverPath"), defaultLanguage: o.string("defaultLanguage"),
                  availableLanguages: o.strings("availableLanguages"), sourceLanguage: o.optString("sourceLanguage"),
                  spreadStart: o.optString("spreadStart").map(SpreadStart.init(rawValue:)), unknown: o.unknown(Self.keys))
        unknown = o.unknown(Self.keys, absent: [("sourceLanguage", sourceLanguage == nil), ("spreadStart", spreadStart == nil)])
    }
    /// The JSON form of the value.
    public var json: JSONValue {
        var w = JSONObjectWriter()
        w.set("number", number)
        w.set("volume", volume.map(JSONValue.number) ?? .null)
        w.set("title", title)
        w.set("releaseDate", releaseDate)
        w.set("coverPath", nullable: coverPath)
        w.set("defaultLanguage", defaultLanguage)
        w.set("availableLanguages", strings: availableLanguages)
        w.set("sourceLanguage", optional: sourceLanguage)
        w.set("spreadStart", optional: spreadStart?.rawValue)
        return w.finish(unknown)
    }
}

extension OMCFont: JSONConvertible {
    static let keys: Set<String> = ["id", "name", "role", "langCodes", "filePath", "format"]
    /// Reads the value leniently from JSON.
    public init(json: JSONValue) {
        let o = JSONObjectReader(json)
        self.init(id: o.string("id"), name: o.string("name"), role: FontRole(rawValue: o.string("role")), langCodes: o.strings("langCodes"),
                  filePath: o.string("filePath"), format: FontFormat(rawValue: o.string("format")), unknown: o.unknown(Self.keys))
    }
    /// The JSON form of the value.
    public var json: JSONValue {
        var w = JSONObjectWriter()
        w.set("id", id)
        w.set("name", name)
        w.set("role", role.rawValue)
        w.set("langCodes", strings: langCodes)
        w.set("filePath", filePath)
        w.set("format", format.rawValue)
        return w.finish(unknown)
    }
}

extension OMCBubble: JSONConvertible {
    static let keys: Set<String> = [
        "id", "order", "role", "shape", "x", "y", "w", "h", "fillColor", "fontId", "fontSize", "align", "translations", "notes",
        "sourceText", "feather", "points", "maskMode", "patchPath", "rotation", "stroke", "fontIds", "review", "writingMode",
        "textColor", "textBox",
    ]
    /// Reads the value leniently from JSON.
    public init(json: JSONValue) {
        let o = JSONObjectReader(json)
        var points: [OMCPoint]?
        if let arr = o.map["points"]?.arrayValue {
            points = arr.compactMap { p in
                guard let a = p.arrayValue, a.count >= 2, let x = a[0].numberValue, let y = a[1].numberValue else { return nil }
                return OMCPoint(x, y)
            }
        }
        var review: OrderedMap<ReviewState>?
        if let r = o.stringMap("review") { review = r.mapValues(ReviewState.init(rawValue:)) }
        self.init(id: o.string("id"), order: o.int("order"), role: BubbleRole(rawValue: o.string("role")),
                  shape: BubbleShape(rawValue: o.string("shape")), x: o.number("x"), y: o.number("y"), w: o.number("w"), h: o.number("h"),
                  fillColor: o.string("fillColor"), fontId: o.optString("fontId"), fontSize: o.number("fontSize"),
                  align: TextAlign(rawValue: o.string("align")), translations: o.stringMap("translations") ?? [:],
                  notes: o.stringMap("notes") ?? [:], sourceText: o.optString("sourceText"), feather: o.optNumber("feather"),
                  points: points, maskMode: o.optString("maskMode").map(MaskMode.init(rawValue:)), patchPath: o.optString("patchPath"),
                  rotation: o.optNumber("rotation"), stroke: o.map["stroke"].flatMap { $0.objectValue == nil ? nil : TextStroke(json: $0) },
                  fontIds: o.stringMap("fontIds"), review: review, writingMode: o.optString("writingMode").map(WritingMode.init(rawValue:)),
                  textColor: o.optString("textColor"), textBox: o.map["textBox"].flatMap { $0.objectValue == nil ? nil : OMCRect(json: $0) },
                  unknown: o.unknown(Self.keys))
        unknown = o.unknown(Self.keys, absent: [
            ("sourceText", sourceText == nil), ("feather", feather == nil), ("points", points == nil), ("maskMode", maskMode == nil),
            ("patchPath", patchPath == nil), ("rotation", rotation == nil), ("stroke", stroke == nil), ("fontIds", fontIds == nil),
            ("review", review == nil), ("writingMode", writingMode == nil), ("textColor", textColor == nil), ("textBox", textBox == nil),
        ])
    }
    /// The JSON form of the value.
    public var json: JSONValue {
        var out = JSONObjectWriter()
        out.set("id", id)
        out.set("order", Double(order))
        out.set("role", role.rawValue)
        out.set("shape", shape.rawValue)
        out.set("x", x)
        out.set("y", y)
        out.set("w", w)
        out.set("h", h)
        out.set("fillColor", fillColor)
        out.set("fontId", nullable: fontId)
        out.set("fontSize", fontSize)
        out.set("align", align.rawValue)
        out.set("translations", stringMap: translations)
        out.set("sourceText", optional: sourceText)
        out.set("notes", stringMap: notes)
        out.set("feather", optional: feather)
        if let points { out.set("points", .array(points.map { .array([.number($0.x), .number($0.y)]) })) }
        out.set("maskMode", optional: maskMode?.rawValue)
        out.set("patchPath", optional: patchPath)
        out.set("rotation", optional: rotation)
        out.set("stroke", optional: stroke?.json)
        if let fontIds { out.set("fontIds", stringMap: fontIds) }
        if let review { out.set("review", stringMap: review.mapValues(\.rawValue)) }
        out.set("writingMode", optional: writingMode?.rawValue)
        out.set("textColor", optional: textColor)
        out.set("textBox", optional: textBox?.json)
        return out.finish(unknown)
    }
}

extension OMCPage: JSONConvertible {
    static let keys: Set<String> = ["index", "imagePath", "width", "height", "isSpread", "grayscale", "bubbles"]
    /// Reads the value leniently from JSON.
    public init(json: JSONValue) {
        let o = JSONObjectReader(json)
        self.init(index: o.int("index"), imagePath: o.string("imagePath"), width: o.number("width"), height: o.number("height"),
                  isSpread: o.truthy("isSpread"), grayscale: o.truthy("grayscale"),
                  bubbles: o.objects("bubbles").map(OMCBubble.init(json:)), unknown: o.unknown(Self.keys))
    }
    /// The JSON form of the value.
    public var json: JSONValue {
        var w = JSONObjectWriter()
        w.set("index", Double(index))
        w.set("imagePath", imagePath)
        w.set("width", width)
        w.set("height", height)
        w.set("isSpread", isSpread)
        w.set("grayscale", grayscale)
        w.set("bubbles", .array(bubbles.map(\.json)))
        return w.finish(unknown)
    }
}

extension OMCStyle: JSONConvertible {
    static let keys: Set<String> = ["id", "name", "role", "fontId", "fontSize", "align", "fillColor", "maskMode", "feather", "stroke"]
    /// Reads the value leniently from JSON.
    public init(json: JSONValue) {
        let o = JSONObjectReader(json)
        self.init(id: o.string("id"), name: o.string("name"), role: BubbleRole(rawValue: o.string("role")), fontId: o.optString("fontId"),
                  fontSize: o.number("fontSize"), align: TextAlign(rawValue: o.string("align")), fillColor: o.string("fillColor"),
                  maskMode: o.optString("maskMode").map(MaskMode.init(rawValue:)), feather: o.optNumber("feather"),
                  stroke: o.map["stroke"].flatMap { $0.objectValue == nil ? nil : TextStroke(json: $0) }, unknown: o.unknown(Self.keys))
        unknown = o.unknown(Self.keys, absent: [("maskMode", maskMode == nil), ("feather", feather == nil), ("stroke", stroke == nil)])
    }
    /// The JSON form of the value.
    public var json: JSONValue {
        var w = JSONObjectWriter()
        w.set("id", id)
        w.set("name", name)
        w.set("role", role.rawValue)
        w.set("fontId", nullable: fontId)
        w.set("fontSize", fontSize)
        w.set("align", align.rawValue)
        w.set("fillColor", fillColor)
        w.set("maskMode", optional: maskMode?.rawValue)
        w.set("feather", optional: feather)
        w.set("stroke", optional: stroke?.json)
        return w.finish(unknown)
    }
}

extension OMCCredit: JSONConvertible {
    static let keys: Set<String> = ["role", "name", "language"]
    /// Reads the value leniently from JSON.
    public init(json: JSONValue) {
        let o = JSONObjectReader(json)
        self.init(role: CreditRole(rawValue: o.string("role")), name: o.string("name"), language: o.optString("language"), unknown: o.unknown(Self.keys))
        unknown = o.unknown(Self.keys, absent: [("language", language == nil)])
    }
    /// The JSON form of the value.
    public var json: JSONValue {
        var w = JSONObjectWriter()
        w.set("role", role.rawValue)
        w.set("name", name)
        w.set("language", optional: language)
        return w.finish(unknown)
    }
}

extension OMCRightsEntry: JSONConvertible {
    static let keys: Set<String> = ["holder", "license"]
    /// Reads the value leniently from JSON.
    public init(json: JSONValue) {
        let o = JSONObjectReader(json)
        self.init(holder: o.string("holder"), license: o.optString("license"), unknown: o.unknown(Self.keys))
    }
    /// The JSON form of the value.
    public var json: JSONValue {
        var w = JSONObjectWriter()
        w.set("holder", holder)
        w.set("license", nullable: license)
        return w.finish(unknown)
    }
}

extension OMCRights: JSONConvertible {
    static let keys: Set<String> = ["artwork", "translations"]
    /// Reads the value leniently from JSON.
    public init(json: JSONValue) {
        let o = JSONObjectReader(json)
        var translations: OrderedMap<OMCRightsEntry>?
        if let t = o.map["translations"]?.objectValue {
            translations = t.filter { _, v in v.objectValue != nil }.mapValues(OMCRightsEntry.init(json:))
        }
        self.init(artwork: o.map["artwork"].flatMap { $0.objectValue == nil ? nil : OMCRightsEntry(json: $0) },
                  translations: translations, unknown: o.unknown(Self.keys))
        unknown = o.unknown(Self.keys, absent: [("artwork", artwork == nil), ("translations", translations == nil)])
    }
    /// The JSON form of the value.
    public var json: JSONValue {
        var w = JSONObjectWriter()
        w.set("artwork", optional: artwork?.json)
        if let translations { w.set("translations", .object(translations.mapValues(\.json))) }
        return w.finish(unknown)
    }
}

extension OMCManifest: JSONConvertible {
    static let keys: Set<String> = ["specVersion", "series", "chapter", "fonts", "pages", "styles", "requires", "credits", "rights"]
    /// Reads the value leniently from JSON.
    public init(json: JSONValue) {
        let o = JSONObjectReader(json)
        var specVersion = ""
        if let v = o.map["specVersion"], v != .null { specVersion = jsString(v) }
        self.init(specVersion: specVersion, series: OMCSeries(json: o.map["series"] ?? .null), chapter: OMCChapter(json: o.map["chapter"] ?? .null),
                  fonts: o.objects("fonts").map(OMCFont.init(json:)), pages: o.objects("pages").map(OMCPage.init(json:)),
                  styles: o.map["styles"]?.arrayValue.map { $0.map(OMCStyle.init(json:)) },
                  requires: o.map["requires"]?.arrayValue.map { $0.compactMap(\.stringValue).map(OMCFeature.init(rawValue:)) },
                  credits: o.map["credits"]?.arrayValue.map { $0.map(OMCCredit.init(json:)) },
                  rights: o.map["rights"].flatMap { $0.objectValue == nil ? nil : OMCRights(json: $0) }, unknown: o.unknown(Self.keys))
        unknown = o.unknown(Self.keys, absent: [("styles", styles == nil), ("requires", requires == nil), ("credits", credits == nil), ("rights", rights == nil)])
    }
    /// The JSON form of the value.
    public var json: JSONValue {
        var w = JSONObjectWriter()
        w.set("specVersion", specVersion)
        w.set("series", series.json)
        w.set("chapter", chapter.json)
        w.set("fonts", .array(fonts.map(\.json)))
        w.set("pages", .array(pages.map(\.json)))
        if let styles { w.set("styles", .array(styles.map(\.json))) }
        if let requires { w.set("requires", strings: requires.map(\.rawValue)) }
        if let credits { w.set("credits", .array(credits.map(\.json))) }
        w.set("rights", optional: rights?.json)
        return w.finish(unknown)
    }

    /// Parses `manifest.json` text (leniently, as ``readOMC(_:)`` does, without its checks).
    public init(jsonText: String) throws {
        self.init(json: try parseJSON(jsonText))
    }

    /// The manifest as `manifest.json` text, as the writer stores it (two-space indent).
    public var jsonText: String { serializeJSON(json, indent: 2) }
}
