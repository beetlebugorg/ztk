// Checks that the frame loop of web/ztk.js rests at rest: each export
// that a frame calls (the frame, the draw, the layers, the cursor, the
// limits, and the save of the files) is in the set `quiet`. A call of
// any other export wakes the loop, so a frame that makes one asks for
// the next, and the page draws 60 frames a second with no change.
// Use: node tests/web-quiet.mjs
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
import fs from "node:fs";

const src = fs.readFileSync(new URL("../web/ztk.js", import.meta.url), "utf8");
const set = src.match(/const quiet = new Set\(\[([\s\S]*?)\]\);/);
if (!set) throw new Error("no set quiet in web/ztk.js");
const quiet = new Set([...set[1].matchAll(/"(\w+)"/g)].map((m) => m[1]));
// The body of a function of the form `const NAME = (...) => {` ... `};`
// at the indent of two spaces.
const body = (name) => {
  const start = src.search(new RegExp(`\\n  const ${name} = (async )?\\(`));
  if (start < 0) throw new Error(`no function ${name} in web/ztk.js`);
  const line = src.indexOf("\n", start + 1);
  if (src.slice(start, line).trimEnd().endsWith("};")) return src.slice(start, line);
  const end = src.indexOf("\n  };", start);
  return src.slice(start, end);
};
const loop = ["frame", "frameAsync", "draw", "drawPops", "showLayers", "setScreen", "limits", "syncCursor", "saveFiles", "plan"];
let failed = 0;
for (const name of loop) {
  for (const m of body(name).matchAll(/\bex\.(\w+)/g)) {
    if (quiet.has(m[1])) continue;
    console.log(`FAIL: ${name} calls ex.${m[1]}, which is not in quiet: each frame asks for the next`);
    failed++;
  }
}
// showLayers gets the exports of the layers as arguments.
for (const name of ["ztk_layer_rect", "ztk_layer_image", "ztk_layers", "ztk_popup_rect", "ztk_popup_image"]) {
  if (src.includes(name) && !quiet.has(name)) { console.log(`FAIL: ${name} is not in quiet`); failed++; }
}
console.log(failed ? `${failed} failed` : "ok: the frame loop calls only quiet exports");
process.exit(failed ? 1 : 0);
