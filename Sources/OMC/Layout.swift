import Foundation

// The text layout profile (spec §5): fitting, line breaking, vertical layout and ruby, so that
// every reader produces the same lines, sizes and positions given the same advance widths.
// A line-by-line port of `layoutBubbleText` in the JavaScript library (omc-js), itself ported
// from the reference implementation in openmangachapter.

/// Layout constants (spec §5.5, §5.6).
public enum OMCLayout {
    /// Shrink-to-fit stops at this em size, in image pixels (spec §5.5).
    public static let minFontSize: Double = 6
    /// Ruby is set at this fraction of the em size (spec §5.6).
    public static let rubyScale: Double = 0.5
    /// Each shrink step multiplies the em size by this (spec §5.5).
    public static let shrinkFactor: Double = 0.93
    static let rubyPitch: Double = 0.5

    /// Characters that must not start a line or column (spec §5.3 step 4).
    public static let lineStartForbidden: Set<Unicode.Scalar> = Set(
        "、。，．・：；？！‼⁇⁈⁉）〕］｝〉》」』】〙〗〟’”｠»ゝゞーァィゥェォッャュョヮヵヶぁぃぅぇぉっゃゅょゎゕゖㇰㇱㇲㇳㇴㇵㇶㇷㇸㇹㇺㇻㇼㇽㇾㇿ々〻‐゠–〜～…‥,.!?:;)]}".unicodeScalars
    )
    /// Drawn rotated 90° clockwise in vertical text (spec §5.4 step 3).
    public static let rotatedInVertical: Set<Unicode.Scalar> = Set("ー－～〜…‥—―（）「」『』【】〔〕〈〉《》［］｛｝〘〙〖〗".unicodeScalars)
    /// Drawn raised to the upper right in vertical text (spec §5.4 step 4).
    public static let raisedInVertical: Set<Unicode.Scalar> = Set("、。，．".unicodeScalars)
}

/// The font a piece of text is drawn in: what layout asks a ``TextMeasurer`` to measure.
public struct FontSpec: Hashable, Sendable {
    /// The family name of the bubble's embedded font, as given in ``LayoutOptions/families``,
    /// or nil to use a system font suitable for ``language`` (spec §5.2).
    public var family: String?
    /// The language being laid out; picks the system fallback font.
    public var language: String
    /// CSS weight: 600, or 800 for shout, sfx and bold runs (spec §5.2).
    public var weight: Int
    /// Italic (thought outside CJK, toggled by `*…*`).
    public var italic: Bool
    /// Em size in image pixels, rounded to hundredths (as the CSS description is).
    public var size: Double
    /// The same font as a CSS shorthand, exactly as the JavaScript library writes it,
    /// such as `italic 600 18.60px "Comic Neue", sans-serif`.
    public var css: String

    /// Creates a font description.
    public init(family: String?, language: String, weight: Int, italic: Bool, size: Double, css: String) {
        self.family = family
        self.language = language
        self.weight = weight
        self.italic = italic
        self.size = size
        self.css = css
    }
}

/// Measures advance widths (spec §5.2 "Metrics"). Implementations must be deterministic.
public protocol TextMeasurer: Sendable {
    /// The advance width of `text` in `font`, in image pixels, without letter spacing.
    func measure(_ text: String, font: FontSpec) -> Double
}

/// One glyph run placed by the layout, in image space. `y` is the vertical centre of the em box.
public struct Piece: Hashable, Sendable {
    /// The characters of the run.
    public var text: String
    /// Left edge of the run (before any rotation).
    public var x: Double
    /// Vertical centre of the em box.
    public var y: Double
    /// The font to draw the run with.
    public var font: FontSpec
    /// Drawn rotated 90° clockwise about (x, y) (sideways Latin and rotated punctuation in vertical text).
    public var sideways: Bool
    /// Tate-chu-yoko: squeeze the glyphs to this width.
    public var maxWidth: Double?
    /// A ruby reading.
    public var ruby: Bool

    /// Creates a piece.
    public init(text: String, x: Double, y: Double, font: FontSpec, sideways: Bool = false, maxWidth: Double? = nil, ruby: Bool = false) {
        self.text = text
        self.x = x
        self.y = y
        self.font = font
        self.sideways = sideways
        self.maxWidth = maxWidth
        self.ruby = ruby
    }
}

/// A bubble's fitted text: everything needed to draw it, in image space.
public struct TextLayout: Hashable, Sendable {
    /// Em size after fitting (spec §5.5).
    public var size: Double
    /// Glyph runs with their positions, in drawing order.
    public var pieces: [Piece]
    /// False when the text overflows even at 6 px (it is still drawn in full).
    public var fits: Bool
    /// Laid out in columns, top to bottom, right to left (spec §5.4).
    public var vertical: Bool
    /// The text box the layout fits in (spec §5.1).
    public var box: OMCRect
    /// Letter spacing in pixels (sfx), added after every character.
    public var letterSpacing: Double
}

/// Options of ``layoutBubbleText(_:text:language:measurer:options:)``.
public struct LayoutOptions: Sendable {
    /// Embedded fonts of the chapter (for font resolution, spec §5.2).
    public var fonts: [OMCFont]
    /// Family name per font id of the fonts that loaded. Fonts without one use the system fallback.
    public var families: [String: String]
    /// Lay out ruby readings (default true). False lays out as if there were none (spec §5.6 rule 6).
    public var ruby: Bool

    /// Creates options.
    public init(fonts: [OMCFont] = [], families: [String: String] = [:], ruby: Bool = true) {
        self.fonts = fonts
        self.families = families
        self.ruby = ruby
    }
}

/// Vertical layout (spec §5.4): forced by `writingMode`, or automatic for tall ja/zh bubbles.
public func isVertical(_ b: OMCBubble, language lang: String) -> Bool {
    isVertical(w: b.w, h: b.h, writingMode: b.writingMode, language: lang)
}

/// ``isVertical(_:language:)`` from the bubble members it uses.
public func isVertical(w: Double, h: Double, writingMode: WritingMode?, language lang: String) -> Bool {
    if writingMode == .vertical { return true }
    if writingMode == .horizontal { return false }
    let base = String(lang.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).first ?? "").lowercased()
    return (base == "ja" || base == "zh") && h > w * 1.15
}

/// The style a bubble role gives its text (spec §5.2).
public struct RoleStyle: Hashable, Sendable {
    /// 600, or 800 for shout and sfx.
    public var weight: Int
    /// Thought, outside Chinese, Japanese and Korean.
    public var italic: Bool
    /// Shout and sfx are upper-cased with the casing rules of the language.
    public var upper: Bool
    /// Letter spacing in em (0.04 for sfx).
    public var letterSpacing: Double
}

/// Role styles (spec §5.2).
public func roleStyle(_ role: BubbleRole, language lang: String) -> RoleStyle {
    RoleStyle(
        weight: role == .shout || role == .sfx ? 800 : 600,
        italic: role == .thought && !isCJK(lang),
        upper: role == .shout || role == .sfx,
        letterSpacing: role == .sfx ? 0.04 : 0
    )
}

/// The CSS font-family for a bubble in a language: the embedded font if loaded, then a system stack.
public func fontFamilyFor(_ b: OMCBubble, language lang: String, options: LayoutOptions = LayoutOptions()) -> String {
    familyOf(b, lang, options).css
}

struct Family {
    let embedded: String?
    let css: String
    let language: String
}

private func familyOf(_ b: OMCBubble, _ lang: String, _ options: LayoutOptions) -> Family {
    let id = resolveFontId(b, lang: lang, fonts: options.fonts)
    let family = id.flatMap { options.families[$0] }
    let css = family.map { "\"\($0)\", \(fallbackFonts(lang))" } ?? fallbackFonts(lang)
    return Family(embedded: family, css: css, language: lang)
}

private func fontOf(_ size: Double, _ run: TextRun, _ base: RoleStyle, _ family: Family) -> FontSpec {
    let weight = run.bold ? Swift.max(base.weight, 800) : base.weight
    let italic = run.italic != base.italic
    let fixed = jsToFixed2(size)
    return FontSpec(family: family.embedded, language: family.language, weight: weight, italic: italic, size: Double(fixed) ?? size,
                    css: "\(italic ? "italic " : "")\(weight) \(fixed)px \(family.css)")
}

@inline(__always)
private func isUpright(_ ch: String) -> Bool { (ch.unicodeScalars.first?.value ?? 0) >= 0x2E80 }

@inline(__always)
private func inSet(_ set: Set<Unicode.Scalar>, _ ch: String?) -> Bool {
    guard let ch, let u = singleScalar(ch) else { return false }
    return set.contains(u)
}

private struct Seg {
    var text: String
    var run: TextRun
    var ruby: String?
}

private struct Token {
    var segs: [Seg]
    var space: Bool
    var newline: Bool
}

private func firstChar(_ t: Token) -> String? { textChars(t.segs.first?.text ?? "").first }

/// `s.split(/(\n)/)`: the parts between line feeds, with the line feeds kept as parts.
private func splitNewlines(_ s: String) -> [String] {
    var out: [String] = []
    var cur = String.UnicodeScalarView()
    for u in s.unicodeScalars {
        if u == "\n" {
            out.append(String(cur))
            out.append("\n")
            cur = String.UnicodeScalarView()
        } else {
            cur.append(u)
        }
    }
    out.append(String(cur))
    return out
}

/// `s.split(/(\s+)/).filter(Boolean)`: alternating runs of non-space and space.
private func splitSpaceRuns(_ s: String) -> [(text: String, space: Bool)] {
    var out: [(String, Bool)] = []
    var cur = String.UnicodeScalarView()
    var curSpace = false
    for u in s.unicodeScalars {
        let sp = jsIsSpace(u)
        if !cur.isEmpty && sp != curSpace {
            out.append((String(cur), curSpace))
            cur = String.UnicodeScalarView()
        }
        curSpace = sp
        cur.append(u)
    }
    if !cur.isEmpty { out.append((String(cur), curSpace)) }
    return out
}

private func tokenize(_ runs: [TextRun], _ breakAll: Bool, _ showRuby: Bool) -> [Token] {
    var out: [Token] = []
    var word: [Seg] = []
    func flushWord() {
        if !word.isEmpty { out.append(Token(segs: word, space: false, newline: false)) }
        word = []
    }
    for run in runs {
        if let ruby = run.ruby, showRuby {
            let chars = textChars(run.text)
            let units: [Seg] = ruby.count > 1 && ruby.count == chars.count
                ? chars.enumerated().map { Seg(text: $0.element, run: run, ruby: ruby[$0.offset]) }
                : [Seg(text: run.text, run: run, ruby: ruby.joined())]
            if breakAll {
                for u in units { out.append(Token(segs: [u], space: false, newline: false)) }
            } else {
                word.append(contentsOf: units)
            }
            continue
        }
        for part in splitNewlines(run.text) {
            if part == "\n" {
                flushWord()
                out.append(Token(segs: [], space: false, newline: true))
                continue
            }
            if breakAll {
                for ch in textChars(part) {
                    let space = jsContainsSpace(ch)
                    if space { flushWord() }
                    out.append(Token(segs: [Seg(text: ch, run: run)], space: space, newline: false))
                }
                continue
            }
            for p in splitSpaceRuns(part) {
                if p.space {
                    flushWord()
                    out.append(Token(segs: [Seg(text: p.text, run: run)], space: true, newline: false))
                } else {
                    word.append(Seg(text: p.text, run: run))
                }
            }
        }
    }
    flushWord()
    return out
}

private func hasRubySegs(_ tokens: [Token]) -> Bool {
    tokens.contains { $0.segs.contains { $0.ruby != nil } }
}

private func layoutHorizontal(_ m: any TextMeasurer, _ tokens: [Token], _ size: Double, _ b: OMCBubble, _ family: Family,
                              _ style: RoleStyle, _ box: OMCRect, _ breakAll: Bool) -> (pieces: [Piece], fits: Bool) {
    let rubySize = size * OMCLayout.rubyScale
    let spacing = style.letterSpacing * size
    struct Item {
        var seg: Seg
        var w: Double
        var bw: Double
        var rw: Double
        var space: Bool
    }
    func measure(_ seg: Seg, _ space: Bool) -> Item {
        let bw = m.measure(seg.text, font: fontOf(size, seg.run, style, family)) + Double(textChars(seg.text).count) * spacing
        guard let ruby = seg.ruby else { return Item(seg: seg, w: bw, bw: bw, rw: 0, space: space) }
        let rw = m.measure(ruby, font: fontOf(rubySize, seg.run, style, family)) + Double(textChars(ruby).count) * spacing
        return Item(seg: seg, w: jsMax(bw, rw), bw: bw, rw: rw, space: space)
    }
    var lines: [[Item]] = [[]]
    var lineW = 0.0
    var splitWord = false
    func push(_ item: Item) {
        lines[lines.count - 1].append(item)
        lineW += item.w
    }
    func breakLine() {
        while let last = lines[lines.count - 1].last, last.space { lines[lines.count - 1].removeLast() }
        lines.append([])
        lineW = 0
    }
    let limit = box.w + 0.5
    for t in tokens {
        if t.newline {
            breakLine()
            continue
        }
        if t.space && lines[lines.count - 1].isEmpty { continue }
        let items = t.segs.map { measure($0, t.space) }
        let w = items.reduce(0.0) { $0 + $1.w }
        if lineW + w > limit && !lines[lines.count - 1].isEmpty && !t.space {
            if breakAll && inSet(OMCLayout.lineStartForbidden, firstChar(t)) {
                items.forEach(push) // hang at the end of the line
                continue
            }
            breakLine()
        }
        if lineW + w <= limit || lines[lines.count - 1].isEmpty {
            if w > limit && !t.space {
                let atoms = items.flatMap { i -> [Item] in
                    i.seg.ruby != nil ? [i] : textChars(i.seg.text).map { measure(Seg(text: $0, run: i.seg.run), false) }
                }
                if atoms.count > 1 {
                    splitWord = true
                    for a in atoms {
                        if lineW + a.w > limit && !lines[lines.count - 1].isEmpty { breakLine() }
                        push(a)
                    }
                    continue
                }
            }
            items.forEach(push)
        } else {
            breakLine()
        }
    }
    while let last = lines[lines.count - 1].last, last.space { lines[lines.count - 1].removeLast() }
    if lines[lines.count - 1].isEmpty && lines.count > 1 { lines.removeLast() }

    let ruby = hasRubySegs(tokens)
    let lh = size * (1.18 + (ruby ? OMCLayout.rubyPitch : 0))
    let totalH = Double(lines.count) * lh
    let fits = totalH <= box.h + 1 && !splitWord
    var pieces: [Piece] = []
    var y = box.y + (box.h - totalH) / 2 + lh / 2 + (ruby ? size * 0.25 : 0)
    for line in lines {
        let w = line.reduce(0.0) { $0 + $1.w }
        var x = b.align == .left ? box.x : b.align == .right ? box.x + box.w - w : box.x + (box.w - w) / 2
        for item in line {
            if !item.space {
                let seg = item.seg
                pieces.append(Piece(text: seg.text, x: x + (item.w - item.bw) / 2, y: y, font: fontOf(size, seg.run, style, family)))
                if let r = seg.ruby {
                    pieces.append(Piece(text: r, x: x + (item.w - item.rw) / 2, y: y - size * 0.75, font: fontOf(rubySize, seg.run, style, family), ruby: true))
                }
            }
            x += item.w
        }
        y += lh
    }
    return (pieces, fits)
}

private enum CellKind {
    case upright, sideways, rotated, raised, tcy
}

private func cellKind(_ ch: String) -> CellKind {
    if inSet(OMCLayout.raisedInVertical, ch) { return .raised }
    if inSet(OMCLayout.rotatedInVertical, ch) { return .rotated }
    return isUpright(ch) || jsContainsSpace(ch) ? .upright : .sideways
}

private struct VCell {
    var text: String
    var run: TextRun
    var kind: CellKind
    var ruby: String?
}

private enum VChar {
    case ch(String, TextRun)
    case seg(Seg)
}

private let tcyMarks: Set<String> = ["!!", "!?", "?!", "??"]

private func verticalCells(_ tokens: [Token]) -> [VCell?] {
    var chars: [VChar?] = []
    for t in tokens {
        if t.newline {
            chars.append(nil)
            continue
        }
        for s in t.segs {
            if s.ruby != nil {
                chars.append(.seg(s))
            } else {
                for ch in textChars(s.text) { chars.append(.ch(ch, s.run)) }
            }
        }
    }
    func chAt(_ i: Int) -> String {
        guard i >= 0, i < chars.count, let c = chars[i], case .ch(let ch, _) = c else { return "" }
        return ch
    }
    func digit(_ i: Int) -> Bool {
        guard let u = singleScalar(chAt(i)) else { return false }
        return ("0"..."9").contains(u)
    }
    func mark(_ i: Int) -> Bool {
        guard let u = singleScalar(chAt(i)) else { return false }
        return u == "!" || u == "?"
    }
    var out: [VCell?] = []
    var i = 0
    while i < chars.count {
        defer { i += 1 }
        guard let c = chars[i] else {
            out.append(nil)
            continue
        }
        switch c {
        case .seg(let seg):
            out.append(VCell(text: seg.text, run: seg.run, kind: .upright, ruby: seg.ruby))
        case .ch(let ch, let run):
            if digit(i) && !digit(i - 1) {
                var n = 1
                while digit(i + n) { n += 1 }
                if n <= 2 {
                    out.append(VCell(text: (0..<n).map { chAt(i + $0) }.joined(), run: run, kind: .tcy))
                    i += n - 1
                    continue
                }
            }
            if mark(i) && mark(i + 1) && !mark(i - 1) && !mark(i + 2) && tcyMarks.contains(ch + chAt(i + 1)) {
                out.append(VCell(text: ch + chAt(i + 1), run: run, kind: .tcy))
                i += 1
                continue
            }
            out.append(VCell(text: ch, run: run, kind: cellKind(ch)))
        }
    }
    return out
}

private func placeVertical(_ text: String, _ kind: CellKind, _ w: Double, _ font: FontSpec, _ cx: Double, _ y: Double, _ em: Double) -> Piece {
    var p = Piece(text: text, x: cx - w / 2, y: y + em / 2, font: font)
    switch kind {
    case .sideways:
        p.x = cx
        p.y = y
        p.sideways = true
    case .rotated:
        p.x = cx
        p.y = y + (em - w) / 2
        p.sideways = true
    case .raised:
        p.x = p.x + em / 2
        p.y = p.y - em / 2
    case .tcy where w > em:
        p.x = cx - em / 2
        p.maxWidth = em
    default:
        break
    }
    return p
}

private func layoutVertical(_ m: any TextMeasurer, _ tokens: [Token], _ size: Double, _ b: OMCBubble, _ family: Family,
                            _ style: RoleStyle, _ box: OMCRect) -> (pieces: [Piece], fits: Bool) {
    let rubySize = size * OMCLayout.rubyScale
    struct Sub {
        var text: String
        var kind: CellKind
        var w: Double
        var adv: Double
    }
    struct Cell {
        var cell: VCell
        var adv: Double
        var w: Double
        var base: [Sub]?
        var reading: [Sub]?
        var baseLen = 0.0
        var rubyLen = 0.0
    }
    var cols: [[Cell]] = [[]]
    var colH = 0.0
    for c in verticalCells(tokens) {
        guard let c else {
            cols.append([])
            colH = 0
            continue
        }
        let cell: Cell
        let font = fontOf(size, c.run, style, family)
        if let ruby = c.ruby {
            let base = textChars(c.text).map { ch -> Sub in
                let kind = cellKind(ch)
                let w = m.measure(ch, font: font)
                return Sub(text: ch, kind: kind, w: w, adv: kind == .sideways ? w : size)
            }
            let rFont = fontOf(rubySize, c.run, style, family)
            let reading = textChars(ruby).map { ch in
                Sub(text: ch, kind: inSet(OMCLayout.rotatedInVertical, ch) ? .rotated : .upright, w: m.measure(ch, font: rFont), adv: rubySize)
            }
            let baseLen = base.reduce(0.0) { $0 + $1.adv }
            let rubyLen = Double(reading.count) * rubySize
            cell = Cell(cell: c, adv: jsMax(baseLen, rubyLen), w: 0, base: base, reading: reading, baseLen: baseLen, rubyLen: rubyLen)
        } else {
            let w = m.measure(c.text, font: font)
            cell = Cell(cell: c, adv: c.kind == .sideways ? w : size, w: w)
        }
        if colH + cell.adv > box.h + 0.5 && !cols[cols.count - 1].isEmpty && !inSet(OMCLayout.lineStartForbidden, textChars(c.text).first) {
            cols.append([])
            colH = 0
        }
        cols[cols.count - 1].append(cell)
        colH += cell.adv
    }
    let ruby = hasRubySegs(tokens)
    let colW = size * (1.35 + (ruby ? OMCLayout.rubyPitch : 0))
    let totalW = Double(cols.count) * colW
    let fits = totalW <= box.w + 1
    var pieces: [Piece] = []
    var cx = box.x + (box.w + totalW) / 2 - colW / 2
    for col in cols {
        let bx = cx - (ruby ? size * 0.25 : 0)
        let h = col.reduce(0.0) { $0 + $1.adv }
        var y = b.align == .left ? box.y : b.align == .right ? box.y + box.h - h : box.y + (box.h - h) / 2
        for cell in col {
            let font = fontOf(size, cell.cell.run, style, family)
            if let base = cell.base, let reading = cell.reading {
                var by = y + (cell.adv - cell.baseLen) / 2
                for s in base {
                    if !jsTrim(s.text).isEmpty { pieces.append(placeVertical(s.text, s.kind, s.w, font, bx, by, size)) }
                    by += s.adv
                }
                let rubyFont = fontOf(rubySize, cell.cell.run, style, family)
                var ry = y + (cell.adv - cell.rubyLen) / 2
                for s in reading {
                    if !jsTrim(s.text).isEmpty {
                        var p = placeVertical(s.text, s.kind, s.w, rubyFont, bx + size * 0.75, ry, rubySize)
                        p.ruby = true
                        pieces.append(p)
                    }
                    ry += s.adv
                }
            } else if !jsTrim(cell.cell.text).isEmpty {
                pieces.append(placeVertical(cell.cell.text, cell.cell.kind, cell.w, font, bx, y, size))
            }
            y += cell.adv
        }
        cx -= colW
    }
    return (pieces, fits)
}

/// Whether a tag is well-formed enough to be a locale (as `Intl.getCanonicalLocales` accepts it).
private func isWellFormedLocale(_ lang: String) -> Bool {
    let parts = lang.split(separator: "-", omittingEmptySubsequences: false)
    guard let first = parts.first, (2...8).contains(first.count), first != "root",
          first.unicodeScalars.allSatisfy({ ("a"..."z").contains($0) || ("A"..."Z").contains($0) }) else { return false }
    return parts.dropFirst().allSatisfy { p in
        (1...8).contains(p.count) && p.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0) }
    }
}

/// `toLocaleUpperCase(lang)`: Unicode's default upper-casing plus the language-specific rules
/// (Turkish and Azerbaijani dotted capital I, Lithuanian dot removal). Independent of the device
/// locale and of Foundation's ICU, so results are the same on every platform.
func localeUppercase(_ s: String, _ lang: String) -> String {
    guard isWellFormedLocale(lang) else { return s.uppercased() }
    let primary = String(lang.split(separator: "-").first ?? "").lowercased()
    switch primary {
    case "tr", "az":
        var v = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            if u == "i" { v.append("\u{0130}") } else { v.append(contentsOf: String(u).uppercased().unicodeScalars) }
        }
        return String(v)
    case "lt":
        var v = String.UnicodeScalarView()
        var afterSoftDotted = false
        for u in s.unicodeScalars {
            if u == "\u{0307}" && afterSoftDotted { continue }
            afterSoftDotted = u == "i" || u == "j" || u == "\u{012F}" || (afterSoftDotted && isMark(u))
            v.append(contentsOf: String(u).uppercased().unicodeScalars)
        }
        return String(v)
    default:
        return s.uppercased()
    }
}

/// `text.replace(/\r\n?/g, "\n")`, scalar by scalar.
func normalizeLineBreaks(_ text: String) -> String {
    guard text.unicodeScalars.contains("\r") else { return text }
    var v = String.UnicodeScalarView()
    var afterCR = false
    for u in text.unicodeScalars {
        if u == "\r" {
            v.append("\n")
            afterCR = true
            continue
        }
        if u == "\n" && afterCR {
            afterCR = false
            continue
        }
        afterCR = false
        v.append(u)
    }
    return String(v)
}

/// Lays out one bubble's text in one language, shrinking it by 7% steps until it fits (spec §5.5).
///
/// - Parameters:
///   - b: the bubble (its box, role, alignment, writing mode, fonts and `fontSize` are used).
///   - text: lettering markup (spec §2.1), such as ``letteringFor(_:track:)`` returns.
///   - lang: the layout language (``layoutLanguage(_:track:)``).
///   - measurer: advance widths; give a CoreText measurer on Apple platforms.
public func layoutBubbleText(_ b: OMCBubble, text: String, language lang: String, measurer: any TextMeasurer,
                             options: LayoutOptions = LayoutOptions()) -> TextLayout {
    let style = roleStyle(b.role, language: lang)
    let family = familyOf(b, lang, options)
    let upper = { (s: String) in style.upper ? localeUppercase(s, lang) : s }
    let normalized = normalizeLineBreaks(text)
    let runs = parseRich(normalized).map { r in TextRun(text: upper(r.text), bold: r.bold, italic: r.italic, ruby: r.ruby?.map(upper)) }
    let vertical = isVertical(b, language: lang)
    let box = textBoxOf(b)
    let breakAll = vertical || isCJK(lang)
    let tokens = tokenize(runs, breakAll, options.ruby)
    var k = 0
    while true {
        let size = jsMax(OMCLayout.minFontSize, b.fontSize * shrinkPower(k))
        let r = vertical
            ? layoutVertical(measurer, tokens, size, b, family, style, box)
            : layoutHorizontal(measurer, tokens, size, b, family, style, box, breakAll)
        if r.fits || size <= OMCLayout.minFontSize || k > 200 {
            return TextLayout(size: size, pieces: r.pieces, fits: r.fits, vertical: vertical, box: box, letterSpacing: style.letterSpacing * size)
        }
        k += 1
    }
}
