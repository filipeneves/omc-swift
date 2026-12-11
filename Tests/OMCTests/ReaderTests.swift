import Foundation
import XCTest
@testable import OMC

/// A stand-in for kuromoji with a fixed dictionary (the same as the JavaScript tests').
struct DictionaryTokenizer: ReadingTokenizer {
    var dict: [(String, String)] = [("先輩", "センパイ"), ("本当", "ホントウ"), ("食べる", "タベル"), ("夜回り", "ヨマワリ")]

    func tokenize(_ text: String) -> [ReadingToken] {
        let s = Array(text.unicodeScalars)
        var out: [ReadingToken] = []
        var i = 0
        while i < s.count {
            if let (word, reading) = dict.first(where: { w, _ in
                let u = Array(w.unicodeScalars)
                return i + u.count <= s.count && Array(s[i..<i + u.count]) == u
            }) {
                out.append(ReadingToken(surface: word, reading: reading))
                i += word.unicodeScalars.count
            } else {
                out.append(ReadingToken(surface: String(s[i]), reading: "*"))
                i += 1
            }
        }
        return out
    }
}

/// Port of omc-js/test/reader.test.mjs: features that match the desktop reader.
final class ReaderTests: XCTestCase {
    let tokenizer = DictionaryTokenizer()

    func testAlignReadingGivesEachKanjiRunItsShareOfTheReading() {
        XCTAssertEqual(alignReading("食べる", "タベル"), [ReadingPart(text: "食", ruby: "た"), ReadingPart(text: "べる")])
        XCTAssertEqual(alignReading("夜回り", "ヨマワリ"), [ReadingPart(text: "夜回", ruby: "よまわ"), ReadingPart(text: "り")])
        XCTAssertEqual(alignReading("です", "デス"), [ReadingPart(text: "です")])
        XCTAssertEqual(toHiragana("センパイ"), "せんぱい")
    }

    func testAddReadingsCoversKanjiAndKeepsAuthoredRubyAndMarkup() {
        XCTAssertEqual(addReadings("先輩…本当に？", tokenizer: tokenizer), "{先輩|せんぱい}…{本当|ほんとう}に？")
        XCTAssertEqual(addReadings("{先輩|せんぱい}と**本当**", tokenizer: tokenizer), "{先輩|せんぱい}と**{本当|ほんとう}**")
        XCTAssertEqual(addReadings("ひらがな", tokenizer: tokenizer), "ひらがな")
        XCTAssertTrue(needsReadings("{先輩|せんぱい}…本当"))
        XCTAssertFalse(needsReadings("{先輩|せんぱい}…"))
    }

    func testRubyForLevelHidesReadingsOfKanjiTheReaderKnows() {
        XCTAssertEqual(kanjiGrade("一"), 1)
        XCTAssertEqual(kanjiGrade("輩"), 8)
        XCTAssertEqual(furiganaLevels.count, 8)
        let text = "{先輩|せんぱい}と{一|いち}"
        XCTAssertEqual(rubyForLevel(text, level: 0), text)
        // 一 is grade 1; 輩 is secondary school, so 先輩 keeps its reading until level 7.
        XCTAssertEqual(rubyForLevel(text, level: 1), "{先輩|せんぱい}と一")
        XCTAssertEqual(rubyForLevel(text, level: 7), "先輩と一")
        // Glosses are always kept.
        XCTAssertEqual(rubyForLevel("{本気|マジ}", level: 7), "{本気|マジ}")
    }

    func testChapterKeyMatchesTheDesktopReadersProgressKey() {
        XCTAssertEqual(chapterKey(manifest()), "lanterns#1#1")
        let m = manifest {
            $0.series.id = ""
            $0.chapter.volume = nil
            $0.chapter.number = 10.5
        }
        XCTAssertEqual(chapterKey(m), "Lanterns of the Night Ward##10.5")
    }

    func testEinkToneSendsPaperToWhiteAndInkToBlack() {
        XCTAssertEqual(einkTone(240), 255)
        XCTAssertEqual(einkTone(10), 0)
        XCTAssertEqual(einkTone(128), 128)
    }

    func testTheManifestWarningsTheDesktopReaderShowsAreReported() {
        let m = manifest {
            $0.series.title = ""
            $0.pages[1].imagePath = "pages/001.png"
            $0.pages[0].bubbles = [
                bubble(),
                bubble {
                    $0.id = "b2"
                    $0.x = 500
                    $0.w = 200
                },
                bubble {
                    $0.id = "b3"
                    $0.order = 2
                    $0.w = 0
                },
            ]
        }
        let messages = validateManifest(m).map(\.description)
        XCTAssertTrue(messages.contains("warning /series/title is empty"))
        XCTAssertTrue(messages.contains("warning /pages/1/imagePath reuses the image of an earlier page"))
        XCTAssertTrue(messages.contains("warning /pages/0/bubbles/1/order repeats the reading order 1"))
        XCTAssertTrue(messages.contains("warning /pages/0/bubbles/1 extends past the page edge"))
        XCTAssertTrue(messages.contains("warning /pages/0/bubbles/2 has a non-positive size"))
    }

    func testOpeningAFileReportsManifestWarningsWithoutRejectingIt() throws {
        let m = manifest { $0.pages[0].bubbles.append(bubble { $0.id = "b2" }) }
        let file = try readOMC(data: writeOMC(m, files: files()).bytes)
        XCTAssertEqual(file.warnings, ["manifest/pages/0/bubbles/1/order: repeats the reading order 1"])
    }
}
