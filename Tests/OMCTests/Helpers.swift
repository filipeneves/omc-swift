import Foundation
import XCTest
@testable import OMC

// Shared fixtures: the same as omc-js/test/helpers.mjs.

/// A PNG with the given size (signature + IHDR + IEND; enough for header checks, not decodable).
func png(_ width: Int, _ height: Int) -> Data {
    func be32(_ v: Int) -> [UInt8] { [UInt8((v >> 24) & 255), UInt8((v >> 16) & 255), UInt8((v >> 8) & 255), UInt8(v & 255)] }
    func chunk(_ type: String, _ body: [UInt8]) -> [UInt8] {
        let typed = Array(type.utf8) + body
        return be32(body.count) + typed + be32(Int(crc32(typed)))
    }
    let ihdr = be32(width) + be32(height) + [8, 0, 0, 0, 0]
    return Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] + chunk("IHDR", ihdr) + chunk("IEND", []))
}

func bubble(_ edit: (inout OMCBubble) -> Void = { _ in }) -> OMCBubble {
    var b = OMCBubble(
        id: "b1", order: 1, role: .dialogue, shape: .ellipse, x: 100, y: 100, w: 200, h: 300, fillColor: "#FFFFFF", fontId: nil,
        fontSize: 20, align: .center,
        translations: ["en": "Senpai... is it really here?", "pt-BR": "Senpai... é mesmo aqui?"],
        notes: ["en": "Senpai: an upperclassman."],
        sourceText: "{先輩|せんぱい}…本当にここですか？"
    )
    edit(&b)
    return b
}

func manifest(_ edit: (inout OMCManifest) -> Void = { _ in }) -> OMCManifest {
    var m = OMCManifest(
        specVersion: "1.0.0",
        series: OMCSeries(id: "lanterns", title: "Lanterns of the Night Ward", originalTitle: "夜回りの灯", readingDirection: .rtl),
        chapter: OMCChapter(number: 1, volume: 1, title: "The Lanterns Light Themselves", releaseDate: "2026-12-02", defaultLanguage: "en",
                            availableLanguages: ["en", "pt-BR"], sourceLanguage: "ja"),
        fonts: [],
        pages: [
            OMCPage(index: 1, imagePath: "pages/001.png", width: 600, height: 850, grayscale: true, bubbles: [bubble()]),
            OMCPage(index: 2, imagePath: "pages/002.png", width: 600, height: 850, grayscale: true, bubbles: []),
        ]
    )
    edit(&m)
    return m
}

func files() -> OrderedMap<Data> { ["pages/001.png": png(600, 850), "pages/002.png": png(600, 850)] }

/// Every character is 0.5 em wide; CJK characters (U+2E80 and up) are 1 em.
struct FixedMeasurer: TextMeasurer {
    func measure(_ text: String, font: FontSpec) -> Double {
        text.unicodeScalars.reduce(0.0) { $0 + ($1.value >= 0x2E80 ? 1 : 0.5) * font.size }
    }
}

let measurer = FixedMeasurer()

func entriesOf(_ m: OMCManifest, _ f: OrderedMap<Data>) -> [(name: String, data: Data)] {
    [("manifest.json", Data(serializeJSON(m.json, indent: 0).utf8))] + f.map { ($0.key, $0.value) }
}

func assertRejects(_ bytes: Data, _ code: OMCError.Code, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertThrowsError(try readOMC(data: bytes), file: file, line: line) { e in
        XCTAssertEqual((e as? OMCError)?.code, code, "\(e)", file: file, line: line)
    }
}

/// The golden cases generated from the JavaScript library by Scripts/golden.mjs.
let golden: OrderedMap<JSONValue> = {
    let url = Bundle.module.url(forResource: "golden", withExtension: "json", subdirectory: "Golden")!
    let text = String(decoding: try! Data(contentsOf: url), as: UTF8.self)
    return try! parseJSON(text).objectValue!
}()

extension JSONValue {
    subscript(_ key: String) -> JSONValue { objectValue?[key] ?? .null }
    subscript(_ i: Int) -> JSONValue { arrayValue?[i] ?? .null }
    var string: String { stringValue! }
    var number: Double { numberValue! }
    var array: [JSONValue] { arrayValue ?? [] }
    var bool: Bool { boolValue ?? false }
    var data: Data { Data(base64Encoded: stringValue!)! }
}
