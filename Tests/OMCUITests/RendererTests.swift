import XCTest
#if canImport(CoreGraphics) && canImport(CoreText) && canImport(ImageIO)
import CoreGraphics
import ImageIO
import OMC
import OMCUI
import UniformTypeIdentifiers

/// A solid grey PNG made with ImageIO.
private func greyPNG(_ width: Int, _ height: Int, grey: CGFloat = 0.5) -> Data {
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(srgbRed: grey, green: grey, blue: grey, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let data = NSMutableData()
    let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    XCTAssertTrue(CGImageDestinationFinalize(dest))
    return data as Data
}

private func chapter(text: String = "Hello there!", language: String = "en") throws -> OMCFile {
    let bubble = OMCBubble(id: "b1", order: 1, role: .dialogue, shape: .rect, x: 100, y: 100, w: 200, h: 120, fillColor: "#FFFFFF",
                           fontId: nil, fontSize: 24, align: .center, translations: [language: text], notes: [language: "A note."])
    let manifest = OMCManifest(
        specVersion: "1.0.0",
        series: OMCSeries(id: "s", title: "S", readingDirection: .rtl),
        chapter: OMCChapter(number: 1, defaultLanguage: language, availableLanguages: [language], sourceLanguage: "ja"),
        fonts: [],
        pages: [OMCPage(index: 1, imagePath: "pages/001.png", width: 400, height: 600, bubbles: [bubble])]
    )
    let written = try writeOMC(manifest, files: ["pages/001.png": greyPNG(400, 600)])
    return try readOMC(data: written.bytes)
}

private func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> (UInt8, UInt8, UInt8, UInt8) {
    let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
    let p = ctx.data!.bindMemory(to: UInt8.self, capacity: 4)
    return (p[0], p[1], p[2], p[3])
}

final class RendererTests: XCTestCase {
    func testMeasurerWidths() {
        let m = CoreTextMeasurer()
        let font = FontSpec(family: nil, language: "en", weight: 400, italic: false, size: 20, css: "400 20px sans-serif")
        let a = m.measure("Hello", font: font)
        XCTAssertGreaterThan(a, 20)
        XCTAssertLessThan(a, 100)
        XCTAssertEqual(m.measure("", font: font), 0)
        XCTAssertGreaterThan(m.measure("Hello Hello", font: font), a * 1.8)
        let ja = FontSpec(family: nil, language: "ja", weight: 400, italic: false, size: 20, css: "400 20px sans-serif")
        // System CJK faces are close to, but not always exactly, 1 em per kanji (macOS measures
        // about 0.92 em); what matters is that layout measures with the font it draws with.
        let one = m.measure("本", font: ja)
        XCTAssertGreaterThan(one, 20 * 0.85)
        XCTAssertLessThan(one, 20 * 1.05)
        XCTAssertEqual(m.measure("本当", font: ja), one + m.measure("当", font: ja), accuracy: 0.5)
    }

    func testRendersPageWithMaskAndText() throws {
        let file = try chapter()
        let renderer = OMCRenderer(file: file)
        let page = try renderer.render(pageIndex: 0, options: RenderOptions(track: "en", scale: 0.5))
        XCTAssertEqual(page.image.width, 200)
        XCTAssertEqual(page.image.height, 300)
        XCTAssertEqual(page.result.overflow, [])
        XCTAssertEqual(page.result.bubbles.first?.note, "A note.")
        let outside = pixel(page.image, 10, 10)
        XCTAssertEqual(Int(outside.0), 128, accuracy: 3)
        // The bubble's corner is masked white and holds no text.
        let masked = pixel(page.image, 52, 52)
        XCTAssertEqual(masked.0, 255)
        // Some text pixels are dark.
        var dark = false
        for y in 50..<110 { for x in 50..<150 where pixel(page.image, x, y).0 < 100 { dark = true } }
        XCTAssertTrue(dark)
    }

    func testEinkMakesGreyscale() throws {
        let file = try chapter()
        let page = try OMCRenderer(file: file).render(pageIndex: 0, options: RenderOptions(track: "en", scale: 0.25, eink: true))
        let p = pixel(page.image, 2, 2)
        XCTAssertEqual(p.0, p.1)
        XCTAssertEqual(p.1, p.2)
        XCTAssertEqual(Int(p.0), Int(einkPixel(r: 128, g: 128, b: 128)), accuracy: 3)
    }

    func testDecoderDownsamples() throws {
        let image = try XCTUnwrap(OMCImageDecoder.decode(greyPNG(400, 600), maxPixelSize: 150))
        XCTAssertEqual(max(image.width, image.height), 150)
        XCTAssertNil(OMCImageDecoder.decode(Data([1, 2, 3])))
    }

    func testVerticalJapanese() throws {
        let file = try chapter(text: "本当にここですか", language: "ja")
        let page = try OMCRenderer(file: file).render(pageIndex: 0, options: RenderOptions(track: "ja"))
        let layout = try XCTUnwrap(page.result.bubbles.first?.layout)
        XCTAssertTrue(layout.vertical == false || layout.pieces.count > 1)
    }

    #if canImport(Darwin)
    func testAppleTokenizer() {
        let tokens = AppleReadingTokenizer().tokenize("東京へ行く")
        XCTAssertEqual(tokens.map(\.surface).joined(), "東京へ行く")
        let tokyo = tokens.first { $0.surface.contains("東京") }
        XCTAssertNotNil(tokyo?.reading)
    }
    #endif
}
#endif
