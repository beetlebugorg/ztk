// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Checks the language of the examples of the widget pages of the docs
// site (docs/site/i18n.js and docs/site/i18n/*.json), in Node.js:
//
// 1. A code of navigator.language picks its catalog: the language, the
//    script or region of Chinese, or none.
// 2. localize puts the translation in the place of each Tcl word whose
//    text is a key, in the form of a word that Tcl reads back, and
//    keeps a comment, a word with a command in it, and a string with no
//    translation.
// 3. Each catalog of the menu exists and has the same keys, each value
//    keeps the variables of its key, and each key is a string of an
//    example.
// 4. Each string of each live example of docs/widgets/ that a reader
//    sees as words is a key of the catalogs, or a string of `keep`
//    below: no English stays in a translated example. Each example
//    keeps its braces and quotes with each catalog.
//
// Use: node tests/site-i18n.mjs
// Exit status: 0 pass, 1 fail.
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { catalogOf, localize, languages, prose, tokens } from "../docs/site/i18n.js";

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), "..");
let ok = true;
const expect = (what, good, got) => {
  if (!good) console.log(`FAIL: ${what}: ${JSON.stringify(got)}`);
  ok &&= good;
};

// The strings of the examples that stay the same in each language: file
// names, an address, units, formats, fonts, style names, and commands.
const keep = new Set([
  "%.2f EUR", "1.2 MB", "2.4 MB", "4 KB", "88 KB", "Accent.TButton", "Budget.ods", "Ctrl+N", "Ctrl+O",
  "Ctrl+W", "Ctrl+Z", "Draft.txt", "JPEG", "Label.badge", "Label.muted", "PNG", "Report.pdf",
  "Switch.TCheckbutton", "TkDefaultFont", "WebP", "ada@example.com", "bracket-v2.gcode",
  "https://files.example.com/s/7f3a9c2e/quarterly-report-final-v3.pdf?view=1", "quality: ", "zig build test",
  "ztcl shell", "ztk 1.2",
]);

// 1. The catalog of a code.
for (const [code, want] of [["es-MX", "es"], ["fr", "fr"], ["zh-TW", "zh-Hant"], ["zh-Hant-HK", "zh-Hant"], ["zh-CN", "zh-Hans"], ["zh", "zh-Hans"], ["pt-BR", "pt"], ["en-GB", "en"], ["xx", null], ["", null]]) {
  expect(`the catalog of ${code}`, catalogOf(code) === want, catalogOf(code));
}

// 2. localize.
const words = { Open: "Abrir", "Save as": "Guardar como", Name: "Nom {x}", "Hello, $name!": "¡Hola, $name!", Quote: 'a "b" [c]', Title: "Título", Inbox: "Bandeja de entrada", Lunch: "Almuerzo" };
const cases = [
  ["button .b -text Open", "button .b -text Abrir"],
  ["button .b -text {Save as}", "button .b -text {Guardar como}"],
  ['button .b -text "Save as"', 'button .b -text "Guardar como"'],
  ["label .l -text Open -command {set x Open}", "label .l -text Abrir -command {set x Abrir}"],
  ["label .l -text Name", 'label .l -text "Nom {x}"'],
  ['set msg "Hello, $name!"', 'set msg "¡Hola, $name!"'],
  ["button .q -text Quote", 'button .q -text {a "b" [c]}'],
  ['button .q -text "Quote"', 'button .q -text "a \\"b\\" \\[c\\]"'],
  ["wm title . Title", "wm title . Título"],
  ["button .c -text Close", "button .c -text Close"],
  ['label .x -text "Open [clock]"', 'label .x -text "Open [clock]"'],
  ['.l insert end Inbox "Lunch" {Save as}', '.l insert end {Bandeja de entrada} "Almuerzo" {Guardar como}'],
  ['array set box {\n    Inbox {"Lunch" Open}\n}', 'array set box {\n    {Bandeja de entrada} {"Almuerzo" Abrir}\n}'],
  ["# Open the file\nbutton .o -text Open; # Open", "# Open the file\nbutton .o -text Abrir; # Open"],
  ["set $Open [Open]", "set $Open [Abrir]"],
  ["foreach {w t} {open Open} {}", "foreach {w t} {open Abrir} {}"],
];
for (const [code, want] of cases) expect(`localize ${code}`, localize(code, words) === want, localize(code, words));
expect("no catalog keeps the code", localize("button .b -text Open", null) === "button .b -text Open", "");
for (const [s, want] of [["Saved", true], ["Saved for $who", true], ["normal", false], [".bar.file", false], ["#2563eb", false], ["<Button-1>", false], ["1080p", false], ["$a + $b", false], ["\\x1b\\[1m$done\\x1b\\[0m\\r\\n", false], ["412 tests passed", true], ["A4", false]]) {
  expect(`prose ${s}`, prose(s) === want, prose(s));
}

// The live examples of the widget pages.
const codes = [];
const dir = path.join(root, "docs/widgets");
for (const f of fs.readdirSync(dir).filter((f) => f.endsWith(".md")).sort()) {
  const s = fs.readFileSync(path.join(dir, f), "utf8");
  for (const m of s.matchAll(/<!-- (?:live|widget:|showcase:)[^\n]*-->\s*\n```tcl[^\n]*\n([\s\S]*?)\n```/g)) codes.push({ page: f, code: m[1] });
}

// 3. The catalogs.
const idir = path.join(root, "docs/site/i18n");
const files = fs.readdirSync(idir).filter((f) => f.endsWith(".json")).map((f) => f.replace(/\.json$/, "")).sort();
const menu = Object.keys(languages).filter((c) => c !== "en").sort();
expect("the menu lists each catalog", JSON.stringify(files) === JSON.stringify(menu), { files, menu });
const catalogs = Object.fromEntries(files.map((c) => [c, JSON.parse(fs.readFileSync(path.join(idir, `${c}.json`), "utf8"))]));
const keysOf = (cat) => Object.keys(cat).filter((k) => k !== "_name").sort();
const first = files[0];
const keys = new Set(keysOf(catalogs[first]));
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
const used = new Set();
for (const { code } of codes) for (const t of tokens(code)) if (keys.has(t.text)) used.add(t.text);
const unused = [...keys].filter((k) => !used.has(k));
expect("each key is a string of an example", unused.length === 0, unused);

// 4. Each string that a reader sees, in each example.
for (const { page, code } of codes) {
  const left = new Set();
  let at = 0;
  for (const t of tokens(code)) {
    if (t.start < at) continue;
    if (keys.has(t.text)) { at = t.end; continue; }
    // A braced word that is no key is a list or a script: its words
    // come next.
    if (t.form === "braced") continue;
    if (prose(t.text) && !keep.has(t.text)) left.add(t.text);
  }
  expect(`${page}: each string of the example is a key or kept`, left.size === 0, [...left]);
}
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
for (const c of files) for (const { page, code } of codes) {
  const out = localize(code, catalogs[c]);
  expect(`${c}: ${page} keeps its braces and quotes`, balance(out) === balance(code), out.split("\n").find((l, i) => balance(l) !== balance(code.split("\n")[i])));
}

console.log(ok ? `ok: ${files.length} catalogs, ${keys.size} strings, ${codes.length} examples` : "FAIL");
process.exit(ok ? 0 : 1);
