#if canImport(CoreText) && canImport(CoreGraphics)
import CoreGraphics
import CoreText
import Foundation
import OMC

/// A thread-safe counter for unique font family keys.
private final class FontSequenceCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func next() -> Int {
        lock.lock()
        defer { lock.unlock() }
        value += 1
        return value
    }
}

private let fontSequence = FontSequenceCounter()

/// The embedded fonts of one chapter, loaded for that chapter only (spec §5.2, §8.4).
///
/// Each font is turned into a `CTFontDescriptor` with `CTFontManagerCreateFontDescriptorFromData`.
/// Nothing is registered with the font manager, so the fonts are never installed system-wide
/// and are invisible to other documents and apps. CoreText parses the font data itself, as it
/// does for web fonts in WebKit. Only fonts whose signature matched their format when the file
/// was opened get here (``readOMC(_:)`` drops the others).
public final class OMCFontSet: @unchecked Sendable {
    /// Family key per font id, for ``LayoutOptions/families``. Keys are unique to this set.
    public let families: [String: String]
    /// Fonts that could not be loaded, as sentences (a system font is used for them).
    public let warnings: [String]
    let descriptors: [String: CTFontDescriptor]

    /// Loads the embedded fonts of a chapter. Fonts that fail to load become warnings.
    public init(file: OMCFile) {
        let seq = fontSequence.next()
        var families: [String: String] = [:]
        var descriptors: [String: CTFontDescriptor] = [:]
        var warnings: [String] = []
        for f in file.manifest.fonts {
            let safeId = String(f.id.unicodeScalars.map { u -> Character in
                (0x41...0x5A).contains(u.value) || (0x61...0x7A).contains(u.value) || (0x30...0x39).contains(u.value) || u == "_" || u == "-" ? Character(u) : "_"
            })
            let key = "omc\(seq)-\(safeId)"
            guard let data = try? file.read(f.filePath),
                  let descriptor = CTFontManagerCreateFontDescriptorFromData(data as CFData) else {
                warnings.append("Font \"\(f.id)\" could not be loaded; a system font is used.")
                continue
            }
            descriptors[key] = descriptor
            families[f.id] = key
        }
        self.families = families
        self.descriptors = descriptors
        self.warnings = warnings
    }
}

/// A CoreText font for a ``FontSpec``, with the synthetic styles a browser would apply.
public struct ResolvedFont: @unchecked Sendable {
    /// The font, at the spec's size (with an oblique matrix when italic had to be synthesised).
    public let font: CTFont
    /// Extra outline width for synthetic bold (0 when the face is bold enough).
    public let syntheticBold: CGFloat
}

/// Turns layout ``FontSpec``s into CoreText fonts: the chapter's embedded font when the spec
/// names one, else a system font suitable for the language (spec §5.2). Caches fonts and
/// measurements. Thread-safe.
public final class OMCFontResolver: @unchecked Sendable {
    /// The chapter's embedded fonts, if loaded.
    public let fontSet: OMCFontSet?
    /// A family to use instead of the system font for languages other than Chinese, Japanese
    /// and Korean (the desktop reader prefers a comic face such as "Comic Neue"). Nil uses the
    /// system font. Must be installed or registered by the app.
    public let latinFallbackFamily: String?
    private let lock = NSLock()
    private var fonts: [FontSpec: ResolvedFont] = [:]
    private var widths: [WidthKey: Double] = [:]

    private struct WidthKey: Hashable {
        let text: String
        let font: FontSpec
    }

    /// Creates a resolver.
    public init(fontSet: OMCFontSet? = nil, latinFallbackFamily: String? = nil) {
        self.fontSet = fontSet
        self.latinFallbackFamily = latinFallbackFamily
    }

    /// The CoreText font for a spec.
    public func font(for spec: FontSpec) -> ResolvedFont {
        lock.lock()
        if let f = fonts[spec] {
            lock.unlock()
            return f
        }
        lock.unlock()
        let f = makeFont(spec)
        lock.lock()
        if fonts.count > 512 { fonts.removeAll(keepingCapacity: true) }
        fonts[spec] = f
        lock.unlock()
        return f
    }

    /// The advance width of `text` (no letter spacing), cached.
    public func width(of text: String, font spec: FontSpec) -> Double {
        let key = WidthKey(text: text, font: spec)
        lock.lock()
        if let w = widths[key] {
            lock.unlock()
            return w
        }
        lock.unlock()
        let line = self.line(text, font: spec, kern: 0)
        let w = Double(CTLineGetTypographicBounds(line, nil, nil, nil))
        lock.lock()
        if widths.count > 8192 { widths.removeAll(keepingCapacity: true) }
        widths[key] = w
        lock.unlock()
        return w
    }

    /// A CoreText line for drawing or measuring: the resolved font, the language (for CJK glyph
    /// variants and fallback), colours taken from the context, and `kern` after each character.
    public func line(_ text: String, font spec: FontSpec, kern: CGFloat) -> CTLine {
        let resolved = font(for: spec)
        var attributes: [CFString: Any] = [
            kCTFontAttributeName: resolved.font,
            kCTForegroundColorFromContextAttributeName: true,
        ]
        if kern != 0 { attributes[kCTKernAttributeName] = kern }
        if let lang = languageAttribute(spec.language) { attributes[kCTLanguageAttributeName] = lang as CFString }
        let string = CFAttributedStringCreate(kCFAllocatorDefault, text as CFString, attributes as CFDictionary)!
        return CTLineCreateWithAttributedString(string)
    }

    private func languageAttribute(_ lang: String) -> String? {
        let primary = lang.split(separator: "-").first.map(String.init)?.lowercased() ?? ""
        guard (2...3).contains(primary.count), primary != "und" else { return nil }
        return lang
    }

    /// CSS weight to CoreText's weight trait (the values UIFont.Weight uses).
    private func weightTrait(_ weight: Int) -> CGFloat {
        switch weight {
        case ..<350: return -0.4
        case ..<450: return 0
        case ..<550: return 0.23
        case ..<650: return 0.3
        case ..<750: return 0.4
        case ..<850: return 0.56
        default: return 0.62
        }
    }

    private func systemBase(_ spec: FontSpec, size: CGFloat) -> CTFont {
        let primary = spec.language.split(separator: "-").first.map(String.init)?.lowercased() ?? ""
        let cjk = ["ja", "zh", "ko"].contains(primary)
        if !cjk, let family = latinFallbackFamily {
            let f = CTFontCreateWithName(family as CFString, size, nil)
            if (CTFontCopyFamilyName(f) as String) == family { return f }
        }
        let lang: CFString? = languageAttribute(spec.language).map { $0 as CFString }
        return CTFontCreateUIFontForLanguage(.system, size, lang) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
    }

    private func makeFont(_ spec: FontSpec) -> ResolvedFont {
        let size = CGFloat(spec.size)
        var base: CTFont
        if let family = spec.family, let descriptor = fontSet?.descriptors[family] {
            // Missing glyphs fall back to fonts suited to the language (spec §5.2).
            var d = descriptor
            let system = systemBase(spec, size: size)
            if let lang = languageAttribute(spec.language) {
                let cascade = CTFontCopyDefaultCascadeListForLanguages(system, [lang] as CFArray)
                if let cascade {
                    d = CTFontDescriptorCreateCopyWithAttributes(descriptor, [kCTFontCascadeListAttribute: cascade] as CFDictionary)
                }
            }
            base = CTFontCreateWithFontDescriptor(d, size, nil)
        } else {
            let system = systemBase(spec, size: size)
            let traits: [CFString: Any] = [kCTFontWeightTrait: weightTrait(spec.weight)]
            let d = CTFontDescriptorCreateCopyWithAttributes(CTFontCopyFontDescriptor(system), [kCTFontTraitsAttribute: traits] as CFDictionary)
            base = CTFontCreateWithFontDescriptor(d, size, nil)
        }
        // Italic: the face's own, else an oblique (as browsers synthesise it).
        if spec.italic && !CTFontGetSymbolicTraits(base).contains(.traitItalic) {
            if let italic = CTFontCreateCopyWithSymbolicTraits(base, size, nil, .traitItalic, .traitItalic),
               CTFontGetSymbolicTraits(italic).contains(.traitItalic), spec.family == nil {
                base = italic
            } else {
                var skew = CGAffineTransform(a: 1, b: 0, c: 0.25, d: 1, tx: 0, ty: 0)
                base = CTFontCreateCopyWithAttributes(base, size, &skew, nil)
            }
        }
        // Bold: an embedded single-weight face gets synthetic emboldening, as in browsers
        // (Skia's outset: 1/24 em at 9 px down to 1/32 em at 36 px and above).
        var synthetic: CGFloat = 0
        if spec.family != nil && spec.weight >= 600 {
            let traits = CTFontCopyTraits(base) as NSDictionary
            let faceWeight = (traits[kCTFontWeightTrait as String] as? NSNumber)?.doubleValue ?? 0
            if faceWeight < 0.2 {
                let t = min(max((spec.size - 9) / 27, 0), 1)
                synthetic = size * CGFloat((1.0 / 24) + t * ((1.0 / 32) - (1.0 / 24)))
            }
        }
        return ResolvedFont(font: base, syntheticBold: synthetic)
    }
}

/// Measures advance widths with CoreText, for ``layoutBubbleText(_:text:language:measurer:options:)``.
/// Uses the chapter's embedded fonts through an ``OMCFontResolver``.
public struct CoreTextMeasurer: TextMeasurer {
    /// The fonts it measures with.
    public let resolver: OMCFontResolver

    /// A measurer over a resolver (by default: system fonts only).
    public init(resolver: OMCFontResolver = OMCFontResolver()) {
        self.resolver = resolver
    }

    /// The advance width of `text` in `font`, in image pixels.
    public func measure(_ text: String, font: FontSpec) -> Double {
        resolver.width(of: text, font: font)
    }
}
#endif
