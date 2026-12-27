// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Checks the map between the text of a widget and the text of its field
// in the page (ztk#1224) with random texts and random edits: a field has
// no CR, and an <input> no line break. An edit of the field must give the
// widget a text that the field shows as the edited one, and must keep each
// character outside of the edit.
//
// Use: node tests/web-field.mjs <ztk.js> [rounds] [seed]
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
const { fieldText, changeInText, textChange } = await import(pathToFileURL(resolve(process.argv[2] ?? "web/ztk.js")));
const rounds = Number(process.argv[3] ?? 20000);
let seed = Number(process.argv[4] ?? 1);
const rnd = (n) => { seed = (seed * 1103515245 + 12345) & 0x7fffffff; return (seed >> 8) % n; };
const parts = ["\r", "\n", "\r\n", "\t", " ", "a", "b", "word", "\u{1f600}", "\u{1f468}\u200d\u{1f469}", "e\u0301", "\u05e9", "\u65e5"];
const some = (n) => Array.from({ length: rnd(n) }, () => parts[rnd(parts.length)]).join("");
// The rule of HTML for the value of the two controls.
const shown = (text, multi) => (multi ? text.replace(/\r\n?/g, "\n") : text.replace(/[\r\n]/g, ""));
const breaks = (text, multi) => (multi ? text.replace(/\r\n?|\n/g, (x) => (x === "\n" ? "n" : x === "\r" ? "r" : "R")) : text);
let bad = 0;
const fail = (what, data) => { if (bad++ < 5) console.log(`FAIL: ${what}: ${JSON.stringify(data)}`); };
for (let i = 0; i < rounds; i++) {
  const multi = rnd(2) === 1;
  const text = some(12);
  const map = fieldText(text, multi);
  if (map.value !== shown(text, multi)) { fail("the value of the field", { text, multi, got: map.value }); continue; }
  for (let k = 0; k <= text.length; k++) {
    if (multi && text[k - 1] === "\r" && text[k] === "\n") continue;
    if (map.toField(k) !== shown(text.slice(0, k), multi).length) fail("the place of an offset", { text, multi, k, got: map.toField(k) });
  }
  const a = rnd(map.value.length + 1), b = Math.min(map.value.length, a + rnd(4));
  const ins = shown(some(3), multi);
  const next = map.value.slice(0, a) + ins + map.value.slice(b);
  const d = textChange(map.value, next, a, b);
  const c = changeInText(map, d);
  const out = text.slice(0, c.first) + c.text + text.slice(c.last);
  if (shown(out, multi) !== next) fail("the text after an edit", { text, multi, d, c, out, next });
  // The text that goes away has only what the edit took in the field, and
  // the line breaks between.
  if (shown(text.slice(c.first, c.last), multi) !== map.value.slice(d.first, d.last)) fail("the text that an edit took", { text, multi, d, c });
  if (c.first === c.last && breaks(out, multi).length !== breaks(text, multi).length + breaks(c.text, multi).length) fail("an insert in a line break", { text, multi, d, c });
}
console.log(`${bad ? "FAIL" : "ok"}: ${rounds} random edits of a field, ${bad} bad`);
process.exit(bad ? 1 : 0);
