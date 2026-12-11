import Foundation
import XCTest
@testable import OMC

/// Tests of the Swift-specific layers: JSON, JavaScript number semantics and the render plan.
final class CoreTests: XCTestCase {
    func testJSONParsingReportsDuplicatesAndKeepsOrder() throws {
        let (v, dup) = try parseJSONReportingDuplicates(#"{"b":1,"a":{"x":1,"x":2},"c":[1,{"d":true}],"\u0061":3}"#)
        XCTAssertEqual(dup, "x")
        XCTAssertEqual(v.objectValue?.keys, ["b", "a", "c"])
        XCTAssertEqual(v.objectValue?["c"], .array([.number(1), .object(["d": .bool(true)])]))
        XCTAssertEqual(v.objectValue?["a"], .number(3)) // "\u0061" is "a": the last value wins, in the first position
        XCTAssertThrowsError(try parseJSON("[1,]"))
        XCTAssertThrowsError(try parseJSON("{\"a\":01}"))
        XCTAssertThrowsError(try parseJSON("\"tab\there\""))
        XCTAssertThrowsError(try parseJSON(String(repeating: "[", count: 600) + String(repeating: "]", count: 600)))
        XCTAssertEqual(try parseJSON("\u{FEFF} [\"\\ud83d\\ude00\", \"\\ud800\"] "), .array([.string("😀"), .string("\u{FFFD}")]))
        XCTAssertEqual(jsonNestingDepth(Array(#"{"a":"[[[{","b":[[1]]}"#.utf8)), 3)
    }

    func testJSONWritingMatchesJSONStringify() {
        let v: JSONValue = .object(["a": .array([.number(1), .number(10.5), .number(-0.0), .number(1e21), .number(1e-7), .number(0.000001), .number(.nan)]),
                                    "b": .object([:]), "c": .array([]), "d": .string("q\"\\\n\u{01}\u{2028}é")])
        XCTAssertEqual(serializeJSON(v, indent: 0), #"{"a":[1,10.5,0,1e+21,1e-7,0.000001,null],"b":{},"c":[],"d":"q\"\\\n\u0001"# + "\u{2028}é\"}")
        XCTAssertEqual(serializeJSON(.object(["a": .array([.number(1)])]), indent: 2), "{\n  \"a\": [\n    1\n  ]\n}")
    }

    func testJavaScriptNumberSemantics() {
        XCTAssertEqual(jsNumber(123456789012), "123456789012")
        XCTAssertEqual(jsNumber(0.1 + 0.2), "0.30000000000000004")
        XCTAssertEqual(jsNumber(-1.5e-10), "-1.5e-10")
        XCTAssertEqual(jsNumber(2e21), "2e+21")
        XCTAssertEqual(jsToFixed2(18.6), "18.60")
        XCTAssertEqual(jsToFixed2(0.125), "0.13")
        XCTAssertEqual(jsToFixed2(1.005), "1.00")
        XCTAssertEqual(jsToFixed2(17.298), "17.30")
        XCTAssertEqual(jsRound(-2.5), -2)
        XCTAssertEqual(jsRound(2.5), 3)
        XCTAssertEqual(jsToNumber(" 1 "), 1)
        XCTAssertEqual(jsToNumber(""), 0)
        XCTAssertTrue(jsToNumber("1a").isNaN)
        XCTAssertEqual(jsToNumber("0x1F"), 31)
        XCTAssertEqual(shrinkPower(0), 1)
        XCTAssertEqual(jsHypot(3, 4), 5)
    }

    func testOrderedMap() {
        var m: OrderedMap<Int> = ["b": 1, "a": 2]
        m["c"] = 3
        m["b"] = 4
        XCTAssertEqual(m.keys, ["b", "a", "c"])
        m["a"] = nil
        XCTAssertEqual(m.keys, ["b", "c"])
        XCTAssertEqual(m["c"], 3)
        XCTAssertEqual(m, ["c": 3, "b": 4])
        XCTAssertEqual(m.key(matchingCaseInsensitive: "B"), "b")
        // Keys compare code point by code point, unlike Swift strings.
        var n = OrderedMap<Int>()
        n["\u{E9}"] = 1
        n["e\u{301}"] = 2
        XCTAssertEqual(n.count, 2)
    }

    func testRenderPlanFollowsTheRenderingModel() throws {
        var m = manifest()
        m.pages[0].bubbles = [
            bubble {
                $0.id = "fill"
                $0.order = 2
                $0.feather = 4
                $0.review = ["en": .draft]
            },
            bubble {
                $0.id = "patch"
                $0.order = 1
                $0.maskMode = .patch
                $0.patchPath = "patches/001_001.png"
                $0.fillColor = "#202020"
            },
            bubble {
                $0.id = "none"
                $0.order = 3
                $0.maskMode = MaskMode.none
                $0.role = .sfx
                $0.translations = ["en": "boom"]
                $0.notes = ["en": "  "]
            },
            bubble {
                $0.id = "untranslated"
                $0.order = 4
                $0.translations = ["fr": "Salut"]
                $0.notes = ["en": "Never shown without text? It is: notes follow the track."]
            },
            bubble {
                $0.id = "stroked"
                $0.order = 5
                $0.x = 0
                $0.y = 0
                $0.w = 20
                $0.h = 20
                $0.stroke = TextStroke(color: "#00FF00", width: 2)
                $0.role = .sfx
                $0.translations = ["en": "far too long to fit in this tiny bubble"]
            },
        ]
        let plan = try planPage(m, pageIndex: 0, options: RenderOptions(track: "en", scale: 0.5), measurer: measurer)
        XCTAssertEqual(plan.masks.map(\.bubble.id), ["patch", "fill", "stroked"])
        XCTAssertEqual(plan.masks[0].patchPath, "patches/001_001.png")
        XCTAssertEqual(plan.masks[1].blur, 2)
        XCTAssertEqual(plan.masks[1].fillOutline, maskOutline(m.pages[0].bubbles[0], grow: 2))
        XCTAssertEqual(plan.texts.map(\.bubble.id), ["patch", "fill", "none", "stroked"])
        XCTAssertEqual(plan.texts[0].color, "#FFFFFF")
        XCTAssertEqual(plan.texts[2].halo, "#FFFFFF") // black text on a white fill
        XCTAssertNil(plan.texts[3].halo)
        XCTAssertEqual(plan.texts[3].strokeColor, "#00FF00")
        XCTAssertEqual(plan.result.width, 300)
        XCTAssertEqual(plan.result.overflow, ["stroked"])
        XCTAssertEqual(plan.result.bubbles.map(\.id), ["patch", "fill", "none", "untranslated", "stroked"])
        XCTAssertEqual(plan.result.bubbles.map(\.lettered), [true, true, true, false, true])
        XCTAssertEqual(plan.result.bubbles.map(\.draft), [false, true, false, false, false])
        XCTAssertEqual(plan.result.bubbles.map(\.note), ["Senpai: an upperclassman.", "Senpai: an upperclassman.", nil, "Never shown without text? It is: notes follow the track.", "Senpai: an upperclassman."])
        XCTAssertEqual(plan.result.bubbles[1].path, maskPath(m.pages[0].bubbles[0]))

        let eink = try planPage(m, pageIndex: 0, options: RenderOptions(track: "en", eink: true), measurer: measurer)
        XCTAssertEqual(eink.masks[1].blur, 0)
        XCTAssertEqual(eink.masks[0].fillColor, "#000000")
        XCTAssertTrue(eink.masks[0].grayscalePatch)
        XCTAssertNil(eink.texts[2].halo)
        XCTAssertEqual(eink.texts[3].strokeColor, "#FFFFFF")
        XCTAssertEqual(eink.texts[3].color, "#000000")

        let raw = try planPage(m, pageIndex: 0, options: RenderOptions(track: "raw"), measurer: measurer)
        XCTAssertTrue(raw.masks.isEmpty && raw.texts.isEmpty)
        XCTAssertTrue(raw.result.bubbles.allSatisfy { !$0.lettered && $0.note == nil })

        let learner = try planPage(m, pageIndex: 0, options: RenderOptions(track: "learner", furiganaLevel: 7, transformText: { t, b, track in
            b.id == "fill" && track == "learner" ? t + "!" : t
        }), measurer: measurer)
        XCTAssertTrue(learner.result.bubbles.allSatisfy { $0.note == nil })
        let fillText = learner.texts.first { $0.bubble.id == "fill" }!.layout.pieces.filter { !$0.ruby }.map(\.text).joined()
        XCTAssertEqual(fillText, "先輩…本当にここですか？!")
        XCTAssertTrue(learner.texts.first { $0.bubble.id == "fill" }!.layout.vertical) // laid out in the source language, ja
        XCTAssertThrowsError(try planPage(m, pageIndex: 9, options: RenderOptions(track: "en"), measurer: measurer))
    }

    func testEinkPixelsAndNoteMarkers() {
        XCTAssertEqual(einkPixel(r: 255, g: 255, b: 255), 255)
        XCTAssertEqual(einkPixel(r: 10, g: 10, b: 10), 0)
        XCTAssertEqual(einkPixel(r: 128, g: 128, b: 128), 128)
        XCTAssertEqual(einkPatchPixel(r: 255, g: 255, b: 255), 255)
        XCTAssertEqual(einkPatchPixel(r: 0, g: 0, b: 0), 0)
        XCTAssertEqual(noteMarkerRect(bubble(), pageWidth: 600), OMCRect(x: 279, y: 91, w: 30, h: 30))
        XCTAssertEqual(noteMarkerRect(bubble(), pageWidth: 2000).w, 60)
        XCTAssertEqual(RGBAColor(hex: "#FF000080"), RGBAColor(red: 1, green: 0, blue: 0, alpha: 128.0 / 255))
        XCTAssertNil(RGBAColor(hex: "red"))
        XCTAssertEqual(inverseColor("#ffffff"), "#000000")
    }

    func testManifestJSONRoundTrip() throws {
        var m = manifest()
        m.pages[0].bubbles[0].points = [OMCPoint(1, 2), OMCPoint(3, 4), OMCPoint(5, 6)]
        m.pages[0].bubbles[0].review = ["en": .proofread]
        m.rights = OMCRights(artwork: OMCRightsEntry(holder: "Me"), translations: ["en": OMCRightsEntry(holder: "Us", license: "CC-BY-4.0")])
        m.credits = [OMCCredit(role: .translator, name: "T", language: "en")]
        m.unknown["x-future"] = .array([.bool(true)])
        let text = m.jsonText
        XCTAssertEqual(try OMCManifest(jsonText: text), m)
        XCTAssertEqual(try OMCManifest(jsonText: text).jsonText, text)
    }
}
