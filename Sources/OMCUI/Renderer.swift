#if canImport(CoreGraphics) && canImport(CoreText) && canImport(ImageIO)
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import OMC

/// Image decoding with ImageIO, downsampled to the size it is drawn at.
public enum OMCImageDecoder {
    /// Decodes the first frame of a WebP, PNG or JPEG image. With `maxPixelSize`, the image is
    /// downsampled while decoding so its longer side is at most that many pixels (it is never
    /// enlarged). The stored orientation is kept: image space is the stored image (spec §3).
    public static func decode(_ data: Data, maxPixelSize: Int? = nil) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0 else { return nil }
        if let maxPixelSize, maxPixelSize > 0 {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
                kCGImageSourceCreateThumbnailWithTransform: false,
                kCGImageSourceShouldCacheImmediately: true,
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }
}

/// A rendered page: the image and what the renderer reports about it.
public struct RenderedPage: @unchecked Sendable {
    /// The page, `round(page.width × scale)` by `round(page.height × scale)` pixels, in sRGB.
    public let image: CGImage
    /// Bubbles, notes, layouts and overflow (the same as the JavaScript library's result).
    public let result: RenderResult
}

private final class ImageCache: @unchecked Sendable {
    let cache = NSCache<NSString, CGImage>()
    init() { cache.countLimit = 16 }
}

/// Draws pages of a chapter with CoreGraphics and CoreText, following the rendering model
/// (spec §4) and the text layout profile (spec §5). Thread-safe: render from any thread or task.
///
/// ```swift
/// let file = try OMCFile(contentsOf: url)
/// let renderer = OMCRenderer(file: file)          // loads the embedded fonts for this file
/// let page = try renderer.render(pageIndex: 0, options: RenderOptions(track: "en", scale: 2))
/// page.image                                      // CGImage
/// page.result.overflow                            // bubbles whose text did not fit
/// ```
public final class OMCRenderer: @unchecked Sendable {
    /// The chapter.
    public let file: OMCFile
    /// Its embedded fonts, loaded for this chapter only.
    public let fonts: OMCFontSet
    /// Fonts for layout specs.
    public let resolver: OMCFontResolver
    /// The measurer layout uses.
    public let measurer: CoreTextMeasurer
    private let images = ImageCache()

    /// Creates a renderer and loads the chapter's embedded fonts.
    ///
    /// - Parameter latinFallbackFamily: an installed family to use instead of the system font
    ///   for non-CJK text when a bubble has no embedded font.
    public init(file: OMCFile, latinFallbackFamily: String? = nil) {
        self.file = file
        fonts = OMCFontSet(file: file)
        resolver = OMCFontResolver(fontSet: fonts, latinFallbackFamily: latinFallbackFamily)
        measurer = CoreTextMeasurer(resolver: resolver)
    }

    /// Warnings of the file plus fonts that failed to load.
    public var warnings: [String] { file.warnings + fonts.warnings }

    /// Lays out a page without drawing it.
    public func plan(pageIndex: Int, options: RenderOptions) throws -> PagePlan {
        try planPage(file.manifest, pageIndex: pageIndex, options: options, families: fonts.families, measurer: measurer)
    }

    /// Renders a page into a new bitmap of `round(width × scale)` by `round(height × scale)` pixels.
    public func render(pageIndex: Int, options: RenderOptions) throws -> RenderedPage {
        guard file.manifest.pages.indices.contains(pageIndex) else { throw OMCError(.invalid, "No page \(pageIndex).") }
        let page = file.manifest.pages[pageIndex]
        let w = Swift.max(1, Int((page.width * options.scale).rounded(.toNearestOrAwayFromZero)))
        let h = Swift.max(1, Int((page.height * options.scale).rounded(.toNearestOrAwayFromZero)))
        guard let ctx = Self.bitmapContext(width: w, height: h) else { throw OMCError(.invalid, "Could not create a \(w)×\(h) bitmap.") }
        let result = try draw(pageIndex: pageIndex, options: options, in: ctx)
        guard let image = ctx.makeImage() else { throw OMCError(.invalid, "Could not create the page image.") }
        return RenderedPage(image: image, result: result)
    }

    /// Draws a page into a context, at `options.scale` output units per image pixel, with the
    /// page's top-left corner at the origin of the current user space.
    ///
    /// - Parameter flipped: pass true when the context's y axis already points down (UIKit's
    ///   `UIGraphicsImageRenderer` and `UIView.draw(_:)` contexts); false for a plain
    ///   CoreGraphics context (bitmap, PDF), whose y axis points up.
    @discardableResult
    public func draw(pageIndex: Int, options: RenderOptions, in ctx: CGContext, flipped: Bool = false) throws -> RenderResult {
        let plan = try self.plan(pageIndex: pageIndex, options: options)
        let page = plan.page
        let scale = CGFloat(options.scale)
        let outW = CGFloat(page.width) * scale
        let outH = CGFloat(page.height) * scale

        ctx.saveGState()
        defer { ctx.restoreGState() }
        if !flipped {
            ctx.translateBy(x: 0, y: outH)
            ctx.scaleBy(x: 1, y: -1)
        }
        ctx.setFillColor(Self.color("#FFFFFF"))
        ctx.fill(CGRect(x: 0, y: 0, width: outW, height: outH))
        ctx.interpolationQuality = .high

        // Spec §3: image space maps onto the stored image by scaling, whatever its pixel size.
        let pageRect = CGRect(x: 0, y: 0, width: outW, height: outH)
        guard let image = decodedImage(page.imagePath, drawnAt: pageRect.size, deviceScale: Self.deviceScale(ctx)) else {
            throw OMCError(.image, "\(page.imagePath) could not be decoded.")
        }
        if plan.eink {
            let pw = Swift.max(1, Int(outW.rounded()))
            let ph = Swift.max(1, Int(outH.rounded()))
            if let grey = Self.processed(image, width: pw, height: ph, background: true, transform: einkPixel) {
                Self.drawImage(grey, in: pageRect, ctx)
            } else {
                Self.drawImage(image, in: pageRect, ctx)
            }
        } else {
            Self.drawImage(image, in: pageRect, ctx)
        }
        ctx.scaleBy(x: scale, y: scale)

        for op in plan.masks { drawMask(op, page: page, ctx) }
        for op in plan.texts { drawText(op, ctx) }
        return plan.result
    }

    // MARK: Masks

    private func drawMask(_ op: MaskOperation, page: OMCPage, _ ctx: CGContext) {
        let b = op.bubble
        let box = CGRect(x: b.x, y: b.y, width: b.w, height: b.h)
        if let patchPath = op.patchPath, file.has(patchPath),
           let patch = decodedImage(patchPath, drawnAt: box.size, deviceScale: Self.deviceScale(ctx)) {
            ctx.saveGState()
            ctx.addPath(Self.path(op.clip))
            ctx.clip()
            if op.grayscalePatch, let grey = Self.processed(patch, width: patch.width, height: patch.height, background: false, transform: einkPatchPixel) {
                Self.drawImage(grey, in: box, ctx)
            } else {
                Self.drawImage(patch, in: box, ctx)
            }
            ctx.restoreGState()
            return
        }
        // A patch that cannot be loaded falls back to the fill (spec §4).
        let fill = Self.color(op.fillColor, fallback: "#FFFFFF")
        let path = Self.path(op.fillOutline)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        if op.blur > 0 {
            // CoreGraphics has no path blur, so draw the shape far outside the page and let its
            // shadow, offset back into place, be the blurred mask. A shadow's blur is about twice
            // the Gaussian σ, as for canvas shadows.
            let away = CGFloat(page.width + page.height + b.w + b.h) * 2 + 1000
            let t = ctx.ctm
            let device = CGSize(width: away * t.a, height: away * t.b)
            ctx.setShadow(offset: device, blur: CGFloat(op.blur) * 2 * Self.deviceScale(ctx), color: fill)
            ctx.translateBy(x: -away, y: 0)
            ctx.setFillColor(Self.color("#000000"))
            ctx.addPath(path)
            ctx.fillPath()
        } else {
            ctx.setFillColor(fill)
            ctx.addPath(path)
            ctx.fillPath()
        }
    }

    // MARK: Text

    /// Draws one laid-out text (spec §5): rotated about the text box centre, outline behind the
    /// glyphs, sideways pieces turned 90° clockwise, tate-chu-yoko squeezed. The context must
    /// map image space with y pointing down, as ``draw(pageIndex:options:in:flipped:)`` sets it up.
    public func drawText(_ op: TextOperation, _ ctx: CGContext) {
        let b = op.bubble
        let layout = op.layout
        ctx.saveGState()
        defer { ctx.restoreGState() }
        if let halo = op.halo {
            ctx.setShadow(offset: .zero, blur: CGFloat(Swift.max(1, layout.size * 0.04)) * 2 * Self.deviceScale(ctx), color: Self.color(halo))
        }
        let box = layout.box
        if let rotation = b.rotation, rotation != 0, rotation.isFinite {
            let cx = CGFloat(box.x + box.w / 2)
            let cy = CGFloat(box.y + box.h / 2)
            ctx.translateBy(x: cx, y: cy)
            ctx.rotate(by: CGFloat(rotation * .pi / 180))
            ctx.translateBy(x: -cx, y: -cy)
        }
        ctx.setLineJoin(.round)
        ctx.setMiterLimit(2)
        let fill = Self.color(op.color, fallback: "#000000")
        let strokeWidth = CGFloat(b.stroke?.width ?? 0)
        let stroke = op.strokeColor.map { Self.color($0, fallback: "#FFFFFF") }
        let kern = CGFloat(layout.letterSpacing)
        for p in layout.pieces {
            let resolved = resolver.font(for: p.font)
            let line = resolver.line(p.text, font: p.font, kern: kern)
            let ascent = CTFontGetAscent(resolved.font)
            let descent = CTFontGetDescent(resolved.font)
            let x = CGFloat(p.x)
            let y = CGFloat(p.y)
            // Pieces are positioned by the middle of the em box (canvas textBaseline "middle").
            let baseline = y + (ascent - descent) / 2
            ctx.saveGState()
            if p.sideways {
                ctx.translateBy(x: x, y: y)
                ctx.rotate(by: .pi / 2)
                ctx.translateBy(x: -x, y: -y)
            }
            if let maxWidth = p.maxWidth {
                let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
                if width > CGFloat(maxWidth), width > 0 {
                    ctx.translateBy(x: x, y: 0)
                    ctx.scaleBy(x: CGFloat(maxWidth) / width, y: 1)
                    ctx.translateBy(x: -x, y: 0)
                }
            }
            ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
            if let stroke, strokeWidth > 0 {
                ctx.setTextDrawingMode(.stroke)
                ctx.setStrokeColor(stroke)
                ctx.setLineWidth(strokeWidth * 2 + resolved.syntheticBold)
                ctx.textPosition = CGPoint(x: x, y: baseline)
                CTLineDraw(line, ctx)
            }
            ctx.setFillColor(fill)
            if resolved.syntheticBold > 0 {
                ctx.setTextDrawingMode(.fillStroke)
                ctx.setStrokeColor(fill)
                ctx.setLineWidth(resolved.syntheticBold)
            } else {
                ctx.setTextDrawingMode(.fill)
            }
            ctx.textPosition = CGPoint(x: x, y: baseline)
            CTLineDraw(line, ctx)
            ctx.restoreGState()
        }
    }

    // MARK: Helpers

    private func decodedImage(_ path: String, drawnAt size: CGSize, deviceScale: CGFloat) -> CGImage? {
        let info = file.images[path]
        var maxPixel: Int?
        if let info, info.width > 0, info.height > 0 {
            let needed = Swift.max(size.width * deviceScale / CGFloat(info.width), size.height * deviceScale / CGFloat(info.height))
            if needed < 1 { maxPixel = Swift.max(1, Int((CGFloat(Swift.max(info.width, info.height)) * needed).rounded(.up))) }
        }
        let key = "\(path)@\(maxPixel ?? 0)" as NSString
        if let cached = images.cache.object(forKey: key) { return cached }
        guard let data = try? file.read(path), let image = OMCImageDecoder.decode(data, maxPixelSize: maxPixel) else { return nil }
        images.cache.setObject(image, forKey: key)
        return image
    }

    static func deviceScale(_ ctx: CGContext) -> CGFloat {
        let t = ctx.userSpaceToDeviceSpaceTransform
        let s = (t.a * t.a + t.b * t.b).squareRoot()
        return s > 0 ? s : 1
    }

    static func bitmapContext(width: Int, height: Int) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// `#RRGGBB[AA]` as an sRGB colour.
    public static func color(_ hex: String, fallback: String = "#000000") -> CGColor {
        let c = RGBAColor(hex: hex) ?? RGBAColor(hex: fallback) ?? RGBAColor(red: 0, green: 0, blue: 0)
        return CGColor(srgbRed: CGFloat(c.red), green: CGFloat(c.green), blue: CGFloat(c.blue), alpha: CGFloat(c.alpha))
    }

    /// A mask outline as a CoreGraphics path.
    public static func path(_ outline: MaskOutline) -> CGPath {
        switch outline {
        case .rect(let r):
            return CGPath(rect: CGRect(x: r.x, y: r.y, width: r.w, height: r.h), transform: nil)
        case .ellipse(let r):
            return CGPath(ellipseIn: CGRect(x: r.x, y: r.y, width: r.w, height: r.h), transform: nil)
        case .polygon(let points):
            let p = CGMutablePath()
            p.addLines(between: points.map { CGPoint(x: $0.x, y: $0.y) })
            p.closeSubpath()
            return p
        }
    }

    /// Draws an image upright into a rectangle of a y-down context.
    static func drawImage(_ image: CGImage, in rect: CGRect, _ ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(origin: .zero, size: rect.size))
        ctx.restoreGState()
    }

    /// The image redrawn at a size with every pixel passed through `transform` (on white when
    /// `background`; with alpha kept otherwise).
    static func processed(_ image: CGImage, width: Int, height: Int, background: Bool, transform: (UInt8, UInt8, UInt8) -> UInt8) -> CGImage? {
        guard let ctx = bitmapContext(width: width, height: height) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        if background {
            ctx.setFillColor(color("#FFFFFF"))
            ctx.fill(rect)
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: rect)
        guard let data = ctx.data else { return nil }
        let bytesPerRow = ctx.bytesPerRow
        let px = data.bindMemory(to: UInt8.self, capacity: bytesPerRow * height)
        for y in 0..<height {
            for x in 0..<width {
                let i = y * bytesPerRow + x * 4
                let a = px[i + 3]
                if a == 0 { continue }
                if a == 255 {
                    let v = transform(px[i], px[i + 1], px[i + 2])
                    px[i] = v
                    px[i + 1] = v
                    px[i + 2] = v
                } else {
                    // Work on straight colour, store premultiplied.
                    let un = { (c: UInt8) -> UInt8 in UInt8(Swift.min(255, (Double(c) * 255 / Double(a)).rounded())) }
                    let v = transform(un(px[i]), un(px[i + 1]), un(px[i + 2]))
                    let pre = UInt8((Double(v) * Double(a) / 255).rounded())
                    px[i] = pre
                    px[i + 1] = pre
                    px[i + 2] = pre
                }
            }
        }
        return ctx.makeImage()
    }
}
#endif
