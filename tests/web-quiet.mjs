// Checks that the frame loop of web/ztk.js rests at rest: each export
// that a frame calls (the frame, the draw, the layers, the cursor, the
// limits, and the save of the files) is in the set `quiet`. A call of
// any other export wakes the loop, so a frame that makes one asks for
// the next, and the page draws 60 frames a second with no change.
//
// Checks also that the WebGL 2 renderer asks for the quads as often for a
// frame with many meshes as for a frame with few (ztk#2562): each call of
// `ztk_quads` builds the quads of the whole scene again.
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
// Draws one frame of N meshes with the renderer of web/ztk.js, on a WebGL
// context and exports that do nothing, and gives the calls of `ztk_quads`
// and the count of the meshes that it drew.
const renderer = await import("data:text/javascript," + encodeURIComponent(src.replace('"./webgpu.js"', '"data:text/javascript,export const createWebGPU = null"') + "\nexport { webgl2 };"));
function meshes(n) {
  let calls = 0, drawn = 0;
  const memory = new WebAssembly.Memory({ initial: 16 });
  const runs = 1024, verts = 65536, quads = 131072;
  // Run i is the mesh in quad i, with 3 vertices from 3 * i.
  new Uint32Array(memory.buffer, runs, n * 3).set(Array.from({ length: n }, (_, i) => [i, i * 3, 3]).flat());
  const known = {
    memory, ztk_quads: () => { calls++; return quads; }, ztk_mesh_runs: () => n, ztk_mesh_run_ptr: () => runs,
    ztk_mesh_verts: () => verts, ztk_mesh_vert_count: () => n * 3, ztk_damage: () => -1, ztk_clear_color: () => 0,
  };
  const ex = new Proxy(known, { get: (o, k) => o[k] ?? (() => 0) });
  const gl = new Proxy({ TRIANGLES: 4, drawArrays: (mode) => { if (mode === 4) drawn++; }, getProgramParameter: () => true, getShaderParameter: () => true }, { get: (o, k) => o[k] ?? (/^[A-Z]/.test(String(k)) ? 1 : () => ({})) });
  renderer.webgl2({ getContext: () => gl, addEventListener() {} }, ex).draw(n, 100, 100);
  return { calls, drawn };
}
const few = meshes(2), many = meshes(100);
if (few.drawn !== 2 || many.drawn !== 100) { console.log(`FAIL: the renderer drew ${few.drawn} of 2 and ${many.drawn} of 100 meshes`); failed++; }
if (many.calls !== few.calls) { console.log(`FAIL: a frame calls ztk_quads ${few.calls} times for 2 meshes and ${many.calls} times for 100`); failed++; }
console.log(failed ? `${failed} failed` : "ok: the frame loop calls only quiet exports, and the quads once for all meshes");
process.exit(failed ? 1 : 0);
