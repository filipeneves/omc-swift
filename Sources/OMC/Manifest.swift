import Foundation

// Manifest helpers: normalising, validating, tracks, spreads, fonts and geometry.

/// Fills defaults and applies the forward-compatibility rules of spec §7.2: an unknown shape
/// (or a polygon without three points) becomes `ellipse`, an unknown maskMode `fill`, an
/// unknown writingMode `auto`, an unknown bubble role `dialogue`, an unknown align `center` and
/// an unknown credit role `other`. Unknown members are kept. ``readOMC(_:)`` already does this.
public func normalizeManifest(_ input: OMCManifest) -> OMCManifest {
    var m = input
    for p in m.pages.indices {
        for j in m.pages[p].bubbles.indices {
            var b = m.pages[p].bubbles[j]
            if !b.shape.isKnown { b.shape = .ellipse }
            if b.shape == .polygon && !((b.points?.count ?? 0) >= 3) { b.shape = .ellipse }
            if let mode = b.maskMode, !mode.isKnown { b.maskMode = .fill }
            if b.maskMode == nil, b.unknown.contains("maskMode") {
                // An explicit null or a non-string value is an unknown mode too.
                b.unknown["maskMode"] = nil
                b.maskMode = .fill
            }
            if let mode = b.writingMode, !mode.isKnown { b.writingMode = .auto }
            if b.writingMode == nil, b.unknown.contains("writingMode") {
                b.unknown["writingMode"] = nil
                b.writingMode = .auto
            }
            if !b.role.isKnown { b.role = .dialogue }
            if !b.align.isKnown { b.align = .center }
            m.pages[p].bubbles[j] = b
        }
    }
    if let credits = m.credits {
        m.credits = credits.map { c in
            var c = c
            if !c.role.isKnown { c.role = .other }
            return c
        }
    }
    return m
}

/// A finding of ``validateManifest(_:)``.
public struct Issue: Hashable, Sendable, CustomStringConvertible {
    /// Errors break a rule writers must follow; warnings break a recommendation.
    public enum Level: String, Hashable, Sendable {
        /// A rule writers must follow is broken.
        case error
        /// A recommendation is not followed.
        case warning
    }
    /// How serious it is.
    public var level: Level
    /// Where in the manifest, as a JSON pointer (`/pages/0/bubbles/2/fontSize`).
    public var path: String
    /// What is wrong, in English.
    public var message: String
    /// Creates an issue.
    public init(level: Level, path: String, message: String) {
        self.level = level
        self.path = path
        self.message = message
    }
    /// A readable form.
    public var description: String { "\(level.rawValue) \(path) \(message)" }
}

// MARK: - Patterns

private func isASCIIAlpha(_ u: Unicode.Scalar) -> Bool { ("A"..."Z").contains(u) || ("a"..."z").contains(u) }
private func isASCIIDigit(_ u: Unicode.Scalar) -> Bool { ("0"..."9").contains(u) }
private func isHexDigit(_ u: Unicode.Scalar) -> Bool { isASCIIDigit(u) || ("a"..."f").contains(u) || ("A"..."F").contains(u) }

/// `^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$`
func isHexColor(_ s: String, allowAlpha: Bool = true) -> Bool {
    let u = Array(s.unicodeScalars)
    guard u.first == "#", u.count == 7 || (allowAlpha && u.count == 9) else { return false }
    return u.dropFirst().allSatisfy(isHexDigit)
}

/// `^[A-Za-z]{2,3}(-[A-Za-z0-9]{1,8})*$`: the BCP 47 shape the spec checks.
func isLanguageTag(_ s: String) -> Bool {
    let parts = s.split(separator: "-", omittingEmptySubsequences: false).map { Array($0.unicodeScalars) }
    guard let first = parts.first, (2...3).contains(first.count), first.allSatisfy(isASCIIAlpha) else { return false }
    for p in parts.dropFirst() {
        guard (1...8).contains(p.count), p.allSatisfy({ isASCIIAlpha($0) || isASCIIDigit($0) }) else { return false }
    }
    return true
}

/// `^1\.\d+\.\d+$`
private func isSpecVersion1(_ s: String) -> Bool {
    let parts = s.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 3, parts[0] == "1" else { return false }
    return parts.dropFirst().allSatisfy { !$0.isEmpty && $0.unicodeScalars.allSatisfy(isASCIIDigit) }
}

/// `^\d{4}-\d{2}-\d{2}$`
private func isISODate(_ s: String) -> Bool {
    let u = Array(s.unicodeScalars)
    guard u.count == 10, u[4] == "-", u[7] == "-" else { return false }
    return [0, 1, 2, 3, 5, 6, 8, 9].allSatisfy { isASCIIDigit(u[$0]) }
}

/// `^[A-Za-z0-9._-]+$`
private func isURLSafeId(_ s: String) -> Bool {
    !s.isEmpty && s.unicodeScalars.allSatisfy { isASCIIAlpha($0) || isASCIIDigit($0) || $0 == "." || $0 == "_" || $0 == "-" }
}

// MARK: - Validation

/// Checks a manifest against the writer rules of the spec. Errors are what a conforming
/// writer must not produce; warnings are SHOULDs and things readers tolerate. Does not look at
/// archive contents (see ``readOMC(_:)``, which does).
public func validateManifest(_ m: OMCManifest) -> [Issue] {
    var issues: [Issue] = []
    func err(_ path: String, _ message: String) { issues.append(Issue(level: .error, path: path, message: message)) }
    func warn(_ path: String, _ message: String) { issues.append(Issue(level: .warning, path: path, message: message)) }
    func path(_ p: String, _ v: String?, _ required: Bool) {
        guard let v else {
            if required { err(p, "is required") }
            return
        }
        if !isValidEntryName(v) { err(p, "\"\(v)\" is not a valid archive path") }
    }
    let num = { (v: Double) in v.isFinite }

    if !isSpecVersion1(m.specVersion) { err("/specVersion", "must be a 1.x.y version") }
    if jsTrim(m.series.title).isEmpty { warn("/series/title", "is empty") }
    if m.series.id.isEmpty || !isURLSafeId(m.series.id) { warn("/series/id", "should be a stable, URL-safe id") }
    if !m.series.readingDirection.isKnown { err("/series/readingDirection", "must be \"rtl\" or \"ltr\"") }
    path("/series/coverPath", m.series.coverPath, false)

    let ch = m.chapter
    if !num(ch.number) { err("/chapter/number", "must be a number") }
    if !ch.releaseDate.isEmpty && !isISODate(ch.releaseDate) { err("/chapter/releaseDate", "must be an ISO-8601 date or \"\"") }
    path("/chapter/coverPath", ch.coverPath, false)
    let langs = ch.availableLanguages
    for (i, l) in langs.enumerated() where !isLanguageTag(l) { err("/chapter/availableLanguages/\(i)", "\"\(l)\" is not a BCP 47 tag") }
    let lower = langs.map { $0.lowercased() }
    if Set(lower.map(ExactKey.init)).count != lower.count { err("/chapter/availableLanguages", "lists a language twice") }
    if !langs.isEmpty && !lower.contains(where: { exactEqual($0, ch.defaultLanguage.lowercased()) }) {
        err("/chapter/defaultLanguage", "must appear in availableLanguages")
    }
    if let s = ch.sourceLanguage, !s.isEmpty, !isLanguageTag(s) { err("/chapter/sourceLanguage", "is not a BCP 47 tag") }
    if let s = ch.spreadStart, !s.isKnown { warn("/chapter/spreadStart", "should be \"alone\" or \"paired\"") }
    if ch.spreadStart == nil, ch.unknown.contains("spreadStart") { warn("/chapter/spreadStart", "should be \"alone\" or \"paired\"") }

    var fontIds = Set<ExactKey>()
    for (i, f) in m.fonts.enumerated() {
        let p = "/fonts/\(i)"
        if f.id.isEmpty {
            err("\(p)/id", "is required")
        } else if fontIds.contains(ExactKey(f.id)) {
            err("\(p)/id", "duplicate font id \"\(f.id)\"")
        }
        fontIds.insert(ExactKey(f.id))
        if !f.format.isKnown { err("\(p)/format", "must be \"ttf\", \"otf\" or \"woff2\"") }
        path("\(p)/filePath", f.filePath, true)
    }

    if m.pages.isEmpty { err("/pages", "needs at least one page") }
    if m.pages.count > OMCLimits.pages { err("/pages", "has more than \(OMCLimits.pages) pages") }
    let known = Set(ch.availableLanguages.map { ExactKey($0.lowercased()) })
    var images = Set<ExactKey>()
    for (i, pg) in m.pages.enumerated() {
        let p = "/pages/\(i)"
        path("\(p)/imagePath", pg.imagePath, true)
        if images.contains(ExactKey(pg.imagePath)) { warn("\(p)/imagePath", "reuses the image of an earlier page") }
        images.insert(ExactKey(pg.imagePath))
        var orders = Set<Int>()
        if pg.index != i + 1 { warn("\(p)/index", "should be \(i + 1), its position in pages") }
        if !(num(pg.width) && pg.width > 0 && num(pg.height) && pg.height > 0) { err(p, "width and height must be positive numbers") }
        if pg.bubbles.count > OMCLimits.bubblesPerPage { err("\(p)/bubbles", "has more than \(OMCLimits.bubblesPerPage) bubbles") }
        var ids = Set<ExactKey>()
        for (j, b) in pg.bubbles.enumerated() {
            let q = "\(p)/bubbles/\(j)"
            if ids.contains(ExactKey(b.id)) { warn("\(q)/id", "duplicate bubble id \"\(b.id)\"") }
            ids.insert(ExactKey(b.id))
            if orders.contains(b.order) { warn("\(q)/order", "repeats the reading order \(b.order)") }
            orders.insert(b.order)
            if ![b.x, b.y, b.w, b.h].allSatisfy(num) {
                err(q, "x, y, w and h must be numbers")
            } else if b.w <= 0 || b.h <= 0 {
                warn(q, "has a non-positive size")
            } else if b.x < -1 || b.y < -1 || b.x + b.w > pg.width + 1 || b.y + b.h > pg.height + 1 {
                warn(q, "extends past the page edge")
            }
            if !num(b.fontSize) || b.fontSize <= 0 { err("\(q)/fontSize", "must be a positive number") }
            if !isHexColor(b.fillColor) { err("\(q)/fillColor", "must be #RRGGBB or #RRGGBBAA") }
            if let t = b.textColor, !isHexColor(t, allowAlpha: false) { err("\(q)/textColor", "must be #RRGGBB") }
            if b.textColor == nil, b.unknown.contains("textColor") { err("\(q)/textColor", "must be #RRGGBB") }
            if let s = b.stroke, !isHexColor(s.color) || !num(s.width) { err("\(q)/stroke", "needs a colour and a numeric width") }
            if let id = b.fontId, !id.isEmpty, !fontIds.contains(ExactKey(id)) { warn("\(q)/fontId", "names no font \"\(id)\"") }
            for (l, id) in b.fontIds ?? [:] where !fontIds.contains(ExactKey(id)) { warn("\(q)/fontIds/\(l)", "names no font \"\(id)\"") }
            if b.shape == .polygon {
                if let pts = b.points, pts.count >= 3 {
                    let xs = pts.map(\.x)
                    let ys = pts.map(\.y)
                    let near = { (a: Double, z: Double) in Swift.abs(a - z) <= 0.5 }
                    let minX = xs.reduce(Double.infinity, jsMin)
                    let minY = ys.reduce(Double.infinity, jsMin)
                    let maxX = xs.reduce(-Double.infinity, jsMax)
                    let maxY = ys.reduce(-Double.infinity, jsMax)
                    if !(near(b.x, minX) && near(b.y, minY) && near(b.x + b.w, maxX) && near(b.y + b.h, maxY)) {
                        err(q, "x/y/w/h must be the bounding box of points")
                    }
                    if b.textBox == nil { warn("\(q)/textBox", "polygon bubbles should set textBox (spec §5.1)") }
                } else {
                    err("\(q)/points", "a polygon needs at least three points")
                }
            }
            if b.maskMode == .patch {
                path("\(q)/patchPath", b.patchPath, true)
            } else if let pp = b.patchPath, !pp.isEmpty {
                path("\(q)/patchPath", pp, false)
            }
            if let t = b.textBox, !([t.x, t.y, t.w, t.h].allSatisfy(num) && t.w > 0 && t.h > 0) {
                err("\(q)/textBox", "needs finite x, y and positive w, h")
            }
            for (l, t) in b.translations {
                if !isLanguageTag(l) {
                    err("\(q)/translations/\(l)", "key is not a BCP 47 tag")
                } else if hasText(t) && !known.contains(ExactKey(l.lowercased())) {
                    warn("\(q)/translations/\(l)", "language is not in availableLanguages")
                }
                if t.unicodeScalars.contains("\r") { err("\(q)/translations/\(l)", "must not contain U+000D") }
            }
            if let s = b.sourceText, s.unicodeScalars.contains("\r") { err("\(q)/sourceText", "must not contain U+000D") }
        }
    }

    let used = requiredFeatures(m)
    for f in m.requires ?? [] {
        if !f.isKnown {
            warn("/requires", "needs \"\(f.rawValue)\", a feature this library does not know; the chapter may not display as intended")
        } else if !used.contains(f) {
            err("/requires", "lists \"\(f.rawValue)\", which the file does not use")
        }
    }
    for f in used where !(m.requires ?? []).contains(f) { warn("/requires", "should list \"\(f.rawValue)\"") }
    for (i, c) in (m.credits ?? []).enumerated() {
        if c.name.isEmpty { err("/credits/\(i)/name", "is required") }
        if !c.role.isKnown { warn("/credits/\(i)/role", "unknown role \"\(c.role.rawValue)\" is read as \"other\"") }
    }
    return issues
}

/// Features the language tracks use (spec §7.3), in spec order. `sourceText` does not count.
public func requiredFeatures(_ m: OMCManifest) -> [OMCFeature] {
    requiredFeatures(pages: m.pages)
}

/// Features the language tracks of these pages use (spec §7.3), in spec order.
public func requiredFeatures(pages: [OMCPage]) -> [OMCFeature] {
    var used = Set<OMCFeature>()
    for p in pages {
        for b in p.bubbles {
            if b.shape == .polygon { used.insert(.polygon) }
            if b.maskMode == .patch { used.insert(.patch) }
            if let r = b.rotation, r != 0, !r.isNaN { used.insert(.rotation) }
            if let s = b.stroke, s.width > 0 { used.insert(.stroke) }
            if let f = b.fontIds, !f.isEmpty { used.insert(.fontIds) }
            if let t = b.textColor, !t.isEmpty { used.insert(.textColor) }
            if b.textBox != nil { used.insert(.textBox) }
            if let w = b.writingMode, !w.rawValue.isEmpty, w != .auto { used.insert(.writingMode) }
            let texts = b.translations.values
            if texts.contains(where: hasMarkup) { used.insert(.richText) }
            if texts.contains(where: hasRuby) { used.insert(.ruby) }
        }
    }
    return OMCFeature.known.filter(used.contains)
}

/// Every archive path the manifest references, in this order: covers, fonts, then each page's
/// image and patches.
public func referencedPaths(_ m: OMCManifest) -> [String] {
    var out: [String] = []
    var seen = Set<ExactKey>()
    func add(_ p: String) { if seen.insert(ExactKey(p)).inserted { out.append(p) } }
    if let c = m.series.coverPath, !c.isEmpty { add(c) }
    if let c = m.chapter.coverPath, !c.isEmpty { add(c) }
    for f in m.fonts { add(f.filePath) }
    for p in m.pages {
        add(p.imagePath)
        for b in p.bubbles { if let pp = b.patchPath, !pp.isEmpty { add(pp) } }
    }
    return out
}

// MARK: - Tracks (spec §4)

/// The tracks a reader offers: `raw` first, then every typeset language. Add
/// ``OMCTrack/learner`` when ``hasLearnerView(_:)`` is true.
public func tracksOf(_ m: OMCManifest) -> [String] {
    [OMCTrack.raw] + m.chapter.availableLanguages
}

/// Whether the learner view (spec §4.1) has anything to show.
public func hasLearnerView(_ m: OMCManifest) -> Bool {
    m.pages.contains { $0.bubbles.contains { hasText($0.sourceText) } }
}

/// The text a bubble shows in a track, or nil when it is left as the page image shows it.
/// Only that language: never a substitute (spec §4). `learner` gives `sourceText` (spec §4.1).
public func letteringFor(_ b: OMCBubble, track: String) -> String? {
    if track == OMCTrack.raw { return nil }
    if track == OMCTrack.learner { return hasText(b.sourceText) ? b.sourceText : nil }
    if let exact = b.translations[track] { return hasText(exact) ? exact : nil }
    // Tags compare case-insensitively (spec §2.3).
    if let key = b.translations.key(matchingCaseInsensitive: track), let t = b.translations[key], hasText(t) { return t }
    return nil
}

/// The language used to lay out a track's text (the source language, or `und`, for the learner view).
public func layoutLanguage(_ m: OMCManifest, track: String) -> String {
    if track == OMCTrack.learner {
        if let s = m.chapter.sourceLanguage, !s.isEmpty { return s }
        return "und"
    }
    return track
}

/// Bubbles in ascending reading order (stable).
public func sortedBubbles(_ page: OMCPage) -> [OMCBubble] {
    stableSorted(page.bubbles) { $0.order < $1.order }
}

/// Credits that apply to a track: chapter-wide ones and those for that language (spec §6).
public func creditsFor(_ m: OMCManifest, track: String) -> [OMCCredit] {
    (m.credits ?? []).filter { c in
        guard let l = c.language, !l.isEmpty else { return true }
        return exactEqual(l.lowercased(), track.lowercased())
    }
}

// MARK: - Spreads (spec §2.4)

/// One view of a two-page layout (spec §2.4); see ``spreadsOf(_:)``.
public struct Spread: Hashable, Sendable {
    /// Page indices (0-based) in reading order: one page, or two.
    public var pages: [Int]
    /// Page index shown on the left; nil for a single page.
    public var left: Int?
    /// Page index shown on the right; nil for a single page.
    public var right: Int?
    /// Creates a spread.
    public init(pages: [Int], left: Int?, right: Int?) {
        self.pages = pages
        self.left = left
        self.right = right
    }
}

/// A stable key for a chapter, for saving reading progress or bookmarks: series id (or title),
/// volume and number. The same key the desktop reader uses, so they stay comparable.
public func chapterKey(_ m: OMCManifest) -> String {
    chapterKey(series: m.series, chapter: m.chapter)
}

/// ``chapterKey(_:)`` from the series and chapter alone.
public func chapterKey(series: OMCSeries, chapter: OMCChapter) -> String {
    let s = !series.id.isEmpty ? series.id : !series.title.isEmpty ? series.title : "untitled"
    return "\(s)#\(chapter.volume.map(jsNumber) ?? "")#\(jsNumber(chapter.number))"
}

/// Groups pages for a two-page view: spread pages stand alone, the first page stands alone
/// unless `spreadStart` is `paired`, the rest pair in order. `readingDirection` decides sides.
public func spreadsOf(_ m: OMCManifest) -> [Spread] {
    let rtl = m.series.readingDirection == .rtl
    var out: [Spread] = []
    var i = 0
    let n = m.pages.count
    if n > 0 && m.chapter.spreadStart != .paired {
        out.append(Spread(pages: [i], left: nil, right: nil))
        i += 1
    }
    while i < n {
        if m.pages[i].isSpread || i + 1 >= n || m.pages[i + 1].isSpread {
            out.append(Spread(pages: [i], left: nil, right: nil))
            i += 1
            continue
        }
        out.append(Spread(pages: [i, i + 1], left: rtl ? i + 1 : i, right: rtl ? i : i + 1))
        i += 2
    }
    return out
}

// MARK: - Fonts (spec §5.2)

private func primarySubtag(_ lang: String) -> String {
    String(lang.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).first ?? "").lowercased()
}

/// Whether a language tag is Chinese, Japanese or Korean (spec §5.3 line breaking).
public func isCJK(_ lang: String) -> Bool {
    ["ja", "zh", "ko"].contains(primarySubtag(lang))
}

/// True when the font declares no languages, the exact tag, or the tag's primary subtag.
public func fontCovers(_ langCodes: [String], _ lang: String) -> Bool {
    if langCodes.isEmpty { return true }
    let want = lang.lowercased()
    let base = primarySubtag(lang)
    return langCodes.contains { c in
        let have = c.lowercased()
        return exactEqual(have, want) || exactEqual(have, base)
    }
}

/// `fontCovers(_:_:)` for a font entry.
public func fontCovers(_ f: OMCFont, _ lang: String) -> Bool { fontCovers(f.langCodes, lang) }

/// `fontIds[L]` → `fontId` → a font of the bubble's role covering L → a `general` font covering L → nil.
public func resolveFontId(_ b: OMCBubble, lang: String, fonts: [OMCFont]) -> String? {
    resolveFontId(fontId: b.fontId, fontIds: b.fontIds, role: b.role, lang: lang, fonts: fonts)
}

/// ``resolveFontId(_:lang:fonts:)`` from the bubble members it uses.
public func resolveFontId(fontId: String?, fontIds: OrderedMap<String>?, role: BubbleRole, lang: String, fonts: [OMCFont]) -> String? {
    func known(_ id: String?) -> String? {
        guard let id, !id.isEmpty, fonts.contains(where: { exactEqual($0.id, id) }) else { return nil }
        return id
    }
    let exactKey = fontIds?.key(matchingCaseInsensitive: lang)
    return known(exactKey.flatMap { fontIds?[$0] })
        ?? known(fontId)
        ?? fonts.first(where: { $0.role.rawValue == role.rawValue && fontCovers($0, lang) })?.id
        ?? fonts.first(where: { $0.role == .general && fontCovers($0, lang) })?.id
}

private let fallbackStacks: [String: String] = [
    "ja": "\"Hiragino Sans\", \"Yu Gothic\", \"Noto Sans JP\", \"Noto Sans CJK JP\", Meiryo, sans-serif",
    "zh": "\"PingFang SC\", \"Microsoft YaHei\", \"Noto Sans SC\", \"Noto Sans CJK SC\", sans-serif",
    "ko": "\"Apple SD Gothic Neo\", \"Malgun Gothic\", \"Noto Sans KR\", \"Noto Sans CJK KR\", sans-serif",
    "latin": "\"Comic Neue\", \"Comic Sans MS\", \"Segoe UI\", Roboto, \"Helvetica Neue\", sans-serif",
]

/// A system font stack suitable for a language, as a CSS `font-family` list (the same as the
/// JavaScript library's). Native renderers map it to platform fonts.
public func fallbackFonts(_ lang: String) -> String {
    fallbackStacks[primarySubtag(lang)] ?? fallbackStacks["latin"]!
}

// MARK: - Colour and geometry

/// WCAG 2 relative luminance of `#RRGGBB[AA]` (alpha ignored). Unparsable colours read as white.
public func luminance(_ hex: String) -> Double {
    var u = Array(jsTrim(hex).unicodeScalars)
    if u.first == "#" { u.removeFirst() }
    var v = "ffffff"
    if u.count >= 6 && u[0..<6].allSatisfy(isHexDigit) { v = stringOf(u[0..<6]) }
    let bytes = Array(v.utf8)
    func lin(_ i: Int) -> Double {
        let c = Int(String(decoding: bytes[i..<i + 2], as: UTF8.self), radix: 16) ?? 255
        return Double(bitPattern: linearChannel[c])
    }
    return 0.2126 * lin(0) + 0.7152 * lin(2) + 0.0722 * lin(4)
}

/// Text colour (spec §5.2): `textColor`, else black when the fill's luminance is above 0.4 and
/// white otherwise. `blackAndWhite` thresholds the result for E-Ink.
public func textColorOf(fillColor: String, textColor: String? = nil, blackAndWhite: Bool = false) -> String {
    let c = textColor ?? (luminance(fillColor) > 0.4 ? "#000000" : "#FFFFFF")
    return blackAndWhite ? (luminance(c) > 0.4 ? "#FFFFFF" : "#000000") : c
}

/// ``textColorOf(fillColor:textColor:blackAndWhite:)`` for a bubble.
public func textColorOf(_ b: OMCBubble, blackAndWhite: Bool = false) -> String {
    textColorOf(fillColor: b.fillColor, textColor: b.textColor, blackAndWhite: blackAndWhite)
}

/// The rectangle text is laid out in (spec §5.1).
public func textBoxOf(_ b: OMCBubble) -> OMCRect {
    textBoxOf(x: b.x, y: b.y, w: b.w, h: b.h, shape: b.shape, textBox: b.textBox)
}

/// ``textBoxOf(_:)`` from the bubble members it uses.
public func textBoxOf(x: Double, y: Double, w: Double, h: Double, shape: BubbleShape, textBox: OMCRect?) -> OMCRect {
    if let t = textBox, [t.x, t.y, t.w, t.h].allSatisfy(\.isFinite), t.w > 0, t.h > 0 {
        return OMCRect(x: t.x, y: t.y, w: jsMax(4, t.w), h: jsMax(4, t.h))
    }
    let curved = shape != .rect
    let ix = curved ? w * 0.146 : jsMin(w * 0.06, 24)
    let iy = curved ? h * 0.146 : jsMin(h * 0.06, 24)
    return OMCRect(x: x + ix, y: y + iy, w: jsMax(4, w - ix * 2), h: jsMax(4, h - iy * 2))
}

/// The outline of a bubble's mask, for renderers (spec §4).
public enum MaskOutline: Hashable, Sendable {
    /// The ellipse inscribed in a rectangle.
    case ellipse(OMCRect)
    /// A rectangle.
    case rect(OMCRect)
    /// A closed polygon.
    case polygon([OMCPoint])
}

/// The mask outline in image space. `grow` offsets it outwards (polygons move each point away
/// from the centroid), as ``maskPath(_:grow:)`` does.
public func maskOutline(_ b: OMCBubble, grow: Double = 0) -> MaskOutline {
    if b.shape == .polygon, let points = b.points, points.count >= 3 {
        let n = Double(points.count)
        let cx = points.reduce(0.0) { $0 + $1.x } / n
        let cy = points.reduce(0.0) { $0 + $1.y } / n
        if grow != 0 && !grow.isNaN {
            return .polygon(points.map { p in
                var d = jsHypot(p.x - cx, p.y - cy)
                if d == 0 || d.isNaN { d = 1 }
                return OMCPoint(p.x + ((p.x - cx) / d) * grow, p.y + ((p.y - cy) / d) * grow)
            })
        }
        return .polygon(points)
    }
    let r = OMCRect(x: b.x - grow, y: b.y - grow, w: b.w + grow * 2, h: b.h + grow * 2)
    return b.shape == .rect ? .rect(r) : .ellipse(r)
}

/// SVG path data of the mask outline, in image space, with coordinates rounded to 0.01 (the
/// same string as the JavaScript library). `grow` offsets it outwards.
public func maskPath(_ b: OMCBubble, grow: Double = 0) -> String {
    let r = { (n: Double) in jsNumber(jsRound(n * 100) / 100) }
    switch maskOutline(b, grow: grow) {
    case .polygon(let pts):
        return "M" + pts.map { "\(r($0.x)) \(r($0.y))" }.joined(separator: "L") + "Z"
    case .rect(let q):
        return "M\(r(q.x)) \(r(q.y))H\(r(q.x + q.w))V\(r(q.y + q.h))H\(r(q.x))Z"
    case .ellipse(let q):
        let rx = q.w / 2
        let ry = q.h / 2
        return "M\(r(q.x)) \(r(q.y + ry))A\(r(rx)) \(r(ry)) 0 1 0 \(r(q.x + q.w)) \(r(q.y + ry))A\(r(rx)) \(r(ry)) 0 1 0 \(r(q.x)) \(r(q.y + ry))Z"
    }
}

/// Whether a point in image space lies inside a bubble's mask.
public func bubbleContains(_ b: OMCBubble, x px: Double, y py: Double) -> Bool {
    if px < b.x || py < b.y || px > b.x + b.w || py > b.y + b.h { return false }
    if b.shape == .rect { return true }
    if b.shape == .polygon, let pts = b.points, pts.count >= 3 {
        var inside = false
        var j = pts.count - 1
        for i in 0..<pts.count {
            let (xi, yi) = (pts[i].x, pts[i].y)
            let (xj, yj) = (pts[j].x, pts[j].y)
            if (yi > py) != (yj > py) && px < ((xj - xi) * (py - yi)) / (yj - yi) + xi { inside.toggle() }
            j = i
        }
        return inside
    }
    let nx = (px - (b.x + b.w / 2)) / (b.w / 2)
    let ny = (py - (b.y + b.h / 2)) / (b.h / 2)
    return nx * nx + ny * ny <= 1
}

/// The bubble drawn on top at a point in image space (the highest reading order wins), or nil.
public func bubbleAt(_ bubbles: [OMCBubble], x: Double, y: Double) -> OMCBubble? {
    var hit: OMCBubble?
    for b in bubbles where bubbleContains(b, x: x, y: y) && (hit == nil || b.order >= hit!.order) { hit = b }
    return hit
}
