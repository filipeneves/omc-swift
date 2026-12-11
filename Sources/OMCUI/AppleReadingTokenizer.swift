#if canImport(Darwin) && canImport(CoreFoundation)
import CoreFoundation
import Foundation
import OMC

/// A ``ReadingTokenizer`` built on the system's Japanese word segmentation
/// (`CFStringTokenizer` with its Latin transcription, turned back into hiragana).
///
/// It needs no dictionary in the app, but the system's readings are less accurate than a
/// morphological analyser's (counters, names and rare readings are often wrong), and long
/// vowels are guessed from the romanisation. Use it for a learner view's fallback, and prefer
/// a dictionary-backed tokenizer where readings matter.
///
/// ```swift
/// let runs = addReadings(parseRich(text), tokenizer: AppleReadingTokenizer())
/// ```
public struct AppleReadingTokenizer: ReadingTokenizer, Sendable {
    /// Creates a tokenizer for Japanese.
    public init() {}

    /// Splits `text` into words; words with kanji carry the system's reading in hiragana.
    public func tokenize(_ text: String) -> [ReadingToken] {
        let ns = text as NSString
        let cf = text as CFString
        let length = CFStringGetLength(cf)
        guard length > 0 else { return [] }
        let locale = CFLocaleCreate(kCFAllocatorDefault, "ja" as CFString)
        guard let tokenizer = CFStringTokenizerCreate(kCFAllocatorDefault, cf, CFRange(location: 0, length: length),
                                                      kCFStringTokenizerUnitWord, locale) else {
            return [ReadingToken(surface: text, reading: nil)]
        }
        var tokens: [ReadingToken] = []
        var cursor = 0
        while CFStringTokenizerAdvanceToNextToken(tokenizer) != [] {
            let range = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            if range.location == kCFNotFound || range.length <= 0 { continue }
            if range.location > cursor {
                tokens.append(ReadingToken(surface: ns.substring(with: NSRange(location: cursor, length: range.location - cursor)), reading: nil))
            }
            let surface = ns.substring(with: NSRange(location: range.location, length: range.length))
            var reading: String?
            if isKanji(surface) {
                let latin = CFStringTokenizerCopyCurrentTokenAttribute(tokenizer, kCFStringTokenizerAttributeLatinTranscription) as? String
                reading = latin.flatMap(Self.hiragana(fromLatin:))
            }
            tokens.append(ReadingToken(surface: surface, reading: reading))
            cursor = range.location + range.length
        }
        if cursor < length {
            tokens.append(ReadingToken(surface: ns.substring(from: cursor), reading: nil))
        }
        return tokens
    }

    /// Hiragana for a Latin transcription such as `"tōkyō"`, or nil when it does not convert
    /// cleanly into kana.
    static func hiragana(fromLatin latin: String) -> String? {
        var plain = ""
        for ch in latin.lowercased() {
            switch ch {
            case "ā", "â": plain += "aa"
            case "ī", "î": plain += "ii"
            case "ū", "û": plain += "uu"
            case "ē", "ê": plain += "ee"
            case "ō", "ô": plain += "ou"
            case "'", "’", "-", " ": continue
            default: plain.append(ch)
            }
        }
        let mutable = NSMutableString(string: plain)
        guard CFStringTransform(mutable, nil, kCFStringTransformLatinHiragana, false) else { return nil }
        let kana = mutable as String
        let ok = !kana.isEmpty && kana.unicodeScalars.allSatisfy { (0x3041...0x309F).contains($0.value) || $0.value == 0x30FC }
        return ok ? kana : nil
    }
}
#endif
