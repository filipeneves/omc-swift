import Foundation

// A small JSON layer of our own, so the reader can find duplicate keys, bound nesting depth,
// keep unknown members (spec §7.2) and key order, and write the same bytes every time.

/// A JSON value. Objects keep their key order.
public enum JSONValue: Hashable, Sendable {
    /// `null`.
    case null
    /// `true` or `false`.
    case bool(Bool)
    /// A number (always a double, as in JavaScript).
    case number(Double)
    /// A string.
    case string(String)
    /// An array.
    case array([JSONValue])
    /// An object, members in document order.
    case object(OrderedMap<JSONValue>)

    /// The string, if this is a string.
    public var stringValue: String? { if case .string(let s) = self { return s } else { return nil } }
    /// The number, if this is a number.
    public var numberValue: Double? { if case .number(let n) = self { return n } else { return nil } }
    /// The Boolean, if this is a Boolean.
    public var boolValue: Bool? { if case .bool(let b) = self { return b } else { return nil } }
    /// The elements, if this is an array.
    public var arrayValue: [JSONValue]? { if case .array(let a) = self { return a } else { return nil } }
    /// The members, if this is an object.
    public var objectValue: OrderedMap<JSONValue>? { if case .object(let o) = self { return o } else { return nil } }
    /// Whether this is `null`.
    public var isNull: Bool { self == .null }
}

/// A string-keyed map that keeps insertion order, like a JavaScript object. Keys compare
/// exactly, code point by code point (JSON and BCP 47 tags do not use canonical equivalence).
///
/// Used for JSON objects and for the per-language maps of the manifest (`translations`,
/// `notes`, `fontIds`, `review`, `rights.translations`). Equality ignores order.
public struct OrderedMap<Value> {
    /// Keys in insertion order.
    public private(set) var keys: [String] = []
    private var storage: [Value] = []
    private var index: [ExactKey: Int] = [:]

    /// An empty map.
    public init() {}

    /// A map with these entries; a repeated key keeps its first position and its last value.
    public init<S: Sequence>(_ entries: S) where S.Element == (String, Value) {
        for (k, v) in entries { self[k] = v }
    }

    /// The value for a key (exact match), or nil. Setting nil removes the key.
    public subscript(key: String) -> Value? {
        get { index[ExactKey(key)].map { storage[$0] } }
        set {
            let k = ExactKey(key)
            if let newValue {
                if let i = index[k] {
                    storage[i] = newValue
                } else {
                    index[k] = storage.count
                    keys.append(key)
                    storage.append(newValue)
                }
            } else if let i = index[k] {
                keys.remove(at: i)
                storage.remove(at: i)
                index = [:]
                for (j, key) in keys.enumerated() { index[ExactKey(key)] = j }
            }
        }
    }

    /// The values, in key order.
    public var values: [Value] { storage }
    /// The number of entries.
    public var count: Int { storage.count }
    /// Whether there are no entries.
    public var isEmpty: Bool { storage.isEmpty }
    /// Whether the key is present (exact match).
    public func contains(_ key: String) -> Bool { index[ExactKey(key)] != nil }

    /// The first key equal to `key` when compared case-insensitively (BCP 47 tags, spec §2.3).
    public func key(matchingCaseInsensitive key: String) -> String? {
        let want = key.lowercased()
        return keys.first { exactEqual($0.lowercased(), want) }
    }

    /// The entries as an array of pairs.
    public var entries: [(key: String, value: Value)] { Array(zip(keys, storage)).map { (key: $0.0, value: $0.1) } }

    /// The values transformed, keeping keys and order.
    public func mapValues<T>(_ transform: (Value) throws -> T) rethrows -> OrderedMap<T> {
        var out = OrderedMap<T>()
        for (k, v) in zip(keys, storage) { out[k] = try transform(v) }
        return out
    }

    /// The entries that satisfy a predicate, keeping order.
    public func filter(_ isIncluded: (String, Value) throws -> Bool) rethrows -> OrderedMap<Value> {
        var out = OrderedMap<Value>()
        for (k, v) in zip(keys, storage) where try isIncluded(k, v) { out[k] = v }
        return out
    }
}

extension OrderedMap: Sequence {
    /// Iterates entries in order.
    public func makeIterator() -> IndexingIterator<[(key: String, value: Value)]> { entries.makeIterator() }
}

extension OrderedMap: ExpressibleByDictionaryLiteral {
    /// Creates a map from a literal, keeping its order.
    public init(dictionaryLiteral elements: (String, Value)...) { self.init(elements) }
}

extension OrderedMap: Equatable where Value: Equatable {
    /// Same keys with equal values, in any order.
    public static func == (a: OrderedMap, b: OrderedMap) -> Bool {
        guard a.count == b.count else { return false }
        for (k, v) in zip(a.keys, a.storage) {
            guard let w = b[k], w == v else { return false }
        }
        return true
    }
}

extension OrderedMap: Hashable where Value: Hashable {
    /// Hashes the entries, ignoring order.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(count)
        var acc = 0
        for (k, v) in zip(keys, storage) {
            var h = Hasher()
            h.combine(ExactKey(k))
            h.combine(v)
            acc ^= h.finalize()
        }
        hasher.combine(acc)
    }
}

extension OrderedMap: Sendable where Value: Sendable {}

extension OrderedMap: CustomStringConvertible {
    /// A readable form.
    public var description: String {
        "[" + zip(keys, storage).map { "\"\($0)\": \($1)" }.joined(separator: ", ") + "]"
    }
}

/// A dictionary key that compares strings scalar by scalar.
struct ExactKey: Hashable, Sendable {
    let string: String
    init(_ s: String) { string = s }
    static func == (a: ExactKey, b: ExactKey) -> Bool { exactEqual(a.string, b.string) }
    func hash(into hasher: inout Hasher) {
        for u in string.unicodeScalars { hasher.combine(u.value) }
    }
}

// MARK: - Parsing

/// Why JSON text could not be parsed.
public struct JSONParseError: Error, Hashable, Sendable {
    /// Byte offset in the UTF-8 text.
    public let offset: Int
    /// What went wrong.
    public let reason: String
}

/// Parses JSON text as `JSON.parse` does (a leading byte-order mark is skipped).
///
/// - Parameter maxDepth: nesting depth at which parsing stops with an error (guards the stack).
public func parseJSON(_ text: String, maxDepth: Int = 512) throws -> JSONValue {
    var p = JSONParser(bytes: Array(text.utf8), maxDepth: maxDepth)
    return try p.parseDocument()
}

/// Parses JSON text and reports the first repeated key in one object, in text order.
public func parseJSONReportingDuplicates(_ text: String, maxDepth: Int = 512) throws -> (value: JSONValue, duplicateKey: String?) {
    var p = JSONParser(bytes: Array(text.utf8), maxDepth: maxDepth)
    let v = try p.parseDocument()
    return (v, p.duplicate)
}

struct JSONParser {
    let bytes: [UInt8]
    let maxDepth: Int
    var i = 0
    var depth = 0
    var duplicate: String?

    init(bytes: [UInt8], maxDepth: Int) {
        self.bytes = bytes
        self.maxDepth = maxDepth
    }

    func fail(_ reason: String) -> JSONParseError { JSONParseError(offset: i, reason: reason) }

    mutating func parseDocument() throws -> JSONValue {
        if bytes.count >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF { i = 3 }
        skipSpace()
        let v = try parseValue()
        skipSpace()
        if i != bytes.count { throw fail("unexpected data after the value") }
        return v
    }

    mutating func skipSpace() {
        while i < bytes.count {
            switch bytes[i] {
            case 0x20, 0x09, 0x0A, 0x0D: i += 1
            default: return
            }
        }
    }

    mutating func parseValue() throws -> JSONValue {
        guard i < bytes.count else { throw fail("unexpected end") }
        switch bytes[i] {
        case UInt8(ascii: "{"): return try parseObject()
        case UInt8(ascii: "["): return try parseArray()
        case UInt8(ascii: "\""): return .string(try parseString())
        case UInt8(ascii: "t"): try literal("true"); return .bool(true)
        case UInt8(ascii: "f"): try literal("false"); return .bool(false)
        case UInt8(ascii: "n"): try literal("null"); return .null
        default: return .number(try parseNumber())
        }
    }

    mutating func literal(_ word: String) throws {
        let w = Array(word.utf8)
        guard i + w.count <= bytes.count, Array(bytes[i..<i + w.count]) == w else { throw fail("invalid literal") }
        i += w.count
    }

    mutating func enter() throws {
        depth += 1
        if depth > maxDepth { throw fail("nested too deeply") }
    }

    mutating func parseObject() throws -> JSONValue {
        try enter()
        defer { depth -= 1 }
        i += 1
        var out = OrderedMap<JSONValue>()
        var seen = Set<ExactKey>()
        skipSpace()
        if i < bytes.count && bytes[i] == UInt8(ascii: "}") {
            i += 1
            return .object(out)
        }
        while true {
            skipSpace()
            guard i < bytes.count, bytes[i] == UInt8(ascii: "\"") else { throw fail("expected a key") }
            let key = try parseString()
            if !seen.insert(ExactKey(key)).inserted && duplicate == nil { duplicate = key }
            skipSpace()
            guard i < bytes.count, bytes[i] == UInt8(ascii: ":") else { throw fail("expected ':'") }
            i += 1
            skipSpace()
            out[key] = try parseValue()
            skipSpace()
            guard i < bytes.count else { throw fail("unexpected end") }
            if bytes[i] == UInt8(ascii: ",") {
                i += 1
                continue
            }
            if bytes[i] == UInt8(ascii: "}") {
                i += 1
                return .object(out)
            }
            throw fail("expected ',' or '}'")
        }
    }

    mutating func parseArray() throws -> JSONValue {
        try enter()
        defer { depth -= 1 }
        i += 1
        var out: [JSONValue] = []
        skipSpace()
        if i < bytes.count && bytes[i] == UInt8(ascii: "]") {
            i += 1
            return .array(out)
        }
        while true {
            skipSpace()
            out.append(try parseValue())
            skipSpace()
            guard i < bytes.count else { throw fail("unexpected end") }
            if bytes[i] == UInt8(ascii: ",") {
                i += 1
                continue
            }
            if bytes[i] == UInt8(ascii: "]") {
                i += 1
                return .array(out)
            }
            throw fail("expected ',' or ']'")
        }
    }

    mutating func hex4() throws -> UInt32 {
        guard i + 4 <= bytes.count else { throw fail("bad \\u escape") }
        var v: UInt32 = 0
        for k in 0..<4 {
            let c = bytes[i + k]
            let d: UInt32
            switch c {
            case 0x30...0x39: d = UInt32(c - 0x30)
            case 0x41...0x46: d = UInt32(c - 0x41 + 10)
            case 0x61...0x66: d = UInt32(c - 0x61 + 10)
            default: throw fail("bad \\u escape")
            }
            v = v * 16 + d
        }
        i += 4
        return v
    }

    mutating func parseString() throws -> String {
        i += 1
        var raw: [UInt8] = []
        var scalars = String.UnicodeScalarView()
        func flushRaw() {
            if !raw.isEmpty {
                scalars.append(contentsOf: String(decoding: raw, as: UTF8.self).unicodeScalars)
                raw.removeAll(keepingCapacity: true)
            }
        }
        while true {
            guard i < bytes.count else { throw fail("unterminated string") }
            let c = bytes[i]
            if c == UInt8(ascii: "\"") {
                i += 1
                break
            }
            if c < 0x20 { throw fail("control character in string") }
            if c != UInt8(ascii: "\\") {
                raw.append(c)
                i += 1
                continue
            }
            flushRaw()
            i += 1
            guard i < bytes.count else { throw fail("unterminated string") }
            let e = bytes[i]
            i += 1
            switch e {
            case UInt8(ascii: "\""): scalars.append("\"")
            case UInt8(ascii: "\\"): scalars.append("\\")
            case UInt8(ascii: "/"): scalars.append("/")
            case UInt8(ascii: "b"): scalars.append("\u{08}")
            case UInt8(ascii: "f"): scalars.append("\u{0C}")
            case UInt8(ascii: "n"): scalars.append("\n")
            case UInt8(ascii: "r"): scalars.append("\r")
            case UInt8(ascii: "t"): scalars.append("\t")
            case UInt8(ascii: "u"):
                let u = try hex4()
                if (0xD800...0xDBFF).contains(u), i + 6 <= bytes.count, bytes[i] == UInt8(ascii: "\\"), bytes[i + 1] == UInt8(ascii: "u") {
                    let save = i
                    i += 2
                    let low = try hex4()
                    if (0xDC00...0xDFFF).contains(low) {
                        scalars.append(Unicode.Scalar(0x10000 + ((u - 0xD800) << 10) + (low - 0xDC00))!)
                    } else {
                        // A lone surrogate cannot live in a Swift string.
                        scalars.append("\u{FFFD}")
                        i = save
                    }
                } else if let s = Unicode.Scalar(u) {
                    scalars.append(s)
                } else {
                    scalars.append("\u{FFFD}")
                }
            default:
                throw fail("bad escape")
            }
        }
        flushRaw()
        return String(scalars)
    }

    mutating func parseNumber() throws -> Double {
        let start = i
        if i < bytes.count && bytes[i] == UInt8(ascii: "-") { i += 1 }
        guard i < bytes.count else { throw fail("bad number") }
        if bytes[i] == UInt8(ascii: "0") {
            i += 1
        } else if (0x31...0x39).contains(bytes[i]) {
            while i < bytes.count && (0x30...0x39).contains(bytes[i]) { i += 1 }
        } else {
            throw fail("unexpected character")
        }
        if i < bytes.count && bytes[i] == UInt8(ascii: ".") {
            i += 1
            let s = i
            while i < bytes.count && (0x30...0x39).contains(bytes[i]) { i += 1 }
            if i == s { throw fail("bad number") }
        }
        if i < bytes.count && (bytes[i] == UInt8(ascii: "e") || bytes[i] == UInt8(ascii: "E")) {
            i += 1
            if i < bytes.count && (bytes[i] == UInt8(ascii: "+") || bytes[i] == UInt8(ascii: "-")) { i += 1 }
            let s = i
            while i < bytes.count && (0x30...0x39).contains(bytes[i]) { i += 1 }
            if i == s { throw fail("bad number") }
        }
        let text = String(decoding: bytes[start..<i], as: UTF8.self)
        guard let d = Double(text) else { throw fail("bad number") }
        return d
    }
}

/// The deepest nesting of `{` and `[` outside strings, counted on the raw text as the
/// reference reader does before parsing (spec §8.1).
public func jsonNestingDepth(_ utf8: [UInt8]) -> Int {
    var depth = 0
    var maxDepth = 0
    var inString = false
    var i = 0
    while i < utf8.count {
        let c = utf8[i]
        if inString {
            if c == 0x5C { i += 1 } else if c == 0x22 { inString = false }
        } else if c == 0x22 {
            inString = true
        } else if c == 0x7B || c == 0x5B {
            depth += 1
            maxDepth = Swift.max(maxDepth, depth)
        } else if c == 0x7D || c == 0x5D {
            depth -= 1
        }
        i += 1
    }
    return maxDepth
}

// MARK: - Writing

/// Serialises a value as `JSON.stringify(value, null, indent)` does: members in order, numbers
/// in ECMAScript form, non-finite numbers as `null`. `indent` 0 gives compact output.
public func serializeJSON(_ value: JSONValue, indent: Int = 2) -> String {
    var out = ""
    writeJSON(value, indent: indent, level: 0, into: &out)
    return out
}

private func writeJSON(_ value: JSONValue, indent: Int, level: Int, into out: inout String) {
    let nl = indent > 0
    let pad = { (n: Int) in String(repeating: " ", count: n * indent) }
    switch value {
    case .null: out += "null"
    case .bool(let b): out += b ? "true" : "false"
    case .number(let n): out += n.isFinite ? jsNumber(n) : "null"
    case .string(let s): writeJSONString(s, into: &out)
    case .array(let a):
        if a.isEmpty {
            out += "[]"
            return
        }
        out += "["
        for (k, v) in a.enumerated() {
            if k > 0 { out += "," }
            if nl { out += "\n" + pad(level + 1) }
            writeJSON(v, indent: indent, level: level + 1, into: &out)
        }
        if nl { out += "\n" + pad(level) }
        out += "]"
    case .object(let o):
        if o.isEmpty {
            out += "{}"
            return
        }
        out += "{"
        for (k, (key, v)) in o.entries.enumerated() {
            if k > 0 { out += "," }
            if nl { out += "\n" + pad(level + 1) }
            writeJSONString(key, into: &out)
            out += nl ? ": " : ":"
            writeJSON(v, indent: indent, level: level + 1, into: &out)
        }
        if nl { out += "\n" + pad(level) }
        out += "}"
    }
}

private func writeJSONString(_ s: String, into out: inout String) {
    var v = String.UnicodeScalarView()
    v.append("\"")
    for u in s.unicodeScalars {
        switch u {
        case "\"": v.append(contentsOf: "\\\"".unicodeScalars)
        case "\\": v.append(contentsOf: "\\\\".unicodeScalars)
        case "\u{08}": v.append(contentsOf: "\\b".unicodeScalars)
        case "\u{0C}": v.append(contentsOf: "\\f".unicodeScalars)
        case "\n": v.append(contentsOf: "\\n".unicodeScalars)
        case "\r": v.append(contentsOf: "\\r".unicodeScalars)
        case "\t": v.append(contentsOf: "\\t".unicodeScalars)
        default:
            if u.value < 0x20 {
                let hex = String(u.value, radix: 16)
                v.append(contentsOf: ("\\u" + String(repeating: "0", count: 4 - hex.count) + hex).unicodeScalars)
            } else {
                v.append(u)
            }
        }
    }
    v.append("\"")
    out.unicodeScalars.append(contentsOf: v)
}
