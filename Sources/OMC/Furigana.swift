import Foundation

// Furigana for the learner view (spec §4.1): readings added to Japanese text with a
// morphological analyser you supply, and a filter that keeps only the readings a reader at a
// given level needs. Works on lettering markup (spec §2.1); authored ruby is never replaced.

@inline(__always)
func isKanjiScalar(_ u: Unicode.Scalar) -> Bool {
    switch u.value {
    case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x3134F: return true
    default: return u == "々" || u == "〆" || u == "〇" || u == "ヶ"
    }
}

/// Whether a character is a kanji (CJK ideograph, or one of 々 〆 〇 ヶ). True when any code
/// point of the string is one.
public func isKanji(_ ch: String) -> Bool { ch.unicodeScalars.contains(where: isKanjiScalar) }

/// Katakana to hiragana (ァ–ヶ); every other character is kept.
public func toHiragana(_ s: String) -> String {
    var v = String.UnicodeScalarView()
    for u in s.unicodeScalars {
        if (0x30A1...0x30F6).contains(u.value), let h = Unicode.Scalar(u.value - 0x60) { v.append(h) } else { v.append(u) }
    }
    return String(v)
}

/// One token of a Japanese morphological analyser, shaped like kuromoji's output.
public struct ReadingToken: Hashable, Sendable {
    /// The text as it appears (kuromoji's `surface_form`).
    public var surface: String
    /// Its reading in katakana or hiragana; nil or `"*"` when unknown.
    public var reading: String?
    /// Creates a token.
    public init(surface: String, reading: String?) {
        self.surface = surface
        self.reading = reading
    }
}

/// Anything that splits Japanese text into tokens with readings. The tokens must cover the
/// text in order. OMCUI ships one built on `CFStringTokenizer` for Apple platforms.
public protocol ReadingTokenizer {
    /// Splits `text` into tokens with readings.
    func tokenize(_ text: String) -> [ReadingToken]
}

/// A word part with its reading, as ``alignReading(_:_:)`` returns it.
public struct ReadingPart: Hashable, Sendable {
    /// The text of the part.
    public var text: String
    /// Its reading, when the part has kanji.
    public var ruby: String?
    /// Creates a part.
    public init(text: String, ruby: String? = nil) {
        self.text = text
        self.ruby = ruby
    }
}

/// Maximal runs of kanji and of everything else.
private func kanjiRuns(_ s: String) -> [String] {
    var out: [String] = []
    var cur = String.UnicodeScalarView()
    var curKanji = false
    for u in s.unicodeScalars {
        let k = isKanjiScalar(u)
        if !cur.isEmpty && k != curKanji {
            out.append(String(cur))
            cur = String.UnicodeScalarView()
        }
        curKanji = k
        cur.append(u)
    }
    if !cur.isEmpty { out.append(String(cur)) }
    return out
}

private enum PatternPart {
    case group
    case literal([Unicode.Scalar])
}

/// Anchored match of literal parts and lazy `(.+?)` groups, as the JavaScript regex does.
private func matchReading(_ s: [Unicode.Scalar], _ parts: [PatternPart]) -> [String]? {
    var caps = [String](repeating: "", count: parts.count)
    func lineTerminator(_ u: Unicode.Scalar) -> Bool { u == "\n" || u == "\r" || u == "\u{2028}" || u == "\u{2029}" }
    func go(_ i: Int, _ k: Int) -> Bool {
        if k == parts.count { return i == s.count }
        switch parts[k] {
        case .literal(let lit):
            guard i + lit.count <= s.count, Array(s[i..<i + lit.count]) == lit else { return false }
            return go(i + lit.count, k + 1)
        case .group:
            var len = 1
            while i + len <= s.count {
                if lineTerminator(s[i + len - 1]) { return false }
                caps[k] = stringOf(s[i..<i + len])
                if go(i + len, k + 1) { return true }
                len += 1
            }
            return false
        }
    }
    return go(0, 0) ? caps : nil
}

/// Splits a word into kanji and kana parts and gives each kanji part its share of the reading:
/// 食べる + タベル gives 食(た)べる. Falls back to one reading over the whole word.
public func alignReading(_ surface: String, _ reading: String?) -> [ReadingPart] {
    guard let reading, reading != "*", isKanji(surface) else { return [ReadingPart(text: surface)] }
    let hira = toHiragana(reading)
    var parts = kanjiRuns(surface)
    if parts.isEmpty { parts = [surface] }
    let pattern = parts.map { p -> PatternPart in isKanji(p) ? .group : .literal(Array(toHiragana(p).unicodeScalars)) }
    guard let m = matchReading(Array(hira.unicodeScalars), pattern) else {
        return exactEqual(hira, toHiragana(surface)) ? [ReadingPart(text: surface)] : [ReadingPart(text: surface, ruby: hira)]
    }
    return parts.enumerated().map { i, p in isKanji(p) ? ReadingPart(text: p, ruby: m[i]) : ReadingPart(text: p) }
}

/// Adds readings to every kanji word of lettering markup, using `tokenizer`. Runs that already
/// have ruby keep it; bold and italic are kept. Text without kanji is returned unchanged.
public func addReadings(_ text: String, tokenizer: any ReadingTokenizer) -> String {
    if !isKanji(text) { return text }
    var out: [TextRun] = []
    for run in parseRich(text) {
        if run.ruby != nil || !isKanji(run.text) {
            out.append(run)
            continue
        }
        for token in tokenizer.tokenize(run.text) {
            for part in alignReading(token.surface, token.reading) {
                out.append(TextRun(text: part.text, bold: run.bold, italic: run.italic, ruby: part.ruby.map { [$0] }))
            }
        }
    }
    return serializeRich(out)
}

/// Whether the text has kanji outside its ruby, which ``addReadings(_:tokenizer:)`` would cover.
public func needsReadings(_ text: String) -> Bool {
    isKanji(text) && parseRich(text).contains { $0.ruby == nil && isKanji($0.text) }
}

/// A reading level for ``rubyForLevel(_:level:)``, with a label for a menu.
public struct FuriganaLevel: Hashable, Sendable {
    /// Level for `rubyForLevel` (0 = all readings).
    public var value: Int
    /// Label for a menu.
    public var label: String
}

/// Reading levels for ``rubyForLevel(_:level:)``: 0 shows every reading; 1–6 hide the readings of
/// kanji taught up to that school grade; 7 hides them for every jōyō kanji.
public let furiganaLevels: [FuriganaLevel] = [
    FuriganaLevel(value: 0, label: "Every kanji"),
    FuriganaLevel(value: 1, label: "Kanji beyond grade 1 (80 known)"),
    FuriganaLevel(value: 2, label: "Kanji beyond grade 2 (240 known)"),
    FuriganaLevel(value: 3, label: "Kanji beyond grade 3 (440 known)"),
    FuriganaLevel(value: 4, label: "Kanji beyond grade 4 (642 known)"),
    FuriganaLevel(value: 5, label: "Kanji beyond grade 5 (835 known)"),
    FuriganaLevel(value: 6, label: "Kanji beyond primary school (1,026 known)"),
    FuriganaLevel(value: 7, label: "Kanji beyond the jōyō list (2,136 known)"),
]

private let gradeMap: [Unicode.Scalar: Int] = {
    var map: [Unicode.Scalar: Int] = [:]
    for (grade, chars) in kanjiByGrade {
        for u in chars.unicodeScalars { map[u] = grade }
    }
    return map
}()

/// The school grade a kanji is taught in (1–6), 8 for the rest of the jōyō kanji, or nil.
/// Combining marks are ignored, so 葛 with a variation selector is still 葛.
public func kanjiGrade(_ ch: String) -> Int? {
    let base = ch.unicodeScalars.filter { !isMark($0) }
    guard base.count == 1, let u = base.first else { return nil }
    return gradeMap[u]
}

private func unknownKanji(_ ch: String, _ level: Int) -> Bool {
    // Iteration and abbreviation marks (人々, 一ヶ月) are read with their neighbours.
    if !isKanji(ch) { return false }
    if let u = singleScalar(ch), u == "々" || u == "〆" || u == "〇" || u == "ヶ" { return false }
    guard let grade = kanjiGrade(ch) else { return true }
    return grade > (level >= 7 ? 8 : level)
}

/// A reading with anything but hiragana is a gloss (本気 read as マジ), not a pronunciation.
private func isGloss(_ s: String) -> Bool {
    s.unicodeScalars.contains { !((0x3041...0x309F).contains($0.value) || $0 == "ー") }
}

/// Drops the readings a reader at `level` (see ``furiganaLevels``) doesn't need. A word keeps
/// its reading while any of its kanji is above the level; mono ruby is decided per character.
/// Glosses, and ruby over kana or Latin text, are always kept. Level 0 returns the text as is.
public func rubyForLevel(_ text: String, level: Int) -> String {
    if level <= 0 || !hasRuby(text) { return text }
    var out: [TextRun] = []
    for run in parseRich(text) {
        guard let ruby = run.ruby else {
            out.append(run)
            continue
        }
        let chars = textChars(run.text)
        if ruby.count > 1 {
            for (i, ch) in chars.enumerated() {
                out.append(TextRun(text: ch, bold: run.bold, italic: run.italic, ruby: unknownKanji(ch, level) ? [ruby[i]] : nil))
            }
        } else if !chars.contains(where: isKanji) || isGloss(ruby[0]) || chars.contains(where: { unknownKanji($0, level) }) {
            out.append(run)
        } else {
            out.append(TextRun(text: run.text, bold: run.bold, italic: run.italic))
        }
    }
    return serializeRich(out)
}
