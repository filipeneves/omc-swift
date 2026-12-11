// Generates Tests/OMCTests/Golden/golden.json from the JavaScript reference library (omc-js).
// The Swift tests replay every case and must produce the same results.
//
//   OMC_JS=../omc-js node Scripts/golden.mjs > Tests/OMCTests/Golden/golden.json
//
// (Or with Docker: docker run --rm -v "$PWD/..:/w" -w /w/omc-swift -e OMC_JS=/w/omc-js node:22 \
//    node Scripts/golden.mjs > Tests/OMCTests/Golden/golden.json)
import path from "node:path";
import { pathToFileURL } from "node:url";

const root = process.env.OMC_JS ?? "../omc-js";
const omc = await import(pathToFileURL(path.resolve(root, "dist/index.js")).href);
const {
  OMC_MIMETYPE,
  OmcError,
  addReadings,
  alignReading,
  bubbleAt,
  bubbleContains,
  chapterKey,
  crc32,
  creditsFor,
  einkTone,
  fallbackFonts,
  fontCovers,
  fontMagicMatches,
  hasLearnerView,
  hasMarkup,
  hasRuby,
  hasText,
  imageInfo,
  isKanji,
  isValidEntryName,
  kanjiGrade,
  layoutBubbleText,
  letteringFor,
  luminance,
  maskPath,
  needsReadings,
  normalizeManifest,
  parseRich,
  plainText,
  readOmcSync,
  requiredFeatures,
  resolveFontId,
  rubyForLevel,
  serializeRich,
  spreadsOf,
  textBoxOf,
  textChars,
  textColorOf,
  toHiragana,
  validateManifest,
  writeOmc,
  writeZip,
} = omc;

// ---------------------------------------------------------------------------
// Fixtures (the same as omc-js/test/helpers.mjs)
// ---------------------------------------------------------------------------

function png(width, height, { animated = false } = {}) {
  const chunk = (type, body) => {
    const out = new Uint8Array(12 + body.length);
    const v = new DataView(out.buffer);
    v.setUint32(0, body.length);
    out.set(new TextEncoder().encode(type), 4);
    out.set(body, 8);
    v.setUint32(8 + body.length, crc32(out.subarray(4, 8 + body.length)));
    return out;
  };
  const ihdr = new Uint8Array(13);
  const v = new DataView(ihdr.buffer);
  v.setUint32(0, width);
  v.setUint32(4, height);
  ihdr.set([8, 0, 0, 0, 0], 8);
  const parts = [new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]), chunk("IHDR", ihdr)];
  if (animated) parts.push(chunk("acTL", new Uint8Array(8)));
  parts.push(chunk("IDAT", new Uint8Array(4)), chunk("IEND", new Uint8Array()));
  return concat(parts);
}

function concat(parts) {
  const out = new Uint8Array(parts.reduce((s, p) => s + p.length, 0));
  let o = 0;
  for (const p of parts) {
    out.set(p, o);
    o += p.length;
  }
  return out;
}

function jpeg(width, height) {
  const app0 = [0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46, 0x00, 0x01, 0x01, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00];
  const sof = [0xff, 0xc2, 0x00, 0x11, 0x08, height >> 8, height & 255, width >> 8, width & 255, 0x03, 1, 0x22, 0, 2, 0x11, 1, 3, 0x11, 1];
  return new Uint8Array([0xff, 0xd8, ...app0, ...sof, 0xff, 0xd9]);
}

function webp(kind, width, height, animated = false) {
  const out = new Uint8Array(40);
  const v = new DataView(out.buffer);
  out.set(new TextEncoder().encode("RIFF"), 0);
  v.setUint32(4, 32, true);
  out.set(new TextEncoder().encode("WEBP"), 8);
  out.set(new TextEncoder().encode(kind), 12);
  if (kind === "VP8 ") {
    v.setUint16(26, width, true);
    v.setUint16(28, height, true);
  } else if (kind === "VP8L") {
    out[20] = 0x2f;
    v.setUint32(21, ((width - 1) & 0x3fff) | (((height - 1) & 0x3fff) << 14), true);
  } else {
    out[20] = animated ? 0x02 : 0;
    const w = width - 1;
    const h = height - 1;
    out.set([w & 255, (w >> 8) & 255, (w >> 16) & 255], 24);
    out.set([h & 255, (h >> 8) & 255, (h >> 16) & 255], 27);
  }
  return out;
}

function bubble(extra = {}) {
  return {
    id: "b1",
    order: 1,
    role: "dialogue",
    shape: "ellipse",
    x: 100,
    y: 100,
    w: 200,
    h: 300,
    fillColor: "#FFFFFF",
    fontId: null,
    fontSize: 20,
    align: "center",
    translations: { en: "Senpai... is it really here?", "pt-BR": "Senpai... é mesmo aqui?" },
    notes: { en: "Senpai: an upperclassman." },
    sourceText: "{先輩|せんぱい}…本当にここですか？",
    ...extra,
  };
}

function manifest(extra = {}) {
  return {
    specVersion: "1.0.0",
    series: {
      id: "lanterns",
      title: "Lanterns of the Night Ward",
      originalTitle: "夜回りの灯",
      author: "",
      artist: "",
      publisher: "",
      genres: [],
      synopsis: "",
      readingDirection: "rtl",
      coverPath: null,
    },
    chapter: {
      number: 1,
      volume: 1,
      title: "The Lanterns Light Themselves",
      releaseDate: "2026-12-02",
      coverPath: null,
      defaultLanguage: "en",
      availableLanguages: ["en", "pt-BR"],
      sourceLanguage: "ja",
    },
    fonts: [],
    pages: [
      { index: 1, imagePath: "pages/001.png", width: 600, height: 850, isSpread: false, grayscale: true, bubbles: [bubble()] },
      { index: 2, imagePath: "pages/002.png", width: 600, height: 850, isSpread: false, grayscale: true, bubbles: [] },
    ],
    ...extra,
  };
}

const files = () => ({ "pages/001.png": png(600, 850), "pages/002.png": png(600, 850) });

const measurer = {
  measure(text, font) {
    const size = Number(/([\d.]+)px/.exec(font)[1]);
    return [...text].reduce((s, ch) => s + ((ch.codePointAt(0) ?? 0) >= 0x2e80 ? 1 : 0.5) * size, 0);
  },
};

const b64 = (bytes) => Buffer.from(bytes).toString("base64");
const enc = new TextEncoder();

// ---------------------------------------------------------------------------
// Layout
// ---------------------------------------------------------------------------

const fonts = [
  { id: "ace", name: "Ace", role: "dialogue", langCodes: ["en", "pt"], filePath: "fonts/ace.woff2", format: "woff2" },
  { id: "kosugi", name: "Kosugi", role: "general", langCodes: ["ja"], filePath: "fonts/kosugi.ttf", format: "ttf" },
  { id: "boom", name: "Boom", role: "sfx", langCodes: [], filePath: "fonts/boom.otf", format: "otf" },
];
const families = { ace: "omc1-ace", kosugi: "omc1-kosugi" };

const layoutCases = [
  ["en default", bubble(), "Senpai... is it really here?", "en"],
  ["pt-BR default", bubble(), "Senpai... é mesmo aqui?", "pt-BR"],
  ["en narrow", bubble({ x: 0, y: 0, w: 141.24, h: 400 }), "aaaa bbbb cccc", "en"],
  ["en long word", bubble({ x: 0, y: 0, w: 141.24, h: 400 }), "abcdefghijkl", "en"],
  ["en overflow", bubble({ x: 0, y: 0, w: 20, h: 20 }), "this text is far too long to ever fit here", "en"],
  ["en split word", bubble({ x: 0, y: 0, w: 40, h: 300, shape: "rect" }), "Supercalifragilistic expialidocious", "en"],
  ["ja hanging", bubble({ x: 0, y: 0, w: 141.24, h: 600, writingMode: "horizontal" }), "あいうえお。かきく", "ja"],
  ["ja vertical", bubble({ x: 0, y: 0, w: 100, h: 300 }), "先輩…本当", "ja"],
  ["ja vertical ruby", bubble({ x: 50, y: 40, w: 160, h: 420 }), "{先輩|せんぱい}…本当にここですか？", "ja"],
  ["ja vertical mono ruby", bubble({ w: 180, h: 400 }), "{漢字|かん|じ}を{読|よ}む。「はい」", "ja"],
  ["ja vertical tcy", bubble({ w: 160, h: 420 }), "第12話!?ABC 123です!!\nえっ?!!", "ja"],
  ["ja vertical hang", bubble({ x: 0, y: 0, w: 300, h: 200, writingMode: "vertical" }), "あいう。えお、かき", "ja"],
  ["ja vertical align left", bubble({ align: "left", w: 180, h: 400 }), "ありがとう\nございます", "ja"],
  ["ja vertical align right", bubble({ align: "right", w: 180, h: 400 }), "ありがとう\nございます", "ja"],
  ["ja vertical rotated ruby", bubble({ w: 180, h: 400 }), "{一|ーー}「（テスト）」", "ja"],
  ["ja vertical long reading", bubble({ w: 180, h: 400 }), "{雨|あめふりのひ}だ", "ja"],
  ["ja horizontal ruby", bubble({ w: 400, h: 200, writingMode: "horizontal" }), "{漢字|かんじ}と{漢字|かん|じ}の{本気|マジ}", "ja"],
  ["ja horizontal ruby hidden", bubble({ w: 400, h: 200, writingMode: "horizontal" }), "{漢字|かんじ}と{漢字|かん|じ}", "ja", { ruby: false }],
  ["ja horizontal long reading", bubble({ w: 300, h: 200, writingMode: "horizontal" }), "{雨|あめふりのひ}だ。", "ja"],
  ["en rich", bubble({ w: 400, h: 300 }), "**Bold** and *italic* ***both*** done", "en"],
  ["en shout", bubble({ role: "shout" }), "watch out!", "en"],
  ["en sfx", bubble({ role: "sfx", shape: "rect", w: 300, h: 120 }), "boom", "en"],
  ["en thought", bubble({ role: "thought" }), "I wonder *why* she left...", "en"],
  ["ja thought", bubble({ role: "thought", writingMode: "horizontal", w: 300, h: 200 }), "どうして", "ja"],
  ["en narration left", bubble({ role: "narration", shape: "rect", align: "left", w: 400, h: 200 }), "Meanwhile, at the shrine of the night ward...", "en"],
  ["en right", bubble({ shape: "rect", align: "right", w: 400, h: 200 }), "Right aligned text here", "en"],
  ["polygon textBox", bubble({ shape: "polygon", points: [[0, 0], [300, 20], [280, 260], [10, 240]], x: 0, y: 0, w: 300, h: 260, textBox: { x: 40, y: 50, w: 200, h: 140 } }), "Polygons use their text box", "en"],
  ["polygon no textBox", bubble({ shape: "polygon", points: [[0, 0], [300, 20], [280, 260], [10, 240]], x: 0, y: 0, w: 300, h: 260 }), "Inset like an ellipse", "en"],
  ["textBox tiny", bubble({ textBox: { x: 10, y: 10, w: 2, h: 3 } }), "Hi", "en"],
  ["newlines", bubble({ w: 400, h: 400 }), "Line one\nLine two\r\nThree\rFour\n\nSix", "en"],
  ["spaces only", bubble(), "   ", "en"],
  ["empty", bubble(), "", "en"],
  ["leading spaces", bubble({ w: 300 }), "   lead and trail   ", "en"],
  ["ko breaks anywhere", bubble({ w: 160, h: 400 }), "안녕하세요 반갑습니다. 잘 부탁드립니다!", "ko"],
  ["zh-Hant vertical", bubble({ w: 160, h: 420 }), "這是什麼？我不知道……", "zh-Hant"],
  ["zh horizontal auto", bubble({ w: 300, h: 300 }), "这是什么？我不知道……", "zh-Hans"],
  ["characters", bubble({ w: 400, h: 300 }), "é 𠮟る 葛\u{E0100}城", "en"],
  ["characters ja", bubble({ w: 160, h: 400 }), "𠮟る葛\u{E0100}城", "ja"],
  ["fonts embedded", bubble(), "Font resolution", "en", { fonts, families }],
  ["fonts pt", bubble(), "Fonte", "pt-BR", { fonts, families }],
  ["fonts ja general", bubble(), "日本語", "ja", { fonts, families }],
  ["fonts sfx unloaded", bubble({ role: "sfx" }), "bam", "en", { fonts, families }],
  ["fonts fontIds", bubble({ fontId: "ace", fontIds: { JA: "kosugi" } }), "日本語", "ja", { fonts, families }],
  ["tr shout", bubble({ role: "shout", w: 300 }), "istanbul ılık", "tr"],
  ["de shout", bubble({ role: "shout", w: 300 }), "straße", "de"],
  ["en ruby word", bubble({ w: 400, h: 200 }), "The {Tokyo|とうきょう}Tower and {Kyoto|きょう|と}", "en"],
  ["en ruby sfx", bubble({ w: 400, h: 200, role: "sfx" }), "{doki|ドキ} doki", "en"],
  ["vertical latin", bubble({ w: 200, h: 400, writingMode: "vertical" }), "OK GO 1234 ab!? done", "en"],
  ["vertical sfx", bubble({ w: 200, h: 400, writingMode: "vertical", role: "sfx" }), "ドドド ab", "ja"],
  ["vertical overflow", bubble({ x: 0, y: 0, w: 30, h: 60, writingMode: "vertical" }), "とても長い文章がここに入っていますとても長い文章", "ja"],
  ["learner und", bubble(), "{先輩|せんぱい}…本当にここですか？", "und"],
  ["invalid lang", bubble(), "Some text", "x"],
  ["big font", bubble({ fontSize: 64, w: 500, h: 500 }), "Shrink me down until I fit nicely in this bubble", "en"],
  ["rect huge", bubble({ shape: "rect", x: 10, y: 20, w: 1000, h: 100 }), "A wide caption box", "en"],
  ["hang chain", bubble({ x: 0, y: 0, w: 141.24, h: 600, writingMode: "horizontal" }), "あいうえお」」」かきく", "ja"],
  ["en hang ignored", bubble({ x: 0, y: 0, w: 120, h: 600 }), "word word, word. word!", "en"],
];

const layout = layoutCases.map(([name, b, text, lang, opts = {}]) => {
  const out = layoutBubbleText(b, text, lang, { measurer, ...opts });
  return { name, bubble: b, text, lang, options: { ruby: opts.ruby, fonts: opts.fonts, families: opts.families }, expected: out };
});

// ---------------------------------------------------------------------------
// Geometry and colour
// ---------------------------------------------------------------------------

const shapes = [
  { x: 0, y: 0, w: 100, h: 200, shape: "ellipse" },
  { x: 10.123, y: -5.555, w: 33.333, h: 44.444, shape: "ellipse" },
  { x: 0, y: 0, w: 1000, h: 100, shape: "rect" },
  { x: 3, y: 4, w: 10, h: 10, shape: "rect" },
  { x: 0, y: 0, w: 300, h: 260, shape: "polygon", points: [[0, 0], [300, 20], [280, 260], [10, 240]] },
  { x: 0, y: 0, w: 10, h: 9, shape: "polygon", points: [[0, 0], [10, 0], [5, 9]] },
  { x: 0, y: 0, w: 10, h: 10, shape: "polygon", points: [[0, 0], [10, 0]] },
  { x: 5, y: 5, w: 50, h: 20, shape: "star" },
  { x: 0, y: 0, w: 100, h: 200, shape: "ellipse", textBox: { x: 5, y: 6, w: 7, h: 8 } },
  { x: 0, y: 0, w: 100, h: 200, shape: "rect", textBox: { x: 5, y: 6, w: 0, h: 8 } },
  { x: 0, y: 0, w: 4, h: 4, shape: "ellipse" },
];
const geometry = shapes.map((s) => ({
  bubble: s,
  textBox: textBoxOf(s),
  path: maskPath(s),
  grown: maskPath(s, 2.5),
  shrunk: maskPath(s, -1.25),
  hits: [
    [5, 5],
    [50, 100],
    [0, 0],
    [150, 130],
    [6, 2],
    [12, 9],
  ].map(([x, y]) => bubbleContains(s, x, y)),
}));

const hitBubbles = [
  bubble({ id: "a", order: 1, x: 0, y: 0, w: 100, h: 100 }),
  bubble({ id: "b", order: 2, shape: "rect", x: 50, y: 50, w: 100, h: 100 }),
  bubble({ id: "c", order: 2, shape: "polygon", points: [[60, 60], [140, 60], [100, 140]], x: 60, y: 60, w: 80, h: 80 }),
];
const hitPoints = [];
for (let x = -10; x <= 160; x += 10) for (let y = -10; y <= 160; y += 10) hitPoints.push([x, y, bubbleAt(hitBubbles, x, y)?.id ?? null]);

const colors = ["#FFFFFF", "#000000", "#202020", "#808080", "#ff0000", "#00FF0080", "#bada55", "nonsense", "#123", " #FFFFFF "].map((c) => ({
  color: c,
  luminance: luminance(c),
  text: textColorOf({ fillColor: c }),
  bw: textColorOf({ fillColor: c }, true),
  withText: textColorOf({ fillColor: c, textColor: "#FF0000" }, true),
}));

// ---------------------------------------------------------------------------
// Rich text and furigana
// ---------------------------------------------------------------------------

const richInputs = [
  "a **b** *c*",
  "***both*** plain",
  "**unclosed bold",
  "****four",
  "*****five*",
  "{漢字|かん|じ}",
  "{漢字|かんじ}",
  "{漢字|か|ん|じ}",
  "\\*not\\* {a|} {b|c}",
  "x **y** {z|w} \\{",
  "{a|b",
  "{a\n|b}",
  "{a{b|c}",
  "{|b}",
  "{a|b|}",
  "{a\\|b|c}",
  "{**a**|b}",
  "**{先輩|せんぱい}**と",
  "back\\slash \\q \\\\ \\",
  "line\nbreak",
  "{𠮟|しっ}る",
  "{葛\u{E0100}城|かつ|らぎ}",
  "| } { lone",
  "",
];
const rich = richInputs.map((s) => ({
  input: s,
  runs: parseRich(s),
  serialized: serializeRich(parseRich(s)),
  plain: plainText(s),
  hasRuby: hasRuby(s),
  hasMarkup: hasMarkup(s),
  hasText: hasText(s),
  chars: textChars(s),
}));

const tokenizer = {
  dict: { 先輩: "センパイ", 本当: "ホントウ", 食べる: "タベル", 夜回り: "ヨマワリ", 東京: "トウキョウ", お茶: "オチャ", 大人: "オトナ" },
  tokenize(text) {
    const out = [];
    let i = 0;
    while (i < text.length) {
      const word = Object.keys(this.dict).find((w) => text.startsWith(w, i));
      if (word) {
        out.push({ surface_form: word, reading: this.dict[word] });
        i += word.length;
      } else {
        out.push({ surface_form: text[i], reading: "*" });
        i++;
      }
    }
    return out;
  },
};
const readingTexts = ["先輩…本当に？", "{先輩|せんぱい}と**本当**", "ひらがな", "東京でお茶を食べる大人", "夜回りの*先輩*", "x", "本当\\*"];
const readings = readingTexts.map((t) => ({ input: t, output: addReadings(t, tokenizer), needs: needsReadings(t) }));
const aligns = [
  ["食べる", "タベル"],
  ["夜回り", "ヨマワリ"],
  ["です", "デス"],
  ["お茶", "オチャ"],
  ["大人", "オトナ"],
  ["東京", "トウキョウ"],
  ["食べる", "ノム"],
  ["見る", "ミル"],
  ["取り扱い", "トリアツカイ"],
  ["人々", "ヒトビト"],
  ["一ヶ月", "イッカゲツ"],
  ["先輩", undefined],
  ["先輩", "*"],
  ["漢字", "かんじ"],
  ["ア漢", "アカン"],
].map(([s, r]) => ({ surface: s, reading: r ?? null, parts: alignReading(s, r) }));

const levelTexts = [
  "{先輩|せんぱい}と{一|いち}",
  "{本気|マジ}",
  "{漢字|かん|じ}を{読|よ}む",
  "{東京|とうきょう}",
  "{人々|ひとびと}",
  "{ひらがな|hiragana}",
  "**{学校|がっこう}**の{鬱|うつ}",
  "{葛\u{E0100}|くず}",
  "plain text",
];
const levels = levelTexts.map((t) => ({ input: t, outputs: [0, 1, 2, 3, 4, 5, 6, 7, 8].map((l) => rubyForLevel(t, l)) }));
const grades = [..."一輩先学校鬱葛人々ヶa本気"].map((c) => ({ char: c, grade: kanjiGrade(c) ?? null, kanji: isKanji(c) }));
grades.push({ char: "葛\u{E0100}", grade: kanjiGrade("葛\u{E0100}") ?? null, kanji: isKanji("葛\u{E0100}") });
const hiragana = ["センパイ", "ヴァイオリン", "ヶヵ", "カタカナとひらがな、ABC"].map((s) => ({ input: s, output: toHiragana(s) }));

// ---------------------------------------------------------------------------
// Manifest helpers
// ---------------------------------------------------------------------------

const lettering = (() => {
  const b = bubble({ translations: { en: "Hi", fr: "   ", "PT-br": "Olá" } });
  return ["en", "EN", "fr", "pt-PT", "pt-BR", "raw", "learner", "de"].map((t) => ({ track: t, text: letteringFor(b, t) }));
})();

const fontRes = (() => {
  const list = [
    { id: "gen", role: "general", langCodes: [] },
    { id: "pt", role: "dialogue", langCodes: ["pt"] },
    { id: "ja", role: "general", langCodes: ["ja"] },
    { id: "zh", role: "general", langCodes: ["zh-Hant"] },
  ];
  const queries = [
    [{ role: "dialogue", fontId: null }, "pt-BR"],
    [{ role: "dialogue", fontId: null }, "en"],
    [{ role: "dialogue", fontId: "missing", fontIds: { ja: "ja" } }, "ja"],
    [{ role: "dialogue", fontId: "missing", fontIds: { JA: "ja" } }, "ja-JP"],
    [{ role: "shout", fontId: null }, "zh-hant"],
    [{ role: "shout", fontId: null }, "zh-Hans"],
    [{ role: "sfx", fontId: "gen" }, "ko"],
  ];
  return {
    fonts: list,
    results: queries.map(([b, l]) => ({ bubble: b, lang: l, id: resolveFontId(b, l, list) })),
    covers: [
      [["pt"], "pt-BR"],
      [["pt-BR"], "pt"],
      [[], "xx"],
      [["EN"], "en-us"],
      [["zh-Hant"], "zh-Hant-TW"],
    ].map(([c, l]) => ({ langCodes: c, lang: l, covers: fontCovers({ langCodes: c }, l) })),
    fallbacks: ["ja", "ZH-Hant", "ko-KR", "en", "", "und"].map((l) => ({ lang: l, stack: fallbackFonts(l) })),
  };
})();

const spreads = (() => {
  const out = [];
  for (const [flags, start, dir] of [
    [[false, false, false, true, false], "alone", "rtl"],
    [[false, false, false, true, false], "paired", "rtl"],
    [[false, false, false, false], "alone", "ltr"],
    [[true, false, false], undefined, "ltr"],
    [[false], "paired", "rtl"],
    [[], "alone", "rtl"],
    [[false, false, true, false, false, false], "paired", "ltr"],
  ]) {
    const m = manifest();
    m.series.readingDirection = dir;
    if (start) m.chapter.spreadStart = start;
    m.pages = flags.map((s, i) => ({ index: i + 1, imagePath: `p/${i}.png`, width: 1, height: 1, isSpread: s, grayscale: false, bubbles: [] }));
    out.push({ manifest: m, spreads: spreadsOf(m) });
  }
  return out;
})();

const keys = [manifest(), manifest({ series: { ...manifest().series, id: "" }, chapter: { ...manifest().chapter, volume: null, number: 10.5 } })];
keys.push(manifest({ series: { ...manifest().series, id: "", title: "" }, chapter: { ...manifest().chapter, volume: 2.5, number: 0.1 } }));
const chapterKeys = keys.map((m) => ({ manifest: m, key: chapterKey(m) }));

const credits = (() => {
  const m = manifest({
    credits: [
      { role: "translator", name: "T", language: "en" },
      { role: "letterer", name: "L", language: "EN" },
      { role: "cleaner", name: "C", language: null },
      { role: "dancer", name: "D" },
      { role: "editor", name: "E", language: "pt-BR" },
    ],
  });
  return { manifest: m, en: creditsFor(m, "en"), ptBR: creditsFor(m, "pt-br"), normalized: normalizeManifest(m).credits };
})();

// ---------------------------------------------------------------------------
// Validation
// ---------------------------------------------------------------------------

const broken = [];
{
  const m = manifest();
  m.series.title = "";
  m.pages[1].imagePath = "pages/001.png";
  m.pages[0].bubbles = [bubble(), bubble({ id: "b2", x: 500, w: 200 }), bubble({ id: "b3", order: 2, w: 0 })];
  broken.push(m);
}
{
  const m = manifest();
  m.pages[0].bubbles[0] = bubble({ shape: "polygon", points: [[0, 0], [10, 0], [5, 9]], x: 0, y: 0, w: 99, h: 9 });
  m.requires = ["ruby", "hologram", "polygon"];
  broken.push(m);
}
{
  const m = manifest({ specVersion: "2.0", styles: [] });
  m.series.id = "has space";
  m.series.readingDirection = "ttb";
  m.series.coverPath = "../cover.webp";
  m.chapter.releaseDate = "December";
  m.chapter.availableLanguages = ["en", "EN", "e_n", "pt-BR"];
  m.chapter.defaultLanguage = "fr";
  m.chapter.sourceLanguage = "japanese!";
  m.chapter.spreadStart = "together";
  m.chapter.coverPath = "covers/c.webp";
  m.fonts = [
    { id: "a", name: "A", role: "dialogue", langCodes: [], filePath: "fonts/a.woff2", format: "woff2" },
    { id: "a", name: "A2", role: "dialogue", langCodes: [], filePath: "fonts/a2.woff", format: "woff" },
    { id: "", name: "", role: "general", langCodes: [], filePath: "/abs", format: "ttf" },
  ];
  m.pages[0].index = 7;
  m.pages[0].width = 0;
  m.pages[0].bubbles = [
    bubble({ fontSize: 0, fillColor: "white", textColor: "#FFF", stroke: { color: "#000000", width: 2 }, fontId: "nope", fontIds: { ja: "a", en: "zzz" } }),
    bubble({ id: "b2", order: 2, maskMode: "patch", textBox: { x: 0, y: 0, w: -1, h: 5 }, translations: { "en!": "x", fr: "Bonjour", de: "  ", en: "a\r\nb" }, sourceText: "x\ry", rotation: 5, writingMode: "vertical", textColor: "#000000" }),
    bubble({ id: "b3", order: 3, patchPath: "patches/a b.png", stroke: { color: "nope", width: 1 } }),
    bubble({ id: "b4", order: 4, x: -2, y: 0, w: 10, h: 10, translations: { en: "**hi** {a|b}" } }),
  ];
  m.credits = [{ role: "translator", name: "" }, { role: "wizard", name: "W" }];
  m.requires = ["stroke"];
  broken.push(m);
}
{
  const m = manifest();
  m.pages = [];
  broken.push(m);
}
{
  const m = manifest();
  m.pages[0].bubbles[0] = bubble({ shape: "polygon", points: [[0, 0], [10, 0]], x: 0, y: 0, w: 10, h: 0 });
  m.pages[0].bubbles.push(bubble({ id: "b2", order: 2, shape: "polygon", points: [[10, 10], [20.4, 10], [15, 19.6]], x: 10, y: 10, w: 10, h: 10, textBox: { x: 12, y: 12, w: 5, h: 5 } }));
  m.chapter.availableLanguages = [];
  broken.push(m);
}
const validation = broken.map((m) => ({ manifest: m, issues: validateManifest(m), features: requiredFeatures(m) }));
const normalized = (() => {
  const m = manifest();
  m.pages[0].bubbles[0] = bubble({ shape: "star", maskMode: "glow", writingMode: "diagonal", role: "yell", align: "justify", futureThing: { nested: [1, 2] } });
  m.pages[0].bubbles.push(bubble({ id: "p", order: 2, shape: "polygon", points: [[0, 0], [1, 1]] }));
  return { manifest: m, normalized: normalizeManifest(m) };
})();

// ---------------------------------------------------------------------------
// Reading archives
// ---------------------------------------------------------------------------

const zipOf = (m, extra = files(), raw = false) =>
  writeZip([{ name: "manifest.json", data: raw ? enc.encode(m) : enc.encode(JSON.stringify(m)) }, ...Object.entries(extra).map(([name, data]) => ({ name, data }))]);

function patchCentral(bytes, name, fn) {
  const out = bytes.slice();
  const view = new DataView(out.buffer);
  for (let i = out.length - 22; i > 0; i--) {
    if (view.getUint32(i, true) === 0x02014b50 && new TextDecoder().decode(out.subarray(i + 46, i + 46 + name.length)) === name) {
      fn(view, i, out);
      return out;
    }
  }
  throw new Error("not found " + name);
}
function patchLocal(bytes, name, fn) {
  const out = bytes.slice();
  const view = new DataView(out.buffer);
  for (let i = 0; i < out.length - 30; i++) {
    if (view.getUint32(i, true) === 0x04034b50 && new TextDecoder().decode(out.subarray(i + 30, i + 30 + name.length)) === name) {
      fn(view, i, out);
      return out;
    }
  }
  throw new Error("not found " + name);
}

// A STORE zip written by hand: mimetype not first, with an extra field, and a directory entry.
function handZip(entries) {
  const parts = [];
  const central = [];
  let offset = 0;
  for (const e of entries) {
    const name = enc.encode(e.name);
    const extra = e.extra ?? new Uint8Array();
    const local = new Uint8Array(30 + name.length + extra.length);
    const v = new DataView(local.buffer);
    v.setUint32(0, 0x04034b50, true);
    v.setUint16(4, 10, true);
    v.setUint16(6, e.flags ?? 0, true);
    v.setUint16(8, e.method ?? 0, true);
    v.setUint32(14, crc32(e.data), true);
    v.setUint32(18, e.data.length, true);
    v.setUint32(22, e.data.length, true);
    v.setUint16(26, name.length, true);
    v.setUint16(28, extra.length, true);
    local.set(name, 30);
    local.set(extra, 30 + name.length);
    const cen = new Uint8Array(46 + name.length);
    const c = new DataView(cen.buffer);
    c.setUint32(0, 0x02014b50, true);
    c.setUint8(4, 20);
    c.setUint8(5, e.host ?? 0);
    c.setUint16(6, 10, true);
    c.setUint16(8, e.flags ?? 0, true);
    c.setUint16(10, e.method ?? 0, true);
    c.setUint32(16, crc32(e.data), true);
    c.setUint32(20, e.data.length, true);
    c.setUint32(24, e.data.length, true);
    c.setUint16(28, name.length, true);
    c.setUint32(38, e.attrs ?? 0, true);
    c.setUint32(42, offset, true);
    cen.set(name, 46);
    parts.push(local, e.data);
    central.push(cen);
    offset += local.length + e.data.length;
  }
  const cdSize = central.reduce((s, c) => s + c.length, 0);
  const eocd = new Uint8Array(22 + 5);
  const v = new DataView(eocd.buffer);
  v.setUint32(0, 0x06054b50, true);
  v.setUint16(8, entries.length, true);
  v.setUint16(10, entries.length, true);
  v.setUint32(12, cdSize, true);
  v.setUint32(16, offset, true);
  v.setUint16(20, 5, true);
  eocd.set(enc.encode("hello"), 22);
  return concat([...parts, ...central, eocd]);
}

const archives = [];
const archive = (name, bytes) => {
  let result;
  try {
    const f = readOmcSync(bytes);
    result = {
      warnings: f.warnings,
      manifest: f.manifest,
      entries: f.entries,
      images: Object.fromEntries([...f.images].map(([k, v]) => [k, v])),
    };
  } catch (e) {
    if (!(e instanceof OmcError)) throw e;
    result = { error: e.code, message: e.message };
  }
  archives.push({ name, bytes: b64(bytes), result });
};

archive("valid", writeOmc(manifest(), files()).bytes);
{
  const m = manifest();
  m.pages[0].bubbles.push(bubble({ id: "b2" }));
  archive("order warning", writeOmc(m, files()).bytes);
}
archive("not zip", enc.encode("this is not a zip archive at all, sorry"));
archive("too small", enc.encode("PK"));
archive("compressed", patchCentral(writeOmc(manifest(), files()).bytes, "manifest.json", (v, i) => v.setUint16(i + 10, 8, true)));
archive("size mismatch", patchCentral(writeOmc(manifest(), files()).bytes, "manifest.json", (v, i) => v.setUint32(i + 20, 3, true)));
archive("encrypted central", patchCentral(writeOmc(manifest(), files()).bytes, "manifest.json", (v, i) => v.setUint16(i + 8, 1, true)));
archive("encrypted local", patchLocal(writeOmc(manifest(), files()).bytes, "manifest.json", (v, i) => v.setUint16(i + 6, 1, true)));
archive("data descriptor", patchLocal(writeOmc(manifest(), files()).bytes, "manifest.json", (v, i) => v.setUint16(i + 6, 8, true)));
archive("local method", patchLocal(writeOmc(manifest(), files()).bytes, "manifest.json", (v, i) => v.setUint16(i + 8, 8, true)));
archive("symlink", patchCentral(writeOmc(manifest(), files()).bytes, "pages/002.png", (v, i) => {
  v.setUint8(i + 5, 3);
  v.setUint32(i + 38, (0o120777 << 16) >>> 0, true);
}));
archive("symlink not unix", patchCentral(writeOmc(manifest(), files()).bytes, "pages/002.png", (v, i) => v.setUint32(i + 38, (0o120777 << 16) >>> 0, true)));
archive("local name differs", patchLocal(writeOmc(manifest(), files()).bytes, "pages/002.png", (v, i, out) => (out[i + 30 + 9] = "3".charCodeAt(0))));
archive("bad name", patchCentral(writeOmc(manifest(), files()).bytes, "pages/002.png", (v, i, out) => (out[i + 46 + 5] = "\\".charCodeAt(0))));
archive("dot segment", patchCentral(writeOmc(manifest(), files()).bytes, "pages/002.png", (v, i, out) => out.set(enc.encode("pages/../.png"), i + 46)));
archive("duplicate name", patchCentral(writeOmc(manifest(), files()).bytes, "pages/002.png", (v, i, out) => out.set(enc.encode("PAGES/001.PNG"), i + 46)));
{
  const bytes = writeOmc(manifest(), files()).bytes.slice();
  const v = new DataView(bytes.buffer);
  v.setUint16(bytes.length - 22 + 10, 0xffff, true);
  archive("zip64", bytes);
  const b2 = writeOmc(manifest(), files()).bytes.slice();
  new DataView(b2.buffer).setUint16(b2.length - 22 + 10, 10001, true);
  archive("too many entries", b2);
  const b3 = writeOmc(manifest(), files()).bytes.slice();
  new DataView(b3.buffer).setUint32(b3.length - 22 + 16, b3.length - 30, true);
  archive("bad central offset", b3);
}
archive("truncated", writeOmc(manifest(), files()).bytes.slice(0, 300));
{
  const good = writeOmc(manifest(), files()).bytes;
  archive("mimetype wrong", (() => {
    const b = good.slice();
    b.set(enc.encode("application/zip"), 38);
    return b;
  })());
}
archive("no mimetype", handZip([{ name: "manifest.json", data: enc.encode(JSON.stringify(manifest())) }, ...Object.entries(files()).map(([name, data]) => ({ name, data }))]));
archive(
  "mimetype late with extra",
  handZip([
    { name: "manifest.json", data: enc.encode(JSON.stringify(manifest())) },
    { name: "pages/", data: new Uint8Array() },
    { name: "mimetype", data: enc.encode(OMC_MIMETYPE), extra: new Uint8Array([0xfe, 0xca, 0, 0]) },
    ...Object.entries(files()).map(([name, data]) => ({ name, data })),
  ]),
);
archive("manifest missing", writeZip(Object.entries(files()).map(([name, data]) => ({ name, data }))));
archive("manifest bad json", zipOf("{ not json", files(), true));
archive("manifest bom", zipOf("﻿" + JSON.stringify(manifest()), files(), true));
archive("manifest duplicate key", zipOf(JSON.stringify(manifest()).replace('"title":"Lanterns of the Night Ward"', '"title":"First","title":"Lanterns of the Night Ward"'), files(), true));
archive("manifest escaped duplicate", zipOf(JSON.stringify(manifest()).replace('"author":""', '"author":"","\\u0061uthor":"x"'), files(), true));
{
  let deep = "0";
  for (let i = 0; i < 64; i++) deep = `[${deep}]`;
  archive("depth 65", zipOf(JSON.stringify(manifest()).replace('"fonts":[]', `"fonts":[],"deep":${deep}`), files(), true));
  let ok = "0";
  for (let i = 0; i < 62; i++) ok = `[${ok}]`;
  archive("depth 64", zipOf(JSON.stringify(manifest()).replace('"fonts":[]', `"fonts":[],"deep":${ok}`), files(), true));
  archive("depth strings", zipOf(JSON.stringify(manifest()).replace('"fonts":[]', `"fonts":[],"deep":"${"[".repeat(100)}\\"${"{".repeat(100)}"`), files(), true));
}
archive("manifest incomplete", zipOf({ specVersion: "1.0.0", series: {}, chapter: {} }));
archive("manifest array", zipOf([1, 2, 3]));
archive("manifest null", zipOf("null", files(), true));
archive("version 2", zipOf(manifest({ specVersion: "2.0.0" })));
archive("version missing", zipOf(manifest({ specVersion: undefined })));
archive("version numeric", zipOf(manifest({ specVersion: 1.2 })));
archive("version weird", zipOf(manifest({ specVersion: " 1 .0" })));
archive("missing image", zipOf(manifest(), { "pages/001.png": png(600, 850) }));
archive("invalid image path", zipOf(manifest({ pages: [{ ...manifest().pages[0], imagePath: "pages/../001.png" }] })));
archive("not an image", zipOf(manifest(), { "pages/001.png": enc.encode("GIF89a........"), "pages/002.png": png(600, 850) }));
archive("image too big", zipOf(manifest(), { "pages/001.png": png(20000, 100), "pages/002.png": png(600, 850) }));
archive("image too many pixels", zipOf(manifest(), { "pages/001.png": png(16000, 16000), "pages/002.png": png(600, 850) }));
archive("animated", zipOf(manifest(), { "pages/001.png": png(600, 850, { animated: true }), "pages/002.png": png(600, 850) }));
archive("aspect", zipOf(manifest(), { "pages/001.png": png(600, 900), "pages/002.png": png(1200, 1700) }));
archive("jpeg and webp", zipOf(manifest(), { "pages/001.png": jpeg(600, 850), "pages/002.png": webp("VP8 ", 600, 850) }));
archive("webp lossless", zipOf(manifest(), { "pages/001.png": webp("VP8L", 600, 850), "pages/002.png": webp("VP8X", 600, 850, true) }));
archive("same image twice", zipOf(manifest({ pages: [manifest().pages[0], { ...manifest().pages[1], imagePath: "pages/001.png" }] })));
{
  const m = manifest();
  m.series.coverPath = "covers/series_cover.webp";
  m.chapter.coverPath = "covers/chapter.png";
  m.fonts = [
    { id: "ace", name: "Ace", role: "dialogue", langCodes: [], filePath: "fonts/ace.woff2", format: "woff2" },
    { id: "bad", name: "Bad", role: "dialogue", langCodes: [], filePath: "fonts/bad.ttf", format: "ttf" },
    { id: "ok", name: "Ok", role: "general", langCodes: [], filePath: "fonts/ok.otf", format: "otf" },
    { id: "tt", name: "TT", role: "general", filePath: "fonts/tt.ttf", format: "ttf" },
  ];
  m.pages[0].bubbles[0] = bubble({ maskMode: "patch", patchPath: "patches/001_001.png" });
  m.pages[0].bubbles.push(bubble({ id: "b2", order: 2, patchPath: "patches/001_002.png" }));
  m.pages[0].bubbles.push(bubble({ id: "b3", order: 3, maskMode: "patch", patchPath: "patches/001_003.png" }));
  archive(
    "assets",
    zipOf(m, {
      ...files(),
      "covers/chapter.png": png(100, 140, { animated: true }),
      "fonts/bad.ttf": enc.encode("OTTO...."),
      "fonts/ok.otf": enc.encode("OTTO...."),
      "fonts/tt.ttf": new Uint8Array([0, 1, 0, 0, 9]),
      "patches/001_002.png": png(10, 10),
      "patches/001_003.png": png(10, 10),
    }),
  );
  archive("bad patch", zipOf(m, { ...files(), "covers/chapter.png": png(100, 140), "patches/001_001.png": enc.encode("nope") }));
}
{
  const m = manifest();
  m.pages = Array.from({ length: 2001 }, (_, i) => ({ index: i + 1, imagePath: "pages/001.png", width: 600, height: 850, isSpread: false, grayscale: false, bubbles: [] }));
  archive("too many pages", zipOf(m));
  const m2 = manifest();
  m2.pages[1].bubbles = Array.from({ length: 1001 }, (_, i) => ({ id: `x${i}` }));
  archive("too many bubbles", zipOf(m2));
}
{
  const m = manifest();
  m.pages[0].bubbles[0] = bubble({ shape: "star", maskMode: "glow", writingMode: "diagonal", futureThing: 1 });
  m.requires = ["teleport"];
  m.styles = [{ id: "s", name: "S", role: "shout", fontId: null, fontSize: 40, align: "center", fillColor: "#FFFFFF", extra: true }];
  m.rights = { artwork: { holder: "Me", license: null }, translations: { en: { holder: "Us", license: "CC-BY-4.0" } } };
  m.credits = [{ role: "dancer", name: "D", language: null }];
  m.chapter.spreadStart = "paired";
  m.extraTop = { a: [true, false, null, 1.5e300, -0.000001, "\u0001 "] };
  archive("forward compatible", zipOf(m));
}
archive("odd values", zipOf(JSON.stringify(manifest()).replace('"number":1', '"number":"1"').replace('"fontSize":20', '"fontSize":"20"').replace('"x":100', '"x":null'), files(), true));
{
  const big = new Uint8Array(70000);
  big.set(enc.encode("x"), 0);
  // A ZIP comment longer than 64 KiB after the EOCD hides it from readers.
  const b = writeOmc(manifest(), files()).bytes;
  archive("long trailing data", concat([b, big]));
}

// ---------------------------------------------------------------------------
// Writing
// ---------------------------------------------------------------------------

const zipWrite = (() => {
  const entries = [
    { name: "manifest.json", data: enc.encode('{"a":1}') },
    { name: "pages/001.png", data: png(3, 4) },
    { name: "fonts/x.ttf", data: new Uint8Array([0, 1, 0, 0]) },
    { name: "empty", data: new Uint8Array() },
  ];
  return { entries: entries.map((e) => ({ name: e.name, data: b64(e.data) })), bytes: b64(writeZip(entries)) };
})();

const writes = [];
const write = (name, m, f, opts) => {
  try {
    const r = writeOmc(m, f, opts);
    const file = readOmcSync(r.bytes);
    writes.push({ name, manifest: m, files: Object.fromEntries(Object.entries(f).map(([k, v]) => [k, b64(v)])), options: opts ?? {}, issues: r.issues, entries: file.entries.map((e) => e.name), written: file.manifest, warnings: file.warnings });
  } catch (e) {
    if (!(e instanceof OmcError)) throw e;
    writes.push({ name, manifest: m, files: Object.fromEntries(Object.entries(f).map(([k, v]) => [k, b64(v)])), options: opts ?? {}, error: e.code, message: e.message });
  }
};
write("plain", manifest(), files());
{
  const m = manifest();
  m.pages[0].bubbles[0].translations.en = "**Senpai!**";
  m.pages[0].bubbles[0].stroke = { color: "#FFFFFF", width: 3 };
  m.requires = ["polygon"];
  write("requires", m, files());
  write("requires kept", m, files(), { autoRequires: false, force: true });
}
write("missing file", manifest(), { "pages/001.png": png(600, 850) });
{
  const m = manifest();
  m.chapter.defaultLanguage = "fr";
  write("invalid", m, files());
  write("invalid forced", m, files(), { force: true });
}
{
  const m = manifest();
  m.fonts = [{ id: "ace", name: "Ace", role: "dialogue", langCodes: [], filePath: "fonts/ace.woff2", format: "woff2" }];
  write("bad font", m, { ...files(), "fonts/ace.woff2": new Uint8Array([1, 2, 3, 4]) });
  write("bad font forced", m, { ...files(), "fonts/ace.woff2": new Uint8Array([1, 2, 3, 4]) }, { force: true });
  write("extra files", m, { "zzz/extra.bin": new Uint8Array([7]), ...files(), "fonts/ace.woff2": enc.encode("wOF2xxxx"), "mimetype": enc.encode("x"), "manifest.json": enc.encode("{}") });
}
write("animated page", manifest(), { "pages/001.png": png(600, 850, { animated: true }), "pages/002.png": png(600, 850) });
write("huge page", manifest(), { "pages/001.png": png(17000, 850), "pages/002.png": png(600, 850) });
write("not image", manifest(), { "pages/001.png": enc.encode("nope"), "pages/002.png": png(600, 850) });
write("empty spec version", manifest({ specVersion: "" }), files());

// ---------------------------------------------------------------------------
// Misc
// ---------------------------------------------------------------------------

const names = ["mimetype", "pages/001.webp", "a/b/c", "", "/a", "a/", "a//b", "./a", "a/..", "...", "a b", "é", "x".repeat(255), "x".repeat(256), "A-Z_a.z-09"].map((n) => ({ name: n, valid: isValidEntryName(n) }));
const tones = Array.from({ length: 52 }, (_, i) => i * 5).map((y) => ({ y, tone: einkTone(y) }));
tones.push({ y: 23.9, tone: einkTone(23.9) }, { y: 235.5, tone: einkTone(235.5) }, { y: 100.25, tone: einkTone(100.25) });
const crcs = ["", "a", "abc", "The quick brown fox jumps over the lazy dog", OMC_MIMETYPE].map((s) => ({ input: s, crc: crc32(enc.encode(s)) }));
const magics = [
  ["woff2", enc.encode("wOF2abcd")],
  ["woff2", enc.encode("wOFFabcd")],
  ["ttf", new Uint8Array([0, 1, 0, 0])],
  ["ttf", enc.encode("true")],
  ["ttf", enc.encode("OTTO")],
  ["otf", enc.encode("OTTO")],
  ["otf", new Uint8Array([0, 1])],
  ["woff", enc.encode("wOFF")],
].map(([f, d]) => ({ format: f, data: b64(d), matches: fontMagicMatches(f, d) }));
const images = [
  png(600, 850),
  png(1, 1, { animated: true }),
  jpeg(1234, 567),
  webp("VP8 ", 300, 200),
  webp("VP8L", 16384, 1),
  webp("VP8X", 70000, 3, true),
  webp("ABCD", 1, 1),
  enc.encode("RIFF....WEBP"),
  new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0]),
  new Uint8Array([0xff, 0xd8, 0xff]),
  new Uint8Array([0xff, 0xd8, 0xff, 0xe1, 0x00, 0x04, 0, 0, 0xff, 0xc0, 0, 0x11, 8, 0, 10, 0, 20, 3, 0, 0, 0, 0, 0, 0, 0]),
  enc.encode("GIF89a"),
].map((d) => ({ data: b64(d), info: imageInfo(d) }));
const lv = (() => {
  const m = manifest();
  const n = manifest();
  n.pages[0].bubbles[0].sourceText = "  ";
  return [hasLearnerView(m), hasLearnerView(n)];
})();

console.log(
  JSON.stringify(
    {
      layout,
      geometry,
      hits: { bubbles: hitBubbles, points: hitPoints },
      colors,
      rich,
      readings,
      aligns,
      levels,
      grades,
      hiragana,
      lettering,
      fontRes,
      spreads,
      chapterKeys,
      credits,
      validation,
      normalized,
      archives,
      zipWrite,
      writes,
      names,
      tones,
      crcs,
      magics,
      images,
      learnerView: lv,
    },
    null,
    1,
  ),
);
