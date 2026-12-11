import Foundation

// The rendering model (spec §4) without the drawing: which masks and texts a page gets in a
// track, in which colours, and what a reader reports back. OMCUI draws a plan with CoreGraphics;
// any other renderer can draw the same plan.

/// Options for rendering a page (the JavaScript library's `RenderOptions`).
public struct RenderOptions: Sendable {
    /// A language from `availableLanguages`, ``OMCTrack/raw``, or ``OMCTrack/learner``.
    public var track: String
    /// Output pixels per image-space pixel (default 1).
    public var scale: Double
    /// Lay out ruby readings (default true).
    public var ruby: Bool
    /// Black-and-white text colours (spec §5.2), without the rest of ``eink``.
    public var blackAndWhite: Bool
    /// E-Ink mode, as in the desktop reader: the page goes to grey with a contrast curve that
    /// sends paper to white and ink to black, masks and text become black or white, feathering
    /// and the SFX halo are left out, and patches are drawn in grey.
    public var eink: Bool
    /// Hides the ruby readings a reader at this level doesn't need (``rubyForLevel(_:level:)``);
    /// 0 shows them all. Applies to every track, the learner view included.
    public var furiganaLevel: Int
    /// Replaces the lettering of a bubble before layout, for example with readings from
    /// ``addReadings(_:tokenizer:)`` in the learner view. Arguments: text, bubble, track.
    /// Runs before ``furiganaLevel``.
    public var transformText: (@Sendable (String, OMCBubble, String) -> String)?
    /// A soft halo in the opposite colour behind SFX lettering that has no stroke, so it stays
    /// legible over art (default true; never in E-Ink mode). Not part of the spec: a reader choice.
    public var sfxHalo: Bool

    /// Creates options.
    public init(track: String, scale: Double = 1, ruby: Bool = true, blackAndWhite: Bool = false, eink: Bool = false,
                furiganaLevel: Int = 0, transformText: (@Sendable (String, OMCBubble, String) -> String)? = nil, sfxHalo: Bool = true) {
        self.track = track
        self.scale = scale
        self.ruby = ruby
        self.blackAndWhite = blackAndWhite
        self.eink = eink
        self.furiganaLevel = furiganaLevel
        self.transformText = transformText
        self.sfxHalo = sfxHalo
    }
}

/// One bubble of a rendered page, in reading order, for hit-testing, notes and overlays.
public struct RenderedBubble: Hashable, Sendable {
    /// Bubble id.
    public var id: String
    /// Reading order within the page.
    public var order: Int
    /// Mask outline as SVG path data, in image space.
    public var path: String
    /// Whether the bubble was masked and lettered in this track.
    public var lettered: Bool
    /// The text box and fitted size, when lettered.
    public var layout: TextLayout?
    /// The translator note for this track, if any (never in `raw` or the learner view).
    public var note: String?
    /// The text is marked draft in this track.
    public var draft: Bool
}

/// What rendering a page returns.
public struct RenderResult: Hashable, Sendable {
    /// Output width in pixels (`page.width × scale`).
    public var width: Double
    /// Output height in pixels (`page.height × scale`).
    public var height: Double
    /// Every bubble, in reading order.
    public var bubbles: [RenderedBubble]
    /// Ids of lettered bubbles whose text overflowed even at 6 px.
    public var overflow: [String]
}

/// One mask to paint, in drawing order (spec §4 step 2).
public struct MaskOperation: Hashable, Sendable {
    /// The bubble.
    public var bubble: OMCBubble
    /// The patch image to draw clipped to ``clip``, when the mask mode is `patch`. If it cannot
    /// be decoded, paint the fill instead (spec §4).
    public var patchPath: String?
    /// Draw the patch in grey with the E-Ink contrast (E-Ink mode).
    public var grayscalePatch: Bool
    /// The mask outline (clip for patches).
    public var clip: MaskOutline
    /// Fill colour (`#RRGGBB[AA]`; black or white in E-Ink mode).
    public var fillColor: String
    /// Gaussian blur radius (σ) in image pixels; 0 for none. The fill outline is already grown
    /// by it, as the reference does.
    public var blur: Double
    /// The outline to fill.
    public var fillOutline: MaskOutline
}

/// One lettered text to draw (spec §4 step 3, §5).
public struct TextOperation: Hashable, Sendable {
    /// The bubble.
    public var bubble: OMCBubble
    /// Its laid-out text.
    public var layout: TextLayout
    /// Glyph colour, `#RRGGBB`.
    public var color: String
    /// Outline colour, when the bubble has a stroke (inverted in E-Ink mode).
    public var strokeColor: String?
    /// Halo colour behind SFX without a stroke, if any.
    public var halo: String?
}

/// Everything a renderer draws for one page, in order: the page image, then ``masks``, then ``texts``.
public struct PagePlan: Hashable, Sendable {
    /// 0-based page index.
    public var pageIndex: Int
    /// The page.
    public var page: OMCPage
    /// Output pixels per image pixel.
    public var scale: Double
    /// Draw the page image through the E-Ink tone curve.
    public var eink: Bool
    /// Masks to paint, in order.
    public var masks: [MaskOperation]
    /// Texts to draw, in order.
    public var texts: [TextOperation]
    /// What a renderer returns for this page.
    public var result: RenderResult
}

/// Black behind white text, white behind anything else (outlines in E-Ink mode, SFX halos).
public func inverseColor(_ color: String) -> String {
    color.uppercased() == "#FFFFFF" ? "#000000" : "#FFFFFF"
}

/// The desktop reader's E-Ink tone curve for one luma value (0–255).
public func einkTone(_ y: Double) -> Double {
    y > 235 ? 255 : y < 24 ? 0 : jsMax(0, jsMin(255, (y - 128) * 1.18 + 128))
}

/// One pixel through the E-Ink curve: luma (BT.601) then the tone curve, stored as a byte the
/// way a canvas does (rounded half to even, clamped).
public func einkPixel(r: UInt8, g: UInt8, b: UInt8) -> UInt8 {
    let t = einkTone(0.299 * Double(r) + 0.587 * Double(g) + 0.114 * Double(b))
    return UInt8(Swift.max(0, Swift.min(255, t.rounded(.toNearestOrEven))))
}

/// A patch pixel in E-Ink mode: `grayscale(1) contrast(1.18)`, as the reference renderer filters it.
public func einkPatchPixel(r: UInt8, g: UInt8, b: UInt8) -> UInt8 {
    let gray = 0.2126 * Double(r) + 0.7152 * Double(g) + 0.0722 * Double(b)
    let v = (gray / 255 - 0.5) * 1.18 + 0.5
    return UInt8(Swift.max(0, Swift.min(255, (v * 255).rounded(.toNearestOrEven))))
}

/// Maps a point on a rendered page (in output pixels) back to image space.
public func toImageSpace(x: Double, y: Double, scale: Double = 1) -> (x: Double, y: Double) {
    (x / scale, y / scale)
}

/// Where the desktop reader puts a bubble's translator-note marker, in image space: a circle of
/// diameter `max(30, 3% of the page width)` overlapping the bubble's top-right corner.
public func noteMarkerRect(_ b: OMCBubble, pageWidth: Double) -> OMCRect {
    let d = jsMax(30, pageWidth * 0.03)
    return OMCRect(x: b.x + b.w - d * 0.7, y: b.y - d * 0.3, w: d, h: d)
}

/// An sRGB colour with components from 0 to 1.
public struct RGBAColor: Hashable, Sendable {
    /// Red, 0–1.
    public var red: Double
    /// Green, 0–1.
    public var green: Double
    /// Blue, 0–1.
    public var blue: Double
    /// Alpha, 0–1.
    public var alpha: Double
    /// Creates a colour.
    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }
    /// Parses `#RRGGBB` or `#RRGGBBAA`; nil for anything else.
    public init?(hex: String) {
        guard isHexColor(jsTrim(hex)) else { return nil }
        let u = Array(jsTrim(hex).utf8.dropFirst())
        func c(_ i: Int) -> Double { Double(Int(String(decoding: u[i..<i + 2], as: UTF8.self), radix: 16) ?? 0) / 255 }
        self.init(red: c(0), green: c(2), blue: c(4), alpha: u.count == 8 ? c(6) : 1)
    }
}

/// Plans one page (0-based `pageIndex`) in a track: the masks and lettering of every bubble
/// that has text in the track, in reading order. Bubbles without text in the track are left
/// exactly as the image shows them.
///
/// - Parameters:
///   - families: family name per font id of the embedded fonts that loaded (see OMCUI's font set).
///   - measurer: advance widths for layout.
public func planPage(_ manifest: OMCManifest, pageIndex: Int, options: RenderOptions, families: [String: String] = [:],
                     measurer: any TextMeasurer) throws -> PagePlan {
    guard manifest.pages.indices.contains(pageIndex) else { throw OMCError(.invalid, "No page \(pageIndex).") }
    let page = manifest.pages[pageIndex]
    let track = options.track
    let lang = layoutLanguage(manifest, track: track)
    let eink = options.eink
    let bubbles = sortedBubbles(page)
    let lettered = track == OMCTrack.raw ? [] : bubbles.filter { letteringFor($0, track: track) != nil }

    var masks: [MaskOperation] = []
    for b in lettered {
        let mode = b.maskMode ?? .fill
        if mode == .none { continue }
        var patch: String?
        if mode == .patch, let p = b.patchPath, !p.isEmpty { patch = p }
        let feather = eink ? 0 : (b.feather ?? 0)
        let fill = eink ? (luminance(b.fillColor) > 0.4 ? "#FFFFFF" : "#000000") : b.fillColor
        masks.append(MaskOperation(
            bubble: b, patchPath: patch, grayscalePatch: eink, clip: maskOutline(b), fillColor: fill,
            blur: feather > 0 ? feather / 2 : 0, fillOutline: feather > 0 ? maskOutline(b, grow: feather / 2) : maskOutline(b)
        ))
    }

    var texts: [TextOperation] = []
    var out: [RenderedBubble] = []
    var overflow: [String] = []
    let layoutOptions = LayoutOptions(fonts: manifest.fonts, families: families, ruby: options.ruby)
    for b in bubbles {
        var text = letteringFor(b, track: track)
        let isLettered = text != nil && track != OMCTrack.raw
        var layout: TextLayout?
        if isLettered, var t = text {
            if let transform = options.transformText { t = transform(t, b, track) }
            if options.furiganaLevel != 0 { t = rubyForLevel(t, level: options.furiganaLevel) }
            text = t
            let l = layoutBubbleText(b, text: t, language: lang, measurer: measurer, options: layoutOptions)
            layout = l
            let color = textColorOf(b, blackAndWhite: eink || options.blackAndWhite)
            let hasStroke = (b.stroke?.width ?? 0) > 0
            texts.append(TextOperation(
                bubble: b, layout: l, color: color,
                strokeColor: hasStroke ? (eink ? inverseColor(color) : b.stroke!.color) : nil,
                halo: !eink && !hasStroke && b.role == .sfx && options.sfxHalo ? inverseColor(color) : nil
            ))
            if !l.fits { overflow.append(b.id) }
        }
        let note = track != OMCTrack.learner && track != OMCTrack.raw ? b.notes[track] : nil
        out.append(RenderedBubble(
            id: b.id, order: b.order, path: maskPath(b), lettered: isLettered, layout: layout,
            note: note.flatMap { jsTrim($0).isEmpty ? nil : $0 }, draft: b.review?[track] == .draft
        ))
    }
    let result = RenderResult(width: page.width * options.scale, height: page.height * options.scale, bubbles: out, overflow: overflow)
    return PagePlan(pageIndex: pageIndex, page: page, scale: options.scale, eink: eink, masks: masks, texts: texts, result: result)
}
