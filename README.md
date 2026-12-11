# OpenMangaChapter for Swift

Read, validate, write, lay out and render **Open Manga Chapter** (`.omc`) files on iOS, iPadOS,
macOS and visionOS. Follows specification 1.0.0. No dependencies.

It is a port of the JavaScript library [`@openmangachapter/omc`](https://www.npmjs.com/package/@openmangachapter/omc)
and behaves the same way: the same checks on open, the same warnings, the same text layout
(to the bit, given the same measurer), language tracks, the learner view with furigana levels,
translator notes, two-page spreads, E-Ink mode and reading-progress keys. An app built on it
shows a chapter the way the OMC Reader desktop app does.

The package has two libraries:

| Library | Needs | Contents |
| --- | --- | --- |
| `OMC` | Foundation only (also Linux) | Reading, validating, writing, rich text, furigana, text layout with your own measurer, render plans |
| `OMCUI` | CoreGraphics, CoreText, ImageIO, SwiftUI (iOS 15, macOS 12, visionOS 1) | Font loading, CoreText measuring, page rendering to `CGImage` or any `CGContext`, `OMCPageView` |

`OMCUI` re-exports `OMC`, so apps import only `OMCUI`.

- [Install](#install)
- [Open a chapter and draw a page](#open-a-chapter-and-draw-a-page)
- [Errors and warnings](#errors-and-warnings)
- [Language tracks and the rendering model](#language-tracks-and-the-rendering-model)
- [Building a reader](#building-a-reader): notes, tapping bubbles, spreads, progress, E-Ink
- [Learner view and furigana](#learner-view-and-furigana)
- [Text layout without UI](#text-layout-without-ui)
- [Write a chapter](#write-a-chapter)
- [API reference](#api-reference)

## Install

**Swift Package Manager.** Add the package to `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/filipeneves/omc-swift.git", from: "1.0.0"),
],
targets: [
    .target(name: "MyReader", dependencies: [
        .product(name: "OMCUI", package: "omc-swift"),   // or "OMC" for the core only
    ]),
]
```

**Xcode.** File › Add Package Dependencies…, enter
`https://github.com/filipeneves/omc-swift`, and add `OMCUI` (or `OMC`) to your app target.

Register the `.omc` type in your app's `Info.plist` (exported or imported type
`application/vnd.open-manga-chapter+zip`, extension `omc`, conforming to `public.zip-archive`)
to open chapters from Files and AirDrop.

## Open a chapter and draw a page

```swift
import OMCUI

let file = try OMCFile(contentsOf: url)           // read in place, never loaded whole
let renderer = OMCRenderer(file: file)            // loads the embedded fonts, for this file only

tracksOf(file.manifest)                           // ["raw", "en", "pt-BR", ...]
let page = try renderer.render(pageIndex: 0, options: RenderOptions(
    track: "en",                                  // a language, "raw", or "learner"
    scale: 0.5                                    // output pixels per image pixel
))
page.image                                        // CGImage, round(width × scale) by round(height × scale)
page.result.bubbles                               // outlines, notes and fitted text, in reading order
page.result.overflow                              // ids of bubbles whose text did not fit even at 6 px
```

In SwiftUI, show a page with `OMCPageView`. It renders off the main actor at the view's size
times the display scale, and keeps the page's aspect ratio:

```swift
OMCPageView(renderer: renderer, pageIndex: index, options: RenderOptions(track: track))
    .onBubbleTap { bubble in selected = bubble }
    .onNoteTap { bubble, note in shownNote = note }
```

Page indices are 0-based everywhere in the API. `OMCRenderer` is thread-safe; render pages on a
background task (as `OMCPageView` does) and keep one renderer per open chapter.

To draw into a context you already have (a `UIGraphicsImageRenderer`, a PDF, a tile), call
`renderer.draw(pageIndex:options:in:flipped:)`. It draws at `options.scale` with the page's
top-left corner at the origin; pass `flipped: true` for UIKit contexts, whose y axis points down.

**UIKit.** `OMCPageViewController` wraps the view in a `UIHostingController`:

```swift
let controller = OMCPageViewController(renderer: renderer, pageIndex: 0, options: RenderOptions(track: "en"),
                                       onBubbleTap: { bubble in /* … */ },
                                       onNoteTap: { bubble, note in /* … */ })
pageViewController.setViewControllers([controller], direction: .forward, animated: false)
```

Or render `CGImage`s yourself and show them in a `UIImageView` (`UIImage(cgImage:scale:orientation:)`).

## Errors and warnings

Before anything is decoded, `readOMC` (and `OMCFile(contentsOf:)`) applies every rule the spec
says a reader must reject a file for (§7.1, §8), and throws an `OMCError` when one fails. Its
`code` is stable, so you can show your own message; the raw values are the JavaScript library's:

| `code` | Raw value | Meaning |
| --- | --- | --- |
| `.notZip`, `.corrupt` | `not-zip`, `corrupt` | The file is not a ZIP archive, or its structure is damaged. |
| `.zip64` | `zip64` | The archive uses ZIP64. |
| `.compressed`, `.encrypted`, `.dataDescriptor`, `.symlink` | `compressed`, `encrypted`, `data-descriptor`, `symlink` | An entry is not plain STORE. |
| `.entryName` | `entry-name` | An entry name, or a page image path, is unsafe, invalid or a duplicate. |
| `.mimetype` | `mimetype` | The `mimetype` entry is missing or wrong. |
| `.manifest` | `manifest` | `manifest.json` is missing, is not valid UTF-8 JSON, or lacks `series`, `chapter` or `pages`. |
| `.version` | `version` | `specVersion` is not 1.x. |
| `.limit` | `limit` | A limit of §8.1 is exceeded: size, entries, pages, bubbles, image pixels or JSON depth. |
| `.missingImage`, `.image` | `missing-image`, `image` | A page image is missing, or is not WebP, PNG or JPEG (or, when rendering, could not be decoded). |
| `.invalid` | `invalid` | The writer found errors in the manifest or a missing file, `file.read(_:)` was given a path that isn't in the archive, or a page index is out of range. |

```swift
do {
    let file = try OMCFile(contentsOf: url)
    for w in file.warnings { print(w) }
} catch let error as OMCError {
    showError(error.code, error.message)
}
```

Problems a reader should tolerate go into `file.warnings` instead, as sentences you can show as
they are. The chapter still opens. They include:

- a missing cover, font or patch;
- a font that does not match its declared format;
- an image whose aspect ratio differs from the manifest;
- an animated image;
- a feature in `requires` that this library does not know;
- every finding of `validateManifest`, written as, for example,
  `manifest/pages/0/bubbles/1/order: repeats the reading order 1`.

`renderer.warnings` adds fonts that CoreText could not load (a system font is used for them).

Entries are read in place: `OMCFile(contentsOf:)` reads the archive through a `FileHandle`, and
`file.read(path)` reads one entry. `readOMC(_:)` accepts any `OMCByteSource`, for files that
live elsewhere.

## Language tracks and the rendering model

A chapter has these tracks:

- `raw` (`OMCTrack.raw`): the page images as they are;
- one track per language in `chapter.availableLanguages`;
- `learner` (`OMCTrack.learner`), when bubbles carry `sourceText`.

The renderer draws the page image first. Then, in reading order, it draws the mask (`fill`,
`patch` or `none`, with `feather`) and the lettering of every bubble that has text in the
selected track. A bubble without text in that track is left exactly as the image shows it.
Another language is never used in its place (§4).

`letteringFor(_:track:)` returns the text a bubble shows in a track, or nil when the bubble is
left alone. Use it to outline untranslated bubbles, as the reader does.

What is drawn is decided by `planPage(_:pageIndex:options:families:measurer:)` in `OMC`, so it
is the same on every platform and tested on Linux; `OMCUI` only paints the plan with
CoreGraphics and CoreText.

## Building a reader

**Translator notes.** `result.bubbles[i].note` holds the bubble's note in the current track. It
is never set in `raw` or `learner`. `OMCPageView` shows a small round marker at the bubble's
top-right corner, like the desktop reader, when you give it `onNoteTap`. For your own views,
`noteMarkerRect(_:pageWidth:)` gives the marker's rectangle in image space.

**Tapping a bubble.** Map the touch to image space and ask which bubble is on top there:

```swift
let p = toImageSpace(x: touch.x, y: touch.y, scale: viewWidth / page.width)
if let bubble = bubbleAt(page.bubbles, x: p.x, y: p.y) {
    show(bubble.sourceText, bubble.translations, bubble.notes)
}
```

`OMCPageView.onBubbleTap` does this for you.

**Two-page spreads.** `spreadsOf(_:)` groups pages for a two-page view (iPad in landscape):

- the first page stands alone, unless `chapter.spreadStart` is `.paired`;
- pages stored as spreads stand alone;
- `left` and `right` follow the reading direction.

**Chapter info.** `creditsFor(_:track:)` lists the credits that apply to a track.
`manifest.rights` holds the licences of the artwork and of each translation.

**Reading progress.** `chapterKey(_:)` returns the key the desktop reader saves progress under:
series id, volume and number. Store progress under it to stay compatible.

**E-Ink.** With `eink: true`, pages render the way they do in the reader's E-Ink mode:

- the page goes to grey, with a contrast curve that sends paper to white and ink to black;
- masks and lettering become black or white;
- feathering is skipped;
- patches turn grey.

`blackAndWhite: true` changes only the text colours. Pages flagged `grayscale` are already
8-bit grey.

**SFX legibility.** As in the desktop reader, sound effects without a `stroke` get a soft halo in
the opposite colour. Pass `sfxHalo: false` to draw them without it.

**Memory.** Page images are decoded with ImageIO, downsampled while decoding to the size they
are drawn at, and a few are cached per renderer. Large chapters can be opened from disk without
loading the archive.

## Learner view and furigana

The `learner` track letters each bubble's `sourceText` back into its balloon, in the source
language (§4.1). `sourceText` is the transcription of the original lettering, and it keeps any
ruby the author wrote. `hasLearnerView(_:)` tells you whether a chapter has a learner view.

**Furigana levels.** `furiganaLevel` hides the readings a reader already knows, in any track:

- `0` shows every reading;
- `1` to `6` hide readings of kanji taught up to that school grade;
- `7` hides readings for every jōyō kanji.

A word keeps its reading while any of its kanji is above the level. Glosses, such as 本気 read as
マジ, always stay. `furiganaLevels` has labels for a menu.

```swift
try renderer.render(pageIndex: 0, options: RenderOptions(track: OMCTrack.learner, furiganaLevel: 3))
rubyForLevel("{先輩|せんぱい}と{一|いち}", level: 1)   // "{先輩|せんぱい}と一"
```

`ruby: false` lays the text out with no readings at all (§5.6), like the reader's furigana switch.

**Automatic readings.** The desktop reader adds readings to source text that has none, using a
morphological analyser. Any type conforming to `ReadingTokenizer` works: it splits text into
`ReadingToken`s (`surface`, `reading` in katakana or hiragana), like kuromoji's tokens.

`AppleReadingTokenizer` (in `OMCUI`) uses the system's Japanese word segmentation and needs no
dictionary. Its readings are less accurate than a dictionary's, so prefer an analyser such as
MeCab with IPADIC or Sudachi where readings matter, through a small adapter:

```swift
struct MeCabTokenizer: ReadingTokenizer {
    let mecab: MeCab                                  // your wrapper
    func tokenize(_ text: String) -> [ReadingToken] {
        mecab.parse(text).map { ReadingToken(surface: $0.surface, reading: $0.reading) }
    }
}

let tokenizer = AppleReadingTokenizer()
let options = RenderOptions(track: OMCTrack.learner, transformText: { text, _, _ in
    needsReadings(text) ? addReadings(text, tokenizer: tokenizer) : text
})
```

Readings the author wrote are never replaced; only the rest of the text is analysed.
`transformText` runs on the rendering thread, so the tokenizer must be `Sendable`.

## Text layout without UI

`layoutBubbleText(_:text:language:measurer:options:)` implements the text layout profile (§5):

- the text box and font resolution;
- greedy line breaking, without hyphenation;
- the CJK line-start rule;
- vertical layout, with rotated and raised punctuation and tate-chu-yoko;
- shrink-to-fit in 7% steps, down to 6 px;
- ruby.

It runs anywhere, Linux included; you give it a `TextMeasurer`. On Apple platforms,
`CoreTextMeasurer` measures with the system and embedded fonts:

```swift
struct MyMeasurer: TextMeasurer {
    func measure(_ text: String, font: FontSpec) -> Double { myFont.advance(text, size: font.size) }
}

let layout = layoutBubbleText(bubble, text: "Senpai... is it really here?", language: "en", measurer: MyMeasurer())
layout.size      // fitted em size
layout.pieces    // glyph runs with positions, in image space
layout.fits      // false if it overflowed even at 6 px
```

Given a measurer that returns the same widths, the layout is the same, to the bit, as the
JavaScript library's (the test suite checks this against output of the JavaScript library).

If you composite pages yourself, `renderer.drawText(_:_:)` draws one `TextOperation` of a
`PagePlan` into a context whose transform maps image space.

## Write a chapter

```swift
let issues = validateManifest(manifest)          // [Issue]: level, path, message
let result = try writeOMC(manifest, files: [
    "pages/001.webp": page1,
    "fonts/anime-ace.woff2": font,
])
try result.bytes.write(to: url)
```

The writer:

- puts `mimetype` first, with its data at byte 38;
- stores every entry uncompressed, with its CRC and sizes in the local header;
- uses no data descriptors and no ZIP64;
- fills `requires` from what the tracks use;
- writes files the manifest doesn't reference after the ones it does;
- always gives the same bytes for the same input (the same bytes as the JavaScript library).

It refuses manifests with errors or missing files. Pass `WriteOptions(force: true)` to write
anyway, or `WriteOptions(autoRequires: false)` to keep your own `requires`. A `[String: Data]`
of files is written in sorted order; pass an `OrderedMap<Data>` to choose the order.

## API reference

Every public declaration has a documentation comment (build the DocC archive with Xcode's
Product › Build Documentation). These tables give an overview.

### Files (`OMC`)

| Declaration | Description |
| --- | --- |
| `OMCFile(contentsOf:)`, `OMCFile(data:)` | Opens a chapter from disk (read in place) or from memory. Throws `OMCError`. |
| `readOMC(_:)`, `readOMC(data:)`, `readOMC(contentsOf:)` | The same as functions; `readOMC(_:)` takes any `OMCByteSource`. |
| `OMCFile` | `manifest` (normalised), `warnings`, `entries`, `images` (header sizes by path), `source`. Methods: `has(_:)`, `entry(_:)`, `read(_:)`, `mimeType(of:)`. |
| `writeOMC(_:files:options:)` | Packs a conforming archive. Returns `WriteResult` (`bytes`, `issues`). `WriteOptions`: `autoRequires`, `force`. |
| `OMCError` | `code` (see [Errors and warnings](#errors-and-warnings)) and `message`. |
| `OMCByteSource`, `DataByteSource`, `FileByteSource` | Random-access byte sources. |

### Rendering (`OMCUI`)

| Declaration | Description |
| --- | --- |
| `OMCRenderer(file:latinFallbackFamily:)` | Loads a chapter's fonts and renders its pages. Thread-safe. |
| `renderer.render(pageIndex:options:)` | Renders into a new sRGB bitmap. Returns `RenderedPage` (`image`, `result`). |
| `renderer.draw(pageIndex:options:in:flipped:)` | Draws into any `CGContext`. Returns `RenderResult`. |
| `renderer.plan(pageIndex:options:)` | The `PagePlan` without drawing. |
| `renderer.drawText(_:_:)` | Draws one `TextOperation`. |
| `renderer.warnings` | File warnings plus fonts that could not be loaded. |
| `OMCPageView` | SwiftUI page view. Modifiers: `onBubbleTap`, `onNoteTap`, `onRender`, `refreshID`. |
| `OMCPageViewController` | The view in a `UIHostingController` (UIKit). |
| `OMCFontSet`, `OMCFontResolver`, `ResolvedFont` | Embedded fonts loaded with `CTFontManagerCreateFontDescriptorFromData` (never registered globally); `FontSpec` to `CTFont`. |
| `CoreTextMeasurer` | A `TextMeasurer` backed by CoreText. |
| `OMCImageDecoder.decode(_:maxPixelSize:)` | ImageIO decoding with downsampling. |
| `AppleReadingTokenizer` | A `ReadingTokenizer` using the system's Japanese segmentation. |

### Render model (`OMC`)

| Declaration | Description |
| --- | --- |
| `RenderOptions` | `track`, `scale`, `ruby`, `furiganaLevel`, `transformText`, `eink`, `blackAndWhite`, `sfxHalo`. |
| `RenderResult` | `width`, `height`, `bubbles`, `overflow`. |
| `RenderedBubble` | `id`, `order`, `path` (SVG path of the mask), `lettered`, `layout`, `note`, `draft`. |
| `planPage(_:pageIndex:options:families:measurer:)` | Everything a renderer draws for a page: `PagePlan` with `MaskOperation`s and `TextOperation`s. |
| `toImageSpace(x:y:scale:)` | Converts output points back to image space. |
| `noteMarkerRect(_:pageWidth:)` | Where the reader puts a note marker. |
| `einkTone(_:)`, `einkPixel(r:g:b:)`, `einkPatchPixel(r:g:b:)`, `inverseColor(_:)`, `RGBAColor` | E-Ink and colour helpers. |

### Manifest

| Declaration | Description |
| --- | --- |
| `OMCManifest` and `OMCSeries`, `OMCChapter`, `OMCPage`, `OMCBubble`, `OMCFont`, `OMCStyle`, `OMCCredit`, `OMCRights` | The manifest model. Unknown members are kept in `unknown` and written back. `OMCManifest(jsonText:)`, `jsonText`. |
| `validateManifest(_:)` | Checks the writer rules. Returns `Issue`s: `level`, `path`, `message`. |
| `normalizeManifest(_:)` | Fills defaults and applies the forward-compatibility rules of §7.2. Opening a file already does this. |
| `requiredFeatures(_:)` | The §7.3 features the language tracks use. |
| `referencedPaths(_:)` | Every archive path the manifest references. |
| `tracksOf(_:)` | `raw`, then every language track. Add `learner` when `hasLearnerView(_:)` is true. |
| `letteringFor(_:track:)` | The text a bubble shows in a track, or nil. Never a substitute language. |
| `layoutLanguage(_:track:)` | The language a track's text is laid out in (the source language for `learner`). |
| `sortedBubbles(_:)` | A page's bubbles in reading order. |
| `spreadsOf(_:)` | Two-page views: `Spread` (`pages`, `left`, `right`). |
| `creditsFor(_:track:)` | Chapter-wide credits, plus those for that track. |
| `chapterKey(_:)` | A stable key for progress and bookmarks, the same as the desktop reader's. |

### Bubbles, fonts and colour

| Declaration | Description |
| --- | --- |
| `bubbleAt(_:x:y:)` | The bubble on top at a point in image space, or nil. |
| `bubbleContains(_:x:y:)` | Whether a point is inside a bubble's mask. |
| `maskOutline(_:grow:)`, `maskPath(_:grow:)` | The mask as a `MaskOutline`, or as SVG path data. |
| `textBoxOf(_:)` | The rectangle text is laid out in (§5.1). |
| `textColorOf(_:blackAndWhite:)` | `textColor`, or else black or white depending on the fill's luminance (§5.2). |
| `luminance(_:)` | WCAG 2 relative luminance. |
| `resolveFontId(_:lang:fonts:)` | The embedded font a bubble uses in a language (§5.2), or nil. |
| `fontCovers(_:_:)` | Whether a font declares a language (`pt` covers `pt-BR`). |
| `fallbackFonts(_:)` | The CSS system font stack for a language (as the JavaScript library). |
| `fontFamilyFor(_:language:options:)` | The family a bubble uses. |
| `isCJK(_:)` | Whether a language is Chinese, Japanese or Korean. |

### Text layout

| Declaration | Description |
| --- | --- |
| `layoutBubbleText(_:text:language:measurer:options:)` | The §5 layout. Returns `TextLayout` (`size`, `pieces`, `fits`, `vertical`, `box`, `letterSpacing`). `LayoutOptions`: `fonts`, `families`, `ruby`. |
| `TextMeasurer`, `FontSpec`, `Piece` | The measurer protocol and what it is given; one placed glyph run. |
| `isVertical(_:language:)` | Whether a bubble is laid out in columns (§5.4). |
| `roleStyle(_:language:)` | Weight, style, case and spacing for a role (§5.2). |
| `OMCLayout` | `minFontSize`, `rubyScale`, `shrinkFactor`, `lineStartForbidden`, … |

### Rich text (§2.1)

| Declaration | Description |
| --- | --- |
| `parseRich(_:)`, `serializeRich(_:)` | Convert markup to `TextRun`s (`text`, `bold`, `italic`, `ruby`) and back. |
| `plainText(_:)` | The text without markup or readings. |
| `textChars(_:)` | Characters as the spec counts them, each with its combining marks. |
| `hasRuby(_:)`, `hasMarkup(_:)`, `hasText(_:)` | Quick tests on a text. |

### Furigana

| Declaration | Description |
| --- | --- |
| `rubyForLevel(_:level:)` | Drops the readings a reader at that level already knows. |
| `furiganaLevels` | `FuriganaLevel` (`value`, `label`) for levels 0 to 7. |
| `kanjiGrade(_:)` | School grade 1 to 6, 8 for other jōyō kanji, or nil. |
| `addReadings(_:tokenizer:)` | Adds readings using a `ReadingTokenizer`. |
| `needsReadings(_:)` | Whether the text has kanji without readings. |
| `alignReading(_:_:)` | Splits a reading over the kanji parts of a word. |
| `isKanji(_:)`, `toHiragana(_:)` | Helpers. |

### Low level

| Declaration | Description |
| --- | --- |
| `readZipEntries(_:)` | The archive's entries, checked against §8.2. |
| `writeZip(_:)` | A deterministic, STORE-only ZIP with `mimetype` first. |
| `isValidEntryName(_:)` | Checks the entry-name rules of §1. |
| `crc32(_:)` | CRC-32 checksum. |
| `imageInfo(_:)`, `sniffImage(_:)` | An image's type, size and animation flag, from its header alone. |
| `fontMagicMatches(_:_:)`, `FontFormat.mimeType` | Font signature check, and media types by font format. |
| `parseJSON(_:maxDepth:)`, `serializeJSON(_:indent:)`, `JSONValue`, `OrderedMap` | The JSON layer (duplicate keys, depth limit, key order). |

### Constants and types

`OMCSpec` (`version`, `mimeType`, `fileExtension`), `OMCLimits`, `OMCTrack` (`raw`,
`learner`), `OMCFeature.known`, `BubbleRole.known`, `CreditRole.known`. String-valued manifest
enums (`BubbleRole`, `MaskMode`, …) are open structs: values a newer writer uses survive a read
and write, and `isKnown` tells them apart.

## Develop

```sh
swift build
swift test          # Linux: the OMC tests; macOS: also the OMCUI tests
```

`Tests/OMCTests/Golden/golden.json` holds results of the JavaScript library that the tests
compare against. Regenerate it with `Scripts/golden.mjs` (see the comment at its top).

## Licence

MIT, see [LICENSE](LICENSE).

The kanji grade table behind `furiganaLevel` and `kanjiGrade` is derived from
[KANJIDIC2](https://www.edrdg.org/wiki/index.php/KANJIDIC_Project), the property of the
[Electronic Dictionary Research and Development Group](https://www.edrdg.org/), and is used in
conformance with the Group's [licence](https://www.edrdg.org/edrdg/licence.html)
([CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)). See [NOTICE](NOTICE).
