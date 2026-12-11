# Changelog

All notable changes to this package are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the package follows
[Semantic Versioning](https://semver.org/).

## [1.0.0] - 2026-12-11

First release, following Open Manga Chapter specification 1.0.0 and matching
`@openmangachapter/omc` 1.0.0.

### Added

- `OMC` library (Foundation only, Linux included):
  - reading `.omc` files from memory or in place from disk, with every rejection rule of §7.1
    and §8 and the reader warnings of the JavaScript library;
  - a JSON layer with duplicate-key detection, a depth limit and key order;
  - manifest model that keeps unknown members, `validateManifest`, `normalizeManifest`,
    `requiredFeatures`, tracks, credits, spreads and chapter keys;
  - rich text (§2.1), furigana levels with the KANJIDIC2 grade table, `addReadings` with any
    `ReadingTokenizer`;
  - the text layout profile (§5) with a pluggable `TextMeasurer`, identical to the JavaScript
    library's output;
  - render plans (`planPage`) for masks, lettering, E-Ink and SFX halos;
  - a deterministic writer (`writeOMC`, `writeZip`) giving the same bytes as the JavaScript
    library.
- `OMCUI` library (iOS 15, macOS 12, visionOS 1):
  - `OMCRenderer`: CoreGraphics and CoreText rendering to `CGImage` or any `CGContext`;
  - embedded fonts loaded per file with `CTFontManagerCreateFontDescriptorFromData`, never
    registered globally; `CoreTextMeasurer`;
  - ImageIO decoding with downsampling;
  - `OMCPageView` (SwiftUI) with note markers and bubble taps, and `OMCPageViewController`;
  - `AppleReadingTokenizer`, readings from the system's Japanese segmentation.
- Tests porting the JavaScript test suite, plus conformance tests against output of the
  JavaScript library (`Tests/OMCTests/Golden`).
