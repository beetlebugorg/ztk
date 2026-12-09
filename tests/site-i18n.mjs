// SPDX-License-Identifier: BSD-2-Clause
// Checks the language of the examples of the docs site
// (docs/site/i18n.js and docs/site/i18n/*.json), in Node.js:
//
// 1. A code of navigator.language picks its catalog: the language, the
//    script or region of Chinese, or none.
// 2. localize puts the translation in the place of each string of the
//    code, as a word that Tcl reads back, and keeps a string with no
//    translation and the variables of a key.
// 3. Each catalog of the menu exists and has the same keys, each value
//    keeps the variables of its key, and each example of the docs keeps
//    its braces and quotes with each catalog.
//
// Use: node tests/site-i18n.mjs
// Exit status: 0 pass, 1 fail.
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { catalogOf, localize, languages } from "../docs/site/i18n.js";

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), "..");
let ok = true;
const expect = (what, good, got) => {
  if (!good) console.log(`FAIL: ${what}: ${JSON.stringify(got)}`);
  ok &&= good;
};

// 1. The catalog of a code.
for (const [code, want] of [["es-MX", "es"], ["fr", "fr"], ["zh-TW", "zh-Hant"], ["zh-Hant-HK", "zh-Hant"], ["zh-CN", "zh-Hans"], ["zh", "zh-Hans"], ["pt-BR", "pt"], ["en-GB", "en"], ["xx", null], ["", null]]) {
  expect(`the catalog of ${code}`, catalogOf(code) === want, catalogOf(code));
}

// 2. localize.
const words = { Open: "Abrir", "Save as": "Guardar como", Name: "Nom {x}", "Hello, $name!": "¡Hola, $name!", Quote: 'a "b" [c]', Title: "Título" };
const cases = [
  ["button .b -text Open", "button .b -text Abrir"],
  ["button .b -text {Save as}", "button .b -text {Save as}".replace("Save as", "Guardar como")],
  ['button .b -text "Save as"', 'button .b -text "Guardar como"'],
  ["label .l -text Open -command {set x Open}", "label .l -text Abrir -command {set x Abrir}"],
  ["label .l -text Name", 'label .l -text "Nom {x}"'],
  ['set msg "Hello, $name!"', 'set msg "¡Hola, $name!"'],
  ["button .q -text Quote", 'button .q -text {a "b" [c]}'],
  ['button .q -text "Quote"', 'button .q -text "a \\"b\\" \\[c\\]"'],
  ["wm title . Title", "wm title . Título"],
  ["button .c -text Close", "button .c -text Close"],
  ['label .x -text "Open [clock]"', 'label .x -text "Open [clock]"'],
];
for (const [code, want] of cases) expect(`localize ${code}`, localize(code, words) === want, localize(code, words));
expect("no catalog keeps the code", localize("button .b -text Open", null) === "button .b -text Open", "");

// 3. The catalogs.
const dir = path.join(root, "docs/site/i18n");
const files = fs.readdirSync(dir).filter((f) => f.endsWith(".json")).map((f) => f.replace(/\.json$/, "")).sort();
const menu = Object.keys(languages).filter((c) => c !== "en").sort();
expect("the menu lists each catalog", JSON.stringify(files) === JSON.stringify(menu), { files, menu });
const catalogs = Object.fromEntries(files.map((c) => [c, JSON.parse(fs.readFileSync(path.join(dir, `${c}.json`), "utf8"))]));
const keysOf = (cat) => Object.keys(cat).filter((k) => k !== "_name").sort();
const first = files[0];
// The variables as Tcl reads them: a name of letters, digits, _, and
// ::, and the index of an array element.
const vars = (s) => (s.match(/\$(?:\w|::)+(\([^)]*\))?/g) ?? []).sort().join(" ");
for (const c of files) {
  const cat = catalogs[c];
  expect(`${c}: its name is the one of the menu`, cat._name === languages[c], cat._name);
  const missing = keysOf(catalogs[first]).filter((k) => !Object.hasOwn(cat, k));
  const extra = keysOf(cat).filter((k) => !Object.hasOwn(catalogs[first], k));
  expect(`${c}: the keys of ${first}`, missing.length === 0 && extra.length === 0, { missing, extra });
  for (const k of keysOf(cat)) {
    const v = cat[k];
    expect(`${c}: "${k}" has a translation`, typeof v === "string" && v.trim() !== "", v);
    if (typeof v === "string") expect(`${c}: "${k}" keeps its variables`, vars(k) === vars(v), v);
  }
}

// Each example of the docs with each catalog: the braces and the quotes
// of each line stay balanced.
const codes = [];
const walk = (d) => {
  for (const e of fs.readdirSync(d, { withFileTypes: true })) {
    const p = path.join(d, e.name);
    if (e.isDirectory()) walk(p);
    else if (p.endsWith(".md")) {
      const s = fs.readFileSync(p, "utf8");
      for (const m of s.matchAll(/<!-- (?:live|widget:|showcase:)[^\n]*-->\s*\n```tcl[^\n]*\n([\s\S]*?)\n```/g)) codes.push(m[1]);
    }
  }
};
walk(path.join(root, "docs"));
codes.push(fs.readFileSync(path.join(root, "docs/site/hero.tcl"), "utf8"));
const balance = (code) => code.split("\n").map((l) => {
  let open = 0, quotes = 0;
  for (let i = 0; i < l.length; i++) {
    if (l[i] === "\\") { i++; continue; }
    if (l[i] === "{") open++;
    else if (l[i] === "}") open--;
    else if (l[i] === '"') quotes++;
  }
  return `${open}/${quotes % 2}`;
}).join(",");
let changed = 0;
for (const c of files) for (const code of codes) {
  const out = localize(code, catalogs[c]);
  if (out !== code) changed++;
  expect(`${c}: an example keeps its braces and quotes`, balance(out) === balance(code), out.split("\n").find((l, i) => balance(l) !== balance(code.split("\n")[i])));
}
expect("the catalogs change the examples", files.length === 0 || changed >= files.length * 10, changed);

console.log(ok ? `ok: ${files.length} catalogs, ${codes.length} examples` : "FAIL");
process.exit(ok ? 0 : 1);
