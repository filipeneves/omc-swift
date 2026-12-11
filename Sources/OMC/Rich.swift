import Foundation

// Lettering markup (spec §2.1) and character counting (spec §5).

/// A run of text with one style, as ``parseRich(_:)`` returns it.
public struct TextRun: Hashable, Sendable {
    /// The text (escapes resolved).
    public var text: String
    /// Inside `**…**`.
    public var bold: Bool
    /// Inside `*…*`.
    public var italic: Bool
    /// Ruby readings: one for the whole base (group ruby) or one per base character (mono ruby).
    public var ruby: [String]?

    /// Creates a run.
    public init(text: String, bold: Bool = false, italic: Bool = false, ruby: [String]? = nil) {
        self.text = text
        self.bold = bold
        self.italic = italic
        self.ruby = ruby
    }
}

/// Whether a scalar is a combining mark (general category M, which includes variation selectors).
@inline(__always)
func isMark(_ u: Unicode.Scalar) -> Bool {
    switch u.properties.generalCategory {
    case .nonspacingMark, .spacingMark, .enclosingMark: return true
    default: return false
    }
}

/// Characters as the spec counts them: a code point with the combining marks after it, so 𠮟
/// (outside the BMP) or 葛 + U+E0100 is one character. (This is not Swift's `Character`, which
/// is a grapheme cluster.)
public func textChars(_ s: String) -> [String] {
    var out: [String] = []
    var cur = String.UnicodeScalarView()
    for u in s.unicodeScalars {
        if !isMark(u) && !cur.isEmpty {
            out.append(String(cur))
            cur = String.UnicodeScalarView()
        }
        cur.append(u)
    }
    if !cur.isEmpty { out.append(String(cur)) }
    return out
}

@inline(__always)
private func escapable(_ u: Unicode.Scalar) -> Bool {
    u == "*" || u == "\\" || u == "{" || u == "}" || u == "|"
}

private func readRubyGroup(_ s: [Unicode.Scalar], _ start: Int) -> (base: String, ruby: [String], end: Int)? {
    var parts: [String.UnicodeScalarView] = [String.UnicodeScalarView()]
    var i = start + 1
    while i < s.count {
        let c = s[i]
        if c == "\\" && i + 1 < s.count && escapable(s[i + 1]) {
            i += 1
            parts[parts.count - 1].append(s[i])
        } else if c == "|" {
            parts.append(String.UnicodeScalarView())
        } else if c == "}" {
            let base = String(parts[0])
            let readings = parts.dropFirst().map(String.init)
            if base.isEmpty || readings.isEmpty || readings.contains(where: \.isEmpty) { return nil }
            let mono = readings.count > 1 && readings.count == textChars(base).count
            return (base, mono ? Array(readings) : [readings.joined()], i)
        } else if c == "{" || c == "\n" || c == "\r" {
            return nil
        } else {
            parts[parts.count - 1].append(c)
        }
        i += 1
    }
    return nil
}

/// Parses `**bold**`, `*italic*`, `***both***`, ruby `{漢字|かんじ}` / `{漢字|かん|じ}` and the
/// escapes `\* \\ \{ \} \|`. Everything else is plain text; U+000A is a hard break.
public func parseRich(_ input: String) -> [TextRun] {
    let s = Array(input.unicodeScalars)
    var runs: [TextRun] = []
    var bold = false
    var italic = false
    var buf = String.UnicodeScalarView()
    func flush() {
        if !buf.isEmpty { runs.append(TextRun(text: String(buf), bold: bold, italic: italic)) }
        buf = String.UnicodeScalarView()
    }
    var i = 0
    while i < s.count {
        let c = s[i]
        if c == "\\" && i + 1 < s.count && escapable(s[i + 1]) {
            buf.append(s[i + 1])
            i += 2
            continue
        }
        if c == "{", let group = readRubyGroup(s, i) {
            flush()
            runs.append(TextRun(text: group.base, bold: bold, italic: italic, ruby: group.ruby))
            i = group.end + 1
            continue
        }
        if c == "*" {
            var n = 1
            while i + n < s.count && s[i + n] == "*" && n < 3 { n += 1 }
            flush()
            if n >= 2 { bold.toggle() }
            if n != 2 { italic.toggle() }
            i += n
            continue
        }
        buf.append(c)
        i += 1
    }
    flush()
    return runs
}

private func escapeRich(_ s: String) -> String {
    var out = String.UnicodeScalarView()
    for u in s.unicodeScalars {
        if escapable(u) { out.append("\\") }
        out.append(u)
    }
    return String(out)
}

/// The inverse of ``parseRich(_:)``: markup for runs, escaping what needs it.
public func serializeRich(_ runs: [TextRun]) -> String {
    var out = ""
    var bold = false
    var italic = false
    func style(_ b: Bool, _ i: Bool) {
        let tb = b != bold
        let ti = i != italic
        out += tb && ti ? "***" : tb ? "**" : ti ? "*" : ""
        bold = b
        italic = i
    }
    for r in runs where !r.text.isEmpty {
        style(r.bold, r.italic)
        if let ruby = r.ruby {
            out += "{" + escapeRich(r.text) + "|" + ruby.map(escapeRich).joined(separator: "|") + "}"
        } else {
            out += escapeRich(r.text)
        }
    }
    style(false, false)
    return out
}

/// The text without markup: what a reader without markup support draws (ruby keeps its base).
public func plainText(_ input: String) -> String {
    parseRich(input).map(\.text).joined()
}

/// Whether the text uses ruby (feature `ruby`).
public func hasRuby(_ input: String) -> Bool {
    input.unicodeScalars.contains("{") && parseRich(input).contains { $0.ruby != nil }
}

/// Whether the text uses bold or italic markup (feature `richText`).
public func hasMarkup(_ input: String) -> Bool {
    input.unicodeScalars.contains("*") && parseRich(input).contains { $0.bold || $0.italic }
}

/// True when the text has at least one character that is not white space (spec §4).
public func hasText(_ input: String?) -> Bool {
    guard let input, !input.isEmpty else { return false }
    return jsHasNonSpace(input)
}
