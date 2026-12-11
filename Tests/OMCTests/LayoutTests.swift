import Foundation
import XCTest
@testable import OMC

/// The base text of each line, keyed by y, in order (ruby left out).
func lines(_ layout: TextLayout) -> [String] {
    var order: [Double] = []
    var byY: [Double: String] = [:]
    for p in layout.pieces where !p.ruby {
        if byY[p.y] == nil { order.append(p.y) }
        byY[p.y, default: ""] += p.text
    }
    return order.map { byY[$0]! }
}

/// Port of omc-js/test/layout.test.mjs.
final class LayoutTests: XCTestCase {
    func testRichTextEmphasisRubyAndEscapes() {
        XCTAssertEqual(parseRich("a **b** *c*"), [
            TextRun(text: "a ", bold: false, italic: false),
            TextRun(text: "b", bold: true, italic: false),
            TextRun(text: " ", bold: false, italic: false),
            TextRun(text: "c", bold: false, italic: true),
        ])
        XCTAssertEqual(parseRich("{漢字|かん|じ}")[0].ruby, ["かん", "じ"])
        XCTAssertEqual(parseRich("{漢字|かんじ}")[0].ruby, ["かんじ"])
        XCTAssertEqual(plainText("\\*not\\* {a|} {b|c}"), "*not* {a|} b")
        let runs = parseRich("x **y** {z|w} \\{")
        XCTAssertEqual(parseRich(serializeRich(runs)), runs)
    }

    func testACharacterIsACodePointWithItsCombiningMarks() {
        XCTAssertEqual(textChars("𠮟葛\u{E0100}e\u{301}"), ["𠮟", "葛\u{E0100}", "e\u{301}"])
        XCTAssertEqual(textChars("𠮟葛\u{E0100}é").count, 3)
        // Unlike Swift's Character, a CR LF pair is two characters, and so is a flag.
        XCTAssertEqual(textChars("\r\n🇯🇵").count, 4)
    }

    func testTextBoxInsetsEllipsesBy14_6PercentAndRectsByUpTo24px() {
        XCTAssertEqual(textBoxOf(x: 0, y: 0, w: 100, h: 200, shape: .ellipse, textBox: nil), OMCRect(x: 14.6, y: 29.2, w: 70.8, h: 141.6))
        XCTAssertEqual(textBoxOf(x: 0, y: 0, w: 1000, h: 100, shape: .rect, textBox: nil), OMCRect(x: 24, y: 6, w: 952, h: 88))
        let tb = OMCRect(x: 5, y: 6, w: 7, h: 8)
        XCTAssertEqual(textBoxOf(x: 0, y: 0, w: 1000, h: 100, shape: .polygon, textBox: tb), tb)
    }

    func testHorizontalTextBreaksOnlyAtSpacesAndShrinksBeforeSplittingAWord() {
        let b = bubble {
            $0.x = 0
            $0.y = 0
            $0.w = 141.24
            $0.h = 400
            $0.fontSize = 20
        } // text box 100 px wide
        let layout = layoutBubbleText(b, text: "aaaa bbbb cccc", language: "en", measurer: measurer)
        XCTAssertEqual(lines(layout), ["aaaabbbb", "cccc"]) // spaces are not drawn as pieces
        XCTAssertEqual(layout.size, 20)
        // A 12-letter word is 120 px at 20 px; it must shrink (7% steps) until it fits, not split.
        let long = layoutBubbleText(b, text: "abcdefghijkl", language: "en", measurer: measurer)
        XCTAssertEqual(lines(long).count, 1)
        XCTAssertTrue(long.size < 20 && long.size * 6 <= 100.5)
        let k = (log(long.size / 20) / log(0.93)).rounded()
        XCTAssertLessThan(abs(long.size - 20 * pow(0.93, k)), 1e-9)
    }

    func testTextNeverGoesBelow6pxAndIsNeverTruncated() {
        let b = bubble {
            $0.x = 0
            $0.y = 0
            $0.w = 20
            $0.h = 20
            $0.fontSize = 20
        }
        let layout = layoutBubbleText(b, text: "this text is far too long to ever fit here", language: "en", measurer: measurer)
        XCTAssertEqual(layout.size, 6)
        XCTAssertFalse(layout.fits)
        XCTAssertEqual(layout.pieces.map(\.text).joined(), "thistextisfartoolongtoeverfithere")
    }

    func testCJKBreaksAnywhereAndHangsLineStartPunctuation() {
        let b = bubble {
            $0.x = 0
            $0.y = 0
            $0.w = 141.24
            $0.h = 600
            $0.fontSize = 20
            $0.writingMode = .horizontal
        } // 5 CJK cells per line
        let layout = layoutBubbleText(b, text: "あいうえお。かきく", language: "ja", measurer: measurer)
        XCTAssertEqual(lines(layout), ["あいうえお。", "かきく"])
    }

    func testVerticalLayoutAutomaticForTallJaBubblesNeverForKorean() {
        XCTAssertTrue(isVertical(w: 100, h: 200, writingMode: nil, language: "ja"))
        XCTAssertFalse(isVertical(w: 100, h: 110, writingMode: nil, language: "ja"))
        XCTAssertFalse(isVertical(w: 100, h: 200, writingMode: nil, language: "ko"))
        XCTAssertFalse(isVertical(w: 100, h: 200, writingMode: .horizontal, language: "zh-Hant"))
        let b = bubble {
            $0.x = 0
            $0.y = 0
            $0.w = 100
            $0.h = 300
        }
        let layout = layoutBubbleText(b, text: "先輩…本当", language: "ja", measurer: measurer)
        XCTAssertTrue(layout.vertical)
        XCTAssertGreaterThanOrEqual(Set(layout.pieces.map { $0.x.rounded() }).count, 1)
        let ellipsis = layout.pieces.first { $0.text == "…" }
        XCTAssertEqual(ellipsis?.sideways, true)
    }

    func testRubyReadingsAreLaidOutAtHalfSizeAndCanBeHidden() {
        let b = bubble {
            $0.x = 0
            $0.y = 0
            $0.w = 400
            $0.h = 200
            $0.writingMode = .horizontal
            $0.fontSize = 20
        }
        let withRuby = layoutBubbleText(b, text: "{漢字|かんじ}", language: "ja", measurer: measurer)
        let reading = withRuby.pieces.first { $0.ruby }
        XCTAssertEqual(reading?.text, "かんじ")
        XCTAssertTrue(reading?.font.css.contains("10.00px") ?? false)
        XCTAssertEqual(reading?.font.size, 10)
        let hidden = layoutBubbleText(b, text: "{漢字|かんじ}", language: "ja", measurer: measurer, options: LayoutOptions(ruby: false))
        XCTAssertFalse(hidden.pieces.contains { $0.ruby })
    }

    func testNoSubstitutionBetweenLanguagesTheLearnerViewUsesSourceText() {
        let b = bubble { $0.translations = ["en": "Hi", "fr": "   "] }
        XCTAssertEqual(letteringFor(b, track: "en"), "Hi")
        XCTAssertEqual(letteringFor(b, track: "EN"), "Hi")
        XCTAssertNil(letteringFor(b, track: "fr"))
        XCTAssertNil(letteringFor(b, track: "pt-PT"))
        XCTAssertNil(letteringFor(b, track: "raw"))
        XCTAssertEqual(letteringFor(b, track: "learner"), b.sourceText)
    }

    func testFontResolutionOrderAndLanguageCoverage() {
        let fonts = [
            OMCFont(id: "gen", role: .general, langCodes: []),
            OMCFont(id: "pt", role: .dialogue, langCodes: ["pt"]),
            OMCFont(id: "ja", role: .general, langCodes: ["ja"]),
        ]
        XCTAssertEqual(resolveFontId(fontId: nil, fontIds: nil, role: .dialogue, lang: "pt-BR", fonts: fonts), "pt")
        XCTAssertEqual(resolveFontId(fontId: nil, fontIds: nil, role: .dialogue, lang: "en", fonts: fonts), "gen")
        XCTAssertEqual(resolveFontId(fontId: "missing", fontIds: ["ja": "ja"], role: .dialogue, lang: "ja", fonts: fonts), "ja")
    }

    func testTextColourFollowsFillLuminanceUnlessTextColorIsSet() {
        XCTAssertEqual(textColorOf(fillColor: "#FFFFFF"), "#000000")
        XCTAssertEqual(textColorOf(fillColor: "#202020"), "#FFFFFF")
        XCTAssertEqual(textColorOf(fillColor: "#FFFFFF", textColor: "#FF0000"), "#FF0000")
    }

    func testSpreadsFirstPageAloneSpreadsAloneRtlPutsTheEarlierPageOnTheRight() {
        var m = manifest()
        m.pages = (1...5).map { OMCPage(index: $0, imagePath: "p/\($0).png", width: 1, height: 1, isSpread: $0 == 4) }
        XCTAssertEqual(spreadsOf(m).map(\.pages), [[0], [1, 2], [3], [4]])
        XCTAssertEqual(spreadsOf(m)[1], Spread(pages: [1, 2], left: 2, right: 1))
        m.chapter.spreadStart = .paired
        XCTAssertEqual(spreadsOf(m).map(\.pages), [[0, 1], [2], [3], [4]])
    }

    func testValidationFlagsPolygonBoxesAndUnusedRequires() {
        let m = manifest {
            $0.pages[0].bubbles[0] = bubble {
                $0.shape = .polygon
                $0.points = [OMCPoint(0, 0), OMCPoint(10, 0), OMCPoint(5, 9)]
                $0.x = 0
                $0.y = 0
                $0.w = 99
                $0.h = 9
            }
            $0.requires = [.ruby]
        }
        let errs = validateManifest(m).filter { $0.level == .error }.map(\.message)
        XCTAssertTrue(errs.contains { $0.contains("bounding box") })
        XCTAssertTrue(errs.contains { $0.contains("\"ruby\"") })
    }

    func testHitTestingFollowsTheMaskShapeAndPicksTheTopBubble() {
        let a = bubble {
            $0.id = "a"
            $0.order = 1
            $0.x = 0
            $0.y = 0
            $0.w = 100
            $0.h = 100
        }
        let b = bubble {
            $0.id = "b"
            $0.order = 2
            $0.shape = .rect
            $0.x = 50
            $0.y = 50
            $0.w = 100
            $0.h = 100
        }
        XCTAssertNil(bubbleAt([a, b], x: 5, y: 5)) // outside the ellipse, inside its box
        XCTAssertEqual(bubbleAt([a, b], x: 50, y: 20)?.id, "a")
        XCTAssertEqual(bubbleAt([a, b], x: 70, y: 70)?.id, "b")
    }
}
