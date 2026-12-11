import Foundation
import XCTest
@testable import OMC

/// Replays the cases of Tests/OMCTests/Golden/golden.json, generated from the JavaScript library
/// (Scripts/golden.mjs). Every result must be the same; layout numbers must be equal to the bit.
final class GoldenTests: XCTestCase {
    func testLayoutMatchesTheReferenceExactly() throws {
        let cases = golden["layout"]!.array
        XCTAssertGreaterThan(cases.count, 50)
        for c in cases {
            let name = c["name"].string
            let b = OMCBubble(json: c["bubble"])
            let opts = c["options"]
            var families: [String: String] = [:]
            for (k, v) in opts["families"].objectValue ?? [:] { families[k] = v.stringValue }
            let options = LayoutOptions(fonts: opts["fonts"].array.map(OMCFont.init(json:)), families: families, ruby: opts["ruby"].boolValue ?? true)
            let got = layoutBubbleText(b, text: c["text"].string, language: c["lang"].string, measurer: measurer, options: options)
            let want = c["expected"]
            XCTAssertEqual(got.size, want["size"].number, name)
            XCTAssertEqual(got.fits, want["fits"].bool, name)
            XCTAssertEqual(got.vertical, want["vertical"].bool, name)
            XCTAssertEqual(got.box, OMCRect(json: want["box"]), name)
            XCTAssertEqual(got.letterSpacing, want["letterSpacing"].number, name)
            let pieces = want["pieces"].array
            XCTAssertEqual(got.pieces.count, pieces.count, "\(name): \(got.pieces.map(\.text)) vs \(pieces.map { $0["text"].string })")
            for (p, w) in zip(got.pieces, pieces) {
                XCTAssertTrue(exactEqual(p.text, w["text"].string), "\(name): \(p.text) vs \(w["text"].string)")
                XCTAssertEqual(p.x, w["x"].number, "\(name) x of \(p.text)")
                XCTAssertEqual(p.y, w["y"].number, "\(name) y of \(p.text)")
                XCTAssertEqual(p.font.css, w["font"].string, name)
                XCTAssertEqual(p.sideways, w["sideways"].bool, name)
                XCTAssertEqual(p.maxWidth, w["maxWidth"].numberValue, name)
                XCTAssertEqual(p.ruby, w["ruby"].boolValue ?? false, name)
            }
        }
    }

    func testGeometryMatches() {
        for g in golden["geometry"]!.array {
            let b = OMCBubble(json: g["bubble"])
            XCTAssertEqual(textBoxOf(b), OMCRect(json: g["textBox"]))
            XCTAssertEqual(maskPath(b), g["path"].string)
            XCTAssertEqual(maskPath(b, grow: 2.5), g["grown"].string)
            XCTAssertEqual(maskPath(b, grow: -1.25), g["shrunk"].string)
            let points: [(Double, Double)] = [(5, 5), (50, 100), (0, 0), (150, 130), (6, 2), (12, 9)]
            XCTAssertEqual(points.map { bubbleContains(b, x: $0.0, y: $0.1) }, g["hits"].array.map(\.bool), g["path"].string)
        }
        let hits = golden["hits"]!
        let bubbles = hits["bubbles"].array.map(OMCBubble.init(json:))
        for p in hits["points"].array {
            XCTAssertEqual(bubbleAt(bubbles, x: p[0].number, y: p[1].number)?.id, p[2].stringValue, "\(p)")
        }
    }

    func testColoursMatch() {
        for c in golden["colors"]!.array {
            let color = c["color"].string
            XCTAssertEqual(luminance(color), c["luminance"].number, color)
            XCTAssertEqual(textColorOf(fillColor: color), c["text"].string)
            XCTAssertEqual(textColorOf(fillColor: color, blackAndWhite: true), c["bw"].string)
            XCTAssertEqual(textColorOf(fillColor: color, textColor: "#FF0000", blackAndWhite: true), c["withText"].string)
        }
    }

    func testRichTextMatches() {
        for r in golden["rich"]!.array {
            let input = r["input"].string
            let runs = r["runs"].array.map { j in
                TextRun(text: j["text"].string, bold: j["bold"].bool, italic: j["italic"].bool, ruby: j["ruby"].arrayValue?.map(\.string))
            }
            XCTAssertEqual(parseRich(input), runs, input)
            XCTAssertEqual(serializeRich(parseRich(input)), r["serialized"].string, input)
            XCTAssertEqual(plainText(input), r["plain"].string, input)
            XCTAssertEqual(hasRuby(input), r["hasRuby"].bool, input)
            XCTAssertEqual(hasMarkup(input), r["hasMarkup"].bool, input)
            XCTAssertEqual(hasText(input), r["hasText"].bool, input)
            XCTAssertEqual(textChars(input).map { Array($0.unicodeScalars) }, r["chars"].array.map { Array($0.string.unicodeScalars) }, input)
        }
    }

    func testFuriganaMatches() {
        var tokenizer = DictionaryTokenizer()
        tokenizer.dict += [("東京", "トウキョウ"), ("お茶", "オチャ"), ("大人", "オトナ")]
        for r in golden["readings"]!.array {
            XCTAssertEqual(addReadings(r["input"].string, tokenizer: tokenizer), r["output"].string)
            XCTAssertEqual(needsReadings(r["input"].string), r["needs"].bool)
        }
        for a in golden["aligns"]!.array {
            let parts = a["parts"].array.map { ReadingPart(text: $0["text"].string, ruby: $0["ruby"].stringValue) }
            XCTAssertEqual(alignReading(a["surface"].string, a["reading"].stringValue), parts, a["surface"].string)
        }
        for l in golden["levels"]!.array {
            for (level, want) in l["outputs"].array.enumerated() {
                XCTAssertEqual(rubyForLevel(l["input"].string, level: level), want.string, "\(l["input"].string) at \(level)")
            }
        }
        for g in golden["grades"]!.array {
            XCTAssertEqual(kanjiGrade(g["char"].string), g["grade"].numberValue.map { Int($0) }, g["char"].string)
            XCTAssertEqual(isKanji(g["char"].string), g["kanji"].bool, g["char"].string)
        }
        for h in golden["hiragana"]!.array { XCTAssertEqual(toHiragana(h["input"].string), h["output"].string) }
    }

    func testManifestHelpersMatch() {
        let b = bubble { $0.translations = ["en": "Hi", "fr": "   ", "PT-br": "Olá"] }
        for l in golden["lettering"]!.array {
            XCTAssertEqual(letteringFor(b, track: l["track"].string), l["text"].stringValue, l["track"].string)
        }
        let fr = golden["fontRes"]!
        let fonts = fr["fonts"].array.map(OMCFont.init(json:))
        for r in fr["results"].array {
            let q = OMCBubble(json: r["bubble"])
            XCTAssertEqual(resolveFontId(q, lang: r["lang"].string, fonts: fonts), r["id"].stringValue, r["lang"].string)
        }
        for c in fr["covers"].array {
            XCTAssertEqual(fontCovers(c["langCodes"].array.map(\.string), c["lang"].string), c["covers"].bool)
        }
        for f in fr["fallbacks"].array { XCTAssertEqual(fallbackFonts(f["lang"].string), f["stack"].string) }
        for s in golden["spreads"]!.array {
            let m = OMCManifest(json: s["manifest"])
            let want = s["spreads"].array.map { Spread(pages: $0["pages"].array.map { Int($0.number) }, left: $0["left"].numberValue.map { Int($0) }, right: $0["right"].numberValue.map { Int($0) }) }
            XCTAssertEqual(spreadsOf(m), want)
        }
        for k in golden["chapterKeys"]!.array { XCTAssertEqual(chapterKey(OMCManifest(json: k["manifest"])), k["key"].string) }
        let cr = golden["credits"]!
        let cm = OMCManifest(json: cr["manifest"])
        XCTAssertEqual(creditsFor(cm, track: "en").map(\.json), cr["en"].array)
        XCTAssertEqual(creditsFor(cm, track: "pt-br").map(\.json), cr["ptBR"].array)
        XCTAssertEqual(normalizeManifest(cm).credits?.map(\.json), cr["normalized"].array)
        XCTAssertEqual(golden["learnerView"]!.array.map(\.bool), [hasLearnerView(manifest()), hasLearnerView(manifest { $0.pages[0].bubbles[0].sourceText = "  " })])
    }

    func testValidationMatches() {
        for v in golden["validation"]!.array {
            let m = OMCManifest(json: v["manifest"])
            let want = v["issues"].array.map { Issue(level: Issue.Level(rawValue: $0["level"].string)!, path: $0["path"].string, message: $0["message"].string) }
            XCTAssertEqual(validateManifest(m), want)
            XCTAssertEqual(requiredFeatures(m).map(\.rawValue), v["features"].array.map(\.string))
        }
        let n = golden["normalized"]!
        XCTAssertEqual(normalizeManifest(OMCManifest(json: n["manifest"])).json, n["normalized"])
    }

    func testReadingArchivesMatches() throws {
        // The JavaScript reader keeps mistyped values as they are; this one reads them as NaN or
        // as strings, so their manifests are compared through warnings only.
        let mistyped: Set<String> = ["odd values", "version numeric"]
        let cases = golden["archives"]!.array
        XCTAssertGreaterThan(cases.count, 50)
        for a in cases {
            let name = a["name"].string
            let want = a["result"]
            do {
                let file = try readOMC(data: a["bytes"].data)
                XCTAssertNil(want["error"].stringValue, "\(name) should be rejected")
                XCTAssertEqual(file.warnings, want["warnings"].array.map(\.string), name)
                XCTAssertEqual(file.entries.map { [$0.name, String($0.offset), String($0.size)] },
                               want["entries"].array.map { [$0["name"].string, jsNumber($0["offset"].number), jsNumber($0["size"].number)] }, name)
                var images: [String: ImageInfo] = [:]
                for (k, v) in want["images"].objectValue ?? [:] {
                    images[k] = ImageInfo(type: ImageType(rawValue: v["type"].string)!, width: Int(v["width"].number), height: Int(v["height"].number), animated: v["animated"].bool)
                }
                XCTAssertEqual(file.images, images, name)
                if !mistyped.contains(name) { XCTAssertEqual(file.manifest.json, want["manifest"], name) }
            } catch let e as OMCError {
                XCTAssertEqual(e.code.rawValue, want["error"].stringValue, "\(name): \(e.message)")
                XCTAssertEqual(e.message, want["message"].stringValue, name)
            }
        }
    }

    func testWritingMatches() throws {
        let z = golden["zipWrite"]!
        let entries = z["entries"].array.map { (name: $0["name"].string, data: $0["data"].data) }
        XCTAssertEqual(try writeZip(entries), z["bytes"].data, "byte-identical ZIP")
        for w in golden["writes"]!.array {
            let name = w["name"].string
            let m = OMCManifest(json: w["manifest"])
            var f = OrderedMap<Data>()
            for (k, v) in w["files"].objectValue ?? [:] { f[k] = v.data }
            let o = w["options"]
            let options = WriteOptions(autoRequires: o["autoRequires"].boolValue ?? true, force: o["force"].boolValue ?? false)
            do {
                let r = try writeOMC(m, files: f, options: options)
                XCTAssertNil(w["error"].stringValue, "\(name) should fail")
                XCTAssertEqual(r.issues.map(\.description), w["issues"].array.map { "\($0["level"].string) \($0["path"].string) \($0["message"].string)" }, name)
                let file = try readOMC(data: r.bytes)
                XCTAssertEqual(file.entries.map(\.name), w["entries"].array.map(\.string), name)
                XCTAssertEqual(file.warnings, w["warnings"].array.map(\.string), name)
                XCTAssertEqual(file.manifest.json, w["written"], name)
            } catch let e as OMCError {
                XCTAssertEqual(e.code.rawValue, w["error"].stringValue, name)
                XCTAssertEqual(e.message, w["message"].stringValue, name)
            }
        }
    }

    func testLowLevelHelpersMatch() {
        for n in golden["names"]!.array { XCTAssertEqual(isValidEntryName(n["name"].string), n["valid"].bool, n["name"].string) }
        for t in golden["tones"]!.array { XCTAssertEqual(einkTone(t["y"].number), t["tone"].number) }
        for c in golden["crcs"]!.array { XCTAssertEqual(Double(crc32(Data(c["input"].string.utf8))), c["crc"].number) }
        for m in golden["magics"]!.array { XCTAssertEqual(fontMagicMatches(FontFormat(rawValue: m["format"].string), m["data"].data), m["matches"].bool) }
        for i in golden["images"]!.array {
            let info = imageInfo(i["data"].data)
            let want = i["info"]
            if want == .null {
                XCTAssertNil(info)
            } else {
                XCTAssertEqual(info, ImageInfo(type: ImageType(rawValue: want["type"].string)!, width: Int(want["width"].number), height: Int(want["height"].number), animated: want["animated"].bool))
            }
        }
    }
}
