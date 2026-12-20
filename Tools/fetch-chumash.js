#!/usr/bin/env node
// Downloads the Five Books of Moses from Sefaria — Mikra with nikud and ta'amim,
// Targum Onkelos, Rashi (Hebrew and English) and an English translation — and
// writes the offline Chumash bundle:
//
//   Siddur/Resources/Chumash/chumash-index.json   books, verse counts, 54 parshiyot with aliyot and maftir
//   Siddur/Resources/Chumash/<book>.chumash       raw-DEFLATE JSON, one per book, decoded on demand
//
// Book shape (mirrors ChumashBook in Swift):
//   { "book": "Genesis", "chapters": [ [ [mikra, onkelos, english, [rashiHe...], [rashiEn...]], ...verses ], ...chapters ] }
//
// Aliyot and maftir come from @hebcal/leyning (BSD-2-Clause); parsha names from Sefaria.
// Usage: cd Tools && npm install && node fetch-chumash.js [Genesis ...]
const fs = require("fs");
const path = require("path");
const zlib = require("zlib");
const { getLeyningForParsha } = require("@hebcal/leyning");

const outDir = path.join(__dirname, "..", "Siddur", "Resources", "Chumash");
const BOOKS = [
  { id: "genesis", title: "Genesis", heTitle: "בראשית" },
  { id: "exodus", title: "Exodus", heTitle: "שמות" },
  { id: "leviticus", title: "Leviticus", heTitle: "ויקרא" },
  { id: "numbers", title: "Numbers", heTitle: "במדבר" },
  { id: "deuteronomy", title: "Deuteronomy", heTitle: "דברים" },
];
const wanted = process.argv.slice(2);

const SOURCES = {
  mikra: { language: "hebrew", versionTitle: "Miqra according to the Masorah", license: "CC-BY-SA" },
  english: { language: "english", versionTitle: "Metsudah Chumash, Metsudah Publications, 2009", license: "CC-BY" },
  onkelos: { language: "hebrew", versionTitle: "Sifsei Chachomim Chumash, Metsudah Publications, 2009", license: "CC-BY-NC" },
  rashiHebrew: { language: "hebrew", versionTitle: "Rashi Chumash, Metsudah Publications, 2009", license: "CC-BY" },
  rashiEnglish: { language: "english", versionTitle: "Rashi Chumash, Metsudah Publications, 2009", license: "CC-BY" },
};

// Hebcal's transliterations, in Torah order; Sefaria's alt structure supplies the display names.
const HEBCAL_PARSHIYOT = [
  "Bereshit", "Noach", "Lech-Lecha", "Vayera", "Chayei Sara", "Toldot", "Vayetzei", "Vayishlach", "Vayeshev", "Miketz",
  "Vayigash", "Vayechi", "Shemot", "Vaera", "Bo", "Beshalach", "Yitro", "Mishpatim", "Terumah", "Tetzaveh", "Ki Tisa",
  "Vayakhel", "Pekudei", "Vayikra", "Tzav", "Shmini", "Tazria", "Metzora", "Achrei Mot", "Kedoshim", "Emor", "Behar",
  "Bechukotai", "Bamidbar", "Nasso", "Beha'alotcha", "Sh'lach", "Korach", "Chukat", "Balak", "Pinchas", "Matot", "Masei",
  "Devarim", "Vaetchanan", "Eikev", "Re'eh", "Shoftim", "Ki Teitzei", "Ki Tavo", "Nitzavim", "Vayeilech", "Ha'azinu",
  "Vezot Haberakhah",
];

async function getJSON(url, attempt = 1) {
  try {
    const res = await fetch(url, { headers: { Accept: "application/json" } });
    if (!res.ok) throw new Error("HTTP " + res.status);
    const json = await res.json();
    if (json.error) throw new Error(json.error);
    return json;
  } catch (err) {
    if (attempt < 4) {
      await new Promise((r) => setTimeout(r, 1500 * attempt));
      return getJSON(url, attempt + 1);
    }
    throw err;
  }
}

/** One v3 request per (ref, version); returns the jagged text of that version. */
async function fetchVersion(ref, source) {
  const url = new URL("https://www.sefaria.org/api/v3/texts/" + encodeURIComponent(ref));
  url.searchParams.append("version", `${source.language}|${source.versionTitle}`);
  url.searchParams.set("return_format", "default");
  const json = await getJSON(url);
  const version = (json.versions || []).find((v) => v.versionTitle === source.versionTitle);
  if (!version) throw new Error(`${ref}: version "${source.versionTitle}" missing`);
  return version.text;
}

// MARK: - Cleaning

/** Removes `<tag class="...footnote...">…</tag>` including nested tags of the same name. */
function dropFootnotes(html) {
  let out = html;
  for (;;) {
    const m = /<(sup|i|span)\b[^>]*class="[^"]*footnote[^"]*"[^>]*>/i.exec(out);
    if (!m) return out;
    const tag = m[1].toLowerCase();
    let depth = 0;
    const re = new RegExp(`<(/?)${tag}\\b[^>]*>`, "gi");
    re.lastIndex = m.index;
    let end = out.length;
    let t;
    while ((t = re.exec(out))) {
      depth += t[1] ? -1 : 1;
      if (depth === 0) { end = re.lastIndex; break; }
    }
    out = out.slice(0, m.index) + out.slice(end);
  }
}

function tidy(html) {
  return html
    .replace(/&nbsp;/g, " ")
    .replace(/&thinsp;/g, " ")
    .replace(/<br\s*\/?>/gi, " ")
    .replace(/\s+/g, " ")
    .trim();
}

/** Miqra according to the Masorah, set as in a printed Chumash. */
function cleanMikra(html) {
  let s = dropFootnotes(html);
  // Ketiv in small gray parentheses, then the qere as read, without its brackets.
  s = s.replace(/<span class="mam-kq-k">\(([^)]*)\)<\/span>/g, "<small>($1)</small>");
  s = s.replace(/<span class="mam-kq-q">\[([^\]]*)\]<\/span>/g, "$1");
  // Paseq as a plain vertical bar between words.
  s = s.replace(/(&thinsp;)?<(small|b)>׀<\/\2>(&thinsp;)?/g, " ׀ ");
  // Open and closed section breaks: a small פ or ס, as printed.
  s = s.replace(/<span class="mam-spi-pe">\{פ\}<\/span>/g, " <small>{פ}</small>");
  s = s.replace(/<span class="mam-spi-samekh">\{ס\}<\/span>/g, " <small>{ס}</small>");
  // Remaining classless/presentational spans carry no meaning for the app.
  s = s.replace(/<\/?span\b[^>]*>/g, "");
  return tidy(s);
}

function cleanOnkelos(html) {
  // Metsudah bolds where Onkelos departs from the literal; a printed Chumash sets Targum plain.
  return tidy(dropFootnotes(html).replace(/<\/?(b|strong|span)\b[^>]*>/g, ""));
}

function cleanTranslation(html) {
  return tidy(dropFootnotes(html)
    // Empty anchors where a supercommentary (Siftei Chakhamim) attaches.
    .replace(/<i\b[^>]*data-commentator[^>]*>\s*<\/i>/g, "")
    .replace(/<\/?span\b[^>]*>/g, ""));
}

const asArray = (x) => (Array.isArray(x) ? x : x == null ? [] : [x]);

// MARK: - Books

async function buildBook(book) {
  const [mikra, english, onkelos, rashiHe, rashiEn] = await Promise.all([
    fetchVersion(book.title, SOURCES.mikra),
    fetchVersion(book.title, SOURCES.english),
    fetchVersion("Onkelos " + book.title, SOURCES.onkelos),
    fetchVersion("Rashi on " + book.title, SOURCES.rashiHebrew),
    fetchVersion("Rashi on " + book.title, SOURCES.rashiEnglish),
  ]);
  const chapters = mikra.map((verses, c) =>
    verses.map((m, v) => {
      const at = (arr) => asArray(asArray(arr[c])[v]);
      const one = (arr) => (asArray(arr[c])[v] || "");
      const he = at(rashiHe).map(cleanTranslation).filter(Boolean);
      const en = at(rashiEn).map(cleanTranslation).filter(Boolean);
      return [cleanMikra(m || ""), cleanOnkelos(one(onkelos)), cleanTranslation(one(english)), he, en];
    })
  );
  const missing = { mikra: 0, onkelos: 0, english: 0 };
  chapters.flat().forEach(([m, o, e]) => { if (!m) missing.mikra++; if (!o) missing.onkelos++; if (!e) missing.english++; });
  return { chapters, missing };
}

async function buildParshiyot() {
  const parshiyot = [];
  for (const [bookIndex, book] of BOOKS.entries()) {
    const index = await getJSON("https://www.sefaria.org/api/index/" + encodeURIComponent(book.title));
    for (const node of index.alts.Parasha.nodes) {
      const n = parshiyot.length;
      const leyning = getLeyningForParsha(HEBCAL_PARSHIYOT[n]);
      const span = (a) => {
        const [bc, bv] = a.b.split(":").map(Number);
        const [ec, ev] = a.e.split(":").map(Number);
        if (a.k !== book.title) throw new Error(`${HEBCAL_PARSHIYOT[n]} aliyah outside ${book.title}`);
        return [bc, bv, ec, ev];
      };
      const k = leyning.fullkriyah;
      parshiyot.push({
        id: node.sharedTitle.toLowerCase().replace(/[^a-z]+/g, "-").replace(/^-|-$/g, ""),
        title: node.sharedTitle,
        heTitle: node.heTitle,
        book: bookIndex,
        aliyot: ["1", "2", "3", "4", "5", "6", "7"].map((key) => span(k[key])),
        maftir: k.M ? span(k.M) : null,
      });
    }
  }
  if (parshiyot.length !== 54) throw new Error(`expected 54 parshiyot, got ${parshiyot.length}`);
  return parshiyot;
}

(async () => {
  fs.mkdirSync(outDir, { recursive: true });
  const books = BOOKS.filter((b) => !wanted.length || wanted.includes(b.title));
  const indexPath = path.join(outDir, "chumash-index.json");
  const existing = fs.existsSync(indexPath) ? JSON.parse(fs.readFileSync(indexPath, "utf8")) : null;
  const verseCounts = Object.fromEntries((existing?.books || []).map((b) => [b.id, b.verses]));
  let total = 0;
  for (const book of books) {
    const { chapters, missing } = await buildBook(book);
    verseCounts[book.id] = chapters.map((c) => c.length);
    const json = JSON.stringify({ book: book.title, chapters });
    const packed = zlib.deflateRawSync(Buffer.from(json, "utf8"), { level: 9 });
    fs.writeFileSync(path.join(outDir, book.id + ".chumash"), packed);
    total += packed.length;
    const verses = chapters.reduce((a, c) => a + c.length, 0);
    const comments = chapters.flat().reduce((a, v) => a + v[3].length, 0);
    console.log(`${book.title}: ${chapters.length} chapters, ${verses} verses, ${comments} Rashi comments, ` +
      `${(json.length / 1e6).toFixed(2)} MB JSON → ${(packed.length / 1e6).toFixed(2)} MB deflated` +
      (missing.mikra + missing.onkelos + missing.english ? `, missing ${JSON.stringify(missing)}` : ""));
  }
  const index = {
    sources: Object.fromEntries(Object.entries(SOURCES).map(([k, s]) => [k, { versionTitle: s.versionTitle, license: s.license }])),
    books: BOOKS.map((b) => ({ ...b, verses: verseCounts[b.id] || [] })),
    parshiyot: await buildParshiyot(),
  };
  fs.writeFileSync(indexPath, JSON.stringify(index));
  console.log(`index: ${index.parshiyot.length} parshiyot; books written ${(total / 1e6).toFixed(2)} MB`);
})().catch((e) => { console.error(e); process.exit(1); });
