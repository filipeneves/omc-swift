import Foundation
import XCTest
@testable import OMC

/// Port of omc-js/test/archive.test.mjs.
final class ArchiveTests: XCTestCase {
    func testWriteThenReadRoundTripsTheManifestAndEntries() throws {
        let result = try writeOMC(manifest(), files: files())
        XCTAssertEqual(result.issues.filter { $0.level == .error }, [])
        let file = try readOMC(data: result.bytes)
        XCTAssertEqual(file.manifest.series.title, "Lanterns of the Night Ward")
        XCTAssertEqual(file.entries.map(\.name), ["mimetype", "manifest.json", "pages/001.png", "pages/002.png"])
        XCTAssertEqual(file.warnings, [])
        XCTAssertEqual(file.images["pages/001.png"]?.width, 600)
        XCTAssertEqual(file.manifest, normalizeManifest(manifest()))
    }

    func testMimetypeIsTheFirstEntryAndItsDataStartsAtByte38() throws {
        let bytes = try writeOMC(manifest(), files: files()).bytes
        XCTAssertEqual(String(decoding: bytes[38..<38 + OMCSpec.mimeType.utf8.count], as: UTF8.self), OMCSpec.mimeType)
        XCTAssertEqual(le32([UInt8](bytes), 0), 0x0403_4B50)
    }

    func testTheWriterIsDeterministic() throws {
        let a = try writeOMC(manifest(), files: files()).bytes
        let b = try writeOMC(manifest(), files: files()).bytes
        XCTAssertEqual(a, b)
    }

    func testTheWriterFillsRequiresFromTheTracks() throws {
        let m = manifest {
            $0.pages[0].bubbles[0].translations["en"] = "**Senpai!**"
            $0.pages[0].bubbles[0].stroke = TextStroke(color: "#FFFFFF", width: 3)
        }
        let file = try readOMC(data: writeOMC(m, files: files()).bytes)
        XCTAssertEqual(file.manifest.requires, [.stroke, .richText])
    }

    func testRubyInSourceTextAloneDoesNotAddTheRubyFeature() throws {
        let file = try readOMC(data: writeOMC(manifest(), files: files()).bytes)
        XCTAssertNil(file.manifest.requires)
    }

    func testTheWriterRefusesMissingFilesAndInvalidManifests() {
        XCTAssertThrowsError(try writeOMC(manifest(), files: ["pages/001.png": png(600, 850)])) { e in
            XCTAssertEqual((e as? OMCError)?.code, .invalid)
        }
        let m = manifest { $0.chapter.defaultLanguage = "fr" }
        XCTAssertThrowsError(try writeOMC(m, files: files())) { e in
            XCTAssertTrue((e as? OMCError)?.message.contains("defaultLanguage") ?? false)
        }
    }

    func testReadersRejectCompressedEntries() throws {
        var bytes = [UInt8](try writeOMC(manifest(), files: files()).bytes)
        // Find the central directory record of manifest.json and mark it deflated.
        var i = bytes.count - 22
        while i > 0 {
            if le32(bytes, i) == 0x0201_4B50 && String(decoding: bytes[i + 46..<i + 46 + 13], as: UTF8.self) == "manifest.json" {
                bytes[i + 10] = 8
                bytes[i + 11] = 0
                break
            }
            i -= 1
        }
        assertRejects(Data(bytes), .compressed)
    }

    func testReadersRejectUnsafeAndDuplicateNames() {
        let mime = (name: "mimetype", data: Data(OMCSpec.mimeType.utf8))
        XCTAssertThrowsError(try writeZip([mime, (name: "../evil", data: Data([0]))])) { e in
            XCTAssertEqual((e as? OMCError)?.code, .entryName)
        }
        XCTAssertThrowsError(try writeZip([(name: "Pages/a.png", data: Data([0])), (name: "pages/A.png", data: Data([0]))])) { e in
            XCTAssertEqual((e as? OMCError)?.code, .entryName)
        }
    }

    func testReadersRejectAWrongMimetypeA2xManifestAndMissingPageImages() throws {
        var wrongMime = [UInt8](try writeZip(entriesOf(manifest(), files())))
        wrongMime.replaceSubrange(38..<38 + 15, with: Array("application/zip".utf8))
        assertRejects(Data(wrongMime), .mimetype)
        assertRejects(try writeZip(entriesOf(manifest { $0.specVersion = "2.0.0" }, files())), .version)
        assertRejects(try writeZip(entriesOf(manifest(), ["pages/001.png": png(600, 850)])), .missingImage)
    }

    func testReadersEnforceTheImageLimitFromTheHeader() throws {
        let big = try writeZip(entriesOf(manifest(), ["pages/001.png": png(20000, 100), "pages/002.png": png(600, 850)]))
        assertRejects(big, .limit)
    }

    func testMissingFontsCoversAndPatchesAreWarningsNotErrors() throws {
        let m = manifest {
            $0.series.coverPath = "covers/series_cover.webp"
            $0.fonts = [OMCFont(id: "ace", name: "Ace", role: .dialogue, langCodes: [], filePath: "fonts/ace.woff2", format: .woff2)]
            $0.pages[0].bubbles[0] = bubble {
                $0.maskMode = .patch
                $0.patchPath = "patches/001_001.png"
            }
        }
        let file = try readOMC(data: writeZip(entriesOf(m, files())))
        XCTAssertEqual(file.warnings.count, 3)
        XCTAssertNil(file.manifest.series.coverPath)
        XCTAssertEqual(file.manifest.fonts.count, 0)
        XCTAssertEqual(file.manifest.pages[0].bubbles[0].maskMode, .fill)
    }

    func testAFontWhoseBytesDoNotMatchItsFormatIsDropped() throws {
        let m = manifest { $0.fonts = [OMCFont(id: "ace", name: "Ace", role: .dialogue, langCodes: [], filePath: "fonts/ace.woff2", format: .woff2)] }
        var f = files()
        f["fonts/ace.woff2"] = Data([1, 2, 3, 4])
        XCTAssertThrowsError(try writeOMC(m, files: f)) { e in
            XCTAssertTrue((e as? OMCError)?.message.contains("woff2 font") ?? false)
        }
        let bytes = try writeOMC(m, files: f, options: WriteOptions(force: true)).bytes
        let file = try readOMC(data: bytes)
        XCTAssertEqual(file.manifest.fonts.count, 0)
        XCTAssertTrue(file.warnings[0].contains("does not match"))
    }

    func testUnknownMembersAreKeptAndUnknownEnumValuesFallBack() throws {
        let m = manifest {
            $0.pages[0].bubbles[0] = bubble {
                $0.shape = "star"
                $0.maskMode = "glow"
                $0.writingMode = "diagonal"
                $0.unknown["futureThing"] = .number(1)
            }
        }
        let file = try readOMC(data: writeOMC(m, files: files(), options: WriteOptions(force: true)).bytes)
        let b = file.manifest.pages[0].bubbles[0]
        XCTAssertEqual(b.shape, .ellipse)
        XCTAssertEqual(b.maskMode, .fill)
        XCTAssertEqual(b.writingMode, .auto)
        XCTAssertEqual(b.unknown["futureThing"], .number(1))
    }

    func testEntriesAreReadInPlace() throws {
        let bytes = try writeOMC(manifest(), files: files()).bytes
        let file = try readOMC(data: bytes)
        let data = try file.read("pages/001.png")
        XCTAssertEqual([UInt8](data.prefix(4)), [0x89, 0x50, 0x4E, 0x47])
        let e = try XCTUnwrap(file.entry("pages/001.png"))
        XCTAssertEqual(data, bytes.subdata(in: e.offset..<e.offset + e.size))
        XCTAssertThrowsError(try file.read("pages/404.png")) { XCTAssertEqual(($0 as? OMCError)?.code, .invalid) }
    }

    // MARK: Beyond the JavaScript tests

    func testFilesOnDiskAreReadInPlace() throws {
        let bytes = try writeOMC(manifest(), files: files()).bytes
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("omc-\(UUID().uuidString).omc")
        try bytes.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let file = try OMCFile(contentsOf: url)
        XCTAssertEqual(file.manifest, try readOMC(data: bytes).manifest)
        XCTAssertEqual(try file.read("pages/002.png"), png(600, 850))
        XCTAssertEqual(file.mimeType(of: "pages/002.png"), "image/png")
        XCTAssertThrowsError(try file.source.read(at: bytes.count - 2, count: 3))
    }

    func testDictionaryFilesWriteInNameOrder() throws {
        var dict: [String: Data] = ["zz/b.bin": Data([1]), "aa/a.bin": Data([2])]
        for (k, v) in files() { dict[k] = v }
        let a = try writeOMC(manifest(), files: dict).bytes
        let file = try readOMC(data: a)
        XCTAssertEqual(file.entries.map(\.name), ["mimetype", "manifest.json", "pages/001.png", "pages/002.png", "aa/a.bin", "zz/b.bin"])
        XCTAssertEqual(a, try writeOMC(manifest(), files: dict).bytes)
    }

    func testInvalidUTF8ManifestIsRejected() throws {
        let bad = try writeZip([(name: "manifest.json", data: Data([0x7B, 0xFF, 0x7D]))] + files().map { ($0.key, $0.value) })
        assertRejects(bad, .manifest)
    }
}
