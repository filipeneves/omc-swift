import Foundation

// Helpers that reproduce the exact semantics of the JavaScript reference implementation
// (white space, trimming, number formatting, rounding), so results match it to the bit.

/// Whether a scalar is white space as JavaScript's `\s` and `String.prototype.trim` see it.
@inline(__always)
func jsIsSpace(_ u: Unicode.Scalar) -> Bool {
    switch u.value {
    case 0x09...0x0D, 0x20, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF:
        return true
    default:
        return false
    }
}

/// `/\s/.test(s)`: the text contains white space.
func jsContainsSpace(_ s: String) -> Bool {
    s.unicodeScalars.contains(where: jsIsSpace)
}

/// `/\S/u.test(s)`: the text contains something other than white space.
func jsHasNonSpace(_ s: String) -> Bool {
    s.unicodeScalars.contains { !jsIsSpace($0) }
}

/// `String.prototype.trim`.
func jsTrim(_ s: String) -> String {
    let u = Array(s.unicodeScalars)
    var a = 0
    var b = u.count
    while a < b && jsIsSpace(u[a]) { a += 1 }
    while b > a && jsIsSpace(u[b - 1]) { b -= 1 }
    var out = String.UnicodeScalarView()
    out.append(contentsOf: u[a..<b])
    return String(out)
}

/// Builds a string from scalars without any normalisation.
@inline(__always)
func stringOf<S: Sequence>(_ scalars: S) -> String where S.Element == Unicode.Scalar {
    var v = String.UnicodeScalarView()
    v.append(contentsOf: scalars)
    return String(v)
}

/// Exact (scalar by scalar) string equality, as JavaScript compares strings, without Swift's
/// canonical equivalence.
@inline(__always)
func exactEqual(_ a: String, _ b: String) -> Bool {
    a.unicodeScalars.elementsEqual(b.unicodeScalars)
}

/// The single scalar of a one-scalar string, or nil.
@inline(__always)
func singleScalar(_ s: String) -> Unicode.Scalar? {
    var it = s.unicodeScalars.makeIterator()
    guard let first = it.next(), it.next() == nil else { return nil }
    return first
}

/// `Math.max` (NaN wins).
@inline(__always)
func jsMax(_ a: Double, _ b: Double) -> Double {
    if a.isNaN || b.isNaN { return .nan }
    return a > b ? a : b
}

/// `Math.min` (NaN wins).
@inline(__always)
func jsMin(_ a: Double, _ b: Double) -> Double {
    if a.isNaN || b.isNaN { return .nan }
    return a < b ? a : b
}

/// `Math.round`: halves round towards +∞.
func jsRound(_ x: Double) -> Double {
    if !x.isFinite { return x }
    let f = x.rounded(.down)
    let r = x - f >= 0.5 ? f + 1 : f
    return r == 0 ? (x < 0 ? -0.0 : 0) : r
}

/// `Number.prototype.toString()` / `String(number)`: the shortest round-trip digits, laid out
/// the way ECMAScript does (`1`, `10.5`, `0.000001`, `1e-7`, `1e+21`).
func jsNumber(_ x: Double) -> String {
    if x.isNaN { return "NaN" }
    if x.isInfinite { return x < 0 ? "-Infinity" : "Infinity" }
    if x == 0 { return "0" }
    let negative = x < 0
    // Swift's description gives the shortest digits that round-trip, as ECMAScript requires.
    var text = "\(Swift.abs(x))"
    var exponent = 0
    if let e = text.firstIndex(where: { $0 == "e" || $0 == "E" }) {
        exponent = Int(text[text.index(after: e)...]) ?? 0
        text = String(text[..<e])
    }
    var intPart = text
    var fracPart = ""
    if let dot = text.firstIndex(of: ".") {
        intPart = String(text[..<dot])
        fracPart = String(text[text.index(after: dot)...])
    }
    var digits = Array(intPart + fracPart)
    // value = 0.d1d2… × 10^n
    var n = intPart.count + exponent
    while let first = digits.first, first == "0" {
        digits.removeFirst()
        n -= 1
    }
    while let last = digits.last, last == "0" { digits.removeLast() }
    if digits.isEmpty { return "0" }
    let k = digits.count
    var out: String
    if k <= n && n <= 21 {
        out = String(digits) + String(repeating: "0", count: n - k)
    } else if 0 < n && n <= 21 {
        out = String(digits[0..<n]) + "." + String(digits[n...])
    } else if -6 < n && n <= 0 {
        out = "0." + String(repeating: "0", count: -n) + String(digits)
    } else {
        let e = n - 1
        out = String(digits[0]) + (k > 1 ? "." + String(digits[1...]) : "") + "e" + (e >= 0 ? "+" : "-") + String(Swift.abs(e))
    }
    return negative ? "-" + out : out
}

/// `Number.prototype.toFixed(2)` for the sizes layout writes into font descriptions.
func jsToFixed2(_ x: Double) -> String {
    if !x.isFinite || Swift.abs(x) >= 1e21 { return jsNumber(x) }
    let a = Swift.abs(x)
    let body: String
    let eighths = a * 8
    if eighths == eighths.rounded(.down) && eighths.truncatingRemainder(dividingBy: 2) == 1 {
        // An exact tie (a multiple of 1/8 ending in 5 at the third decimal): toFixed picks the
        // larger candidate, where printf would round to even.
        let n = Int64((a * 100).rounded(.up))
        body = String(n / 100) + "." + (n % 100 < 10 ? "0" : "") + String(n % 100)
    } else {
        // printf rounds the exact binary value, as toFixed does.
        body = String(format: "%.2f", a)
    }
    return x < 0 ? "-" + body : body
}

/// `Number(string)`: StringToNumber (white space trimmed, "" is 0, hex/octal/binary prefixes).
func jsToNumber(_ input: String) -> Double {
    let s = jsTrim(input)
    if s.isEmpty { return 0 }
    switch s {
    case "Infinity", "+Infinity": return .infinity
    case "-Infinity": return -.infinity
    default: break
    }
    let lower = s.lowercased()
    for (prefix, radix) in [("0x", 16), ("0o", 8), ("0b", 2)] where lower.hasPrefix(prefix) {
        let body = lower.dropFirst(2)
        guard !body.isEmpty else { return .nan }
        var v = 0.0
        for ch in body {
            guard let d = ch.hexDigitValue, d < radix else { return .nan }
            v = v * Double(radix) + Double(d)
        }
        return v
    }
    // StrDecimalLiteral: [+-] (digits [. digits] | . digits) [e [+-] digits]
    let u = Array(s.utf8)
    var i = 0
    if i < u.count && (u[i] == 0x2B || u[i] == 0x2D) { i += 1 }
    var intDigits = 0
    while i < u.count && (0x30...0x39).contains(u[i]) { i += 1; intDigits += 1 }
    var fracDigits = 0
    if i < u.count && u[i] == 0x2E {
        i += 1
        while i < u.count && (0x30...0x39).contains(u[i]) { i += 1; fracDigits += 1 }
    }
    if intDigits + fracDigits == 0 { return .nan }
    if i < u.count && (u[i] == 0x65 || u[i] == 0x45) {
        i += 1
        if i < u.count && (u[i] == 0x2B || u[i] == 0x2D) { i += 1 }
        var expDigits = 0
        while i < u.count && (0x30...0x39).contains(u[i]) { i += 1; expDigits += 1 }
        if expDigits == 0 { return .nan }
    }
    if i != u.count { return .nan }
    var t = s
    if t.hasSuffix(".") { t.removeLast() }
    if t.hasPrefix(".") { t = "0" + t }
    if t.hasPrefix("+.") || t.hasPrefix("-.") { t.insert("0", at: t.index(after: t.startIndex)) }
    t = t.replacingOccurrences(of: ".e", with: ".0e").replacingOccurrences(of: ".E", with: ".0E")
    return Double(t) ?? .nan
}

/// JavaScript truthiness of a JSON value.
func jsTruthy(_ v: JSONValue?) -> Bool {
    guard let v else { return false }
    switch v {
    case .null: return false
    case .bool(let b): return b
    case .number(let n): return n != 0 && !n.isNaN
    case .string(let s): return !s.isEmpty
    case .array, .object: return true
    }
}

/// `String(value)` of a JSON value.
func jsString(_ v: JSONValue) -> String {
    switch v {
    case .null: return "null"
    case .bool(let b): return b ? "true" : "false"
    case .number(let n): return jsNumber(n)
    case .string(let s): return s
    case .array(let a): return a.map { $0 == .null ? "" : jsString($0) }.joined(separator: ",")
    case .object: return "[object Object]"
    }
}

/// A sort that keeps the original order of equal elements, as `Array.prototype.sort` does.
func stableSorted<T>(_ items: [T], by less: (T, T) -> Bool) -> [T] {
    items.enumerated().sorted { a, b in
        if less(a.element, b.element) { return true }
        if less(b.element, a.element) { return false }
        return a.offset < b.offset
    }.map(\.element)
}
