#!/usr/bin/env node
// Writes SiddurTests/Fixtures/parsha-schedule.json: the reading for every Shabbat of
// Hebrew years 5750–5870 in both the Diaspora and Israel schedules, as computed by
// Hebcal. The app has its own scheduler (ParshaCalendar.swift); this file only lets
// the unit tests compare the two across every kind of year (keviyah).
//
// Format: { "diaspora": "yyyymmdd:code,...", "israel": "..." } where code is a 0-based
// parsha number, "a+b" for a doubled reading, or "H" when a festival displaces it.
// Usage: cd Tools && npm install && node make-parsha-fixtures.mjs
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { HDate, getSedra } from "@hebcal/core";

const __dirname = path.dirname(fileURLToPath(import.meta.url));

const FIRST = 5750;
const LAST = 5870;

function schedule(il) {
  const out = [];
  for (let y = FIRST; y <= LAST; y++) {
    const sedra = getSedra(y, il);
    const first = sedra.getFirstSaturday();
    const next = new HDate(1, 7 /* Tishrei */, y + 1).abs();
    for (let abs = first; abs < next; abs += 7) {
      const r = sedra.lookup(abs);
      const d = new HDate(abs).greg();
      const ymd = d.getFullYear() * 10000 + (d.getMonth() + 1) * 100 + d.getDate();
      const code = r.chag ? "H" : Array.isArray(r.num) ? r.num.map((n) => n - 1).join("+") : String(r.num - 1);
      out.push(`${ymd}:${code}`);
    }
  }
  return out.join(",");
}

const outPath = path.join(__dirname, "..", "SiddurTests", "Fixtures", "parsha-schedule.json");
fs.mkdirSync(path.dirname(outPath), { recursive: true });
fs.writeFileSync(outPath, JSON.stringify({ first: FIRST, last: LAST, diaspora: schedule(false), israel: schedule(true) }));
console.log(`wrote ${outPath} (${(fs.statSync(outPath).size / 1e3).toFixed(0)} kB)`);
