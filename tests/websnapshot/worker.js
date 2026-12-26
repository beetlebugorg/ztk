// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// The web build in a web worker, with no page and no canvas: the module
// runs app.tcl and gives its answers (tests/web-snapshot.sh).
const dec = new TextDecoder();
const enc = new TextEncoder();
let ex;
const env = { ztk_font_wait: () => {}, ztk_part_wait: () => 0, ztk_pick: () => 0, ztk_share: () => 1, ztk_js_call: () => 1, ztk_js_drop: () => {}, ztk_text_open: () => -1, ztk_text_metrics: () => {}, ztk_text_glyph: () => 0, ztk_text_advance: () => 0, ztk_text_shape: () => 0, ztk_text_glyphs: () => {}, ztk_text_raster: () => {}, ztk_text_color: () => 0, ztk_text_pixels: () => {}, ztk_webview: () => {}, ztk_now_ms: () => performance.now(), ztk_wait: () => 0, ztk_image_decode: () => 3, ztk_image_pixels: () => {}, ztk_print: () => {} };
const put = (b) => {
  const p = ex.ztk_alloc(Math.max(1, b.length));
  new Uint8Array(ex.memory.buffer, p, b.length).set(b);
  return p;
};
const ev = (t) => {
  const b = enc.encode(t);
  const p = put(b);
  const code = ex.ztk_eval(p, b.length);
  ex.ztk_free(p, Math.max(1, b.length));
  const r = dec.decode(new Uint8Array(ex.memory.buffer, ex.ztk_result_ptr(), ex.ztk_result_len()));
  if (code !== 0) throw new Error(r);
  return r;
};
try {
  const { instance } = await WebAssembly.instantiateStreaming(fetch("ztk.wasm"), { env, ztcl_host: { dom: () => -1, web: () => -1 }, ztcl: { thread_create: () => {}, thread_send: () => {}, thread_end: () => {} } });
  ex = instance.exports;
  // The font files of the web build, in the slots of FONT_FILES of ztk.js.
  for (const [slot, name] of ["InterVariable.ttf", "JetBrainsMonoVariable.ttf"].entries()) {
    const b = new Uint8Array(await (await fetch(`fonts/${name}`)).arrayBuffer());
    if (!ex.ztk_font_set(slot, put(b), b.length)) throw new Error(`font ${slot}`);
  }
  if (!ex.ztk_init(320, 200, 1, false, false, false)) throw new Error("ztk_init");
  ev(await (await fetch("app.tcl")).text());
  const out = {};
  for (const k of ["snap", "snapf", "tree", "geometry", "pixel", "diff"]) out[k] = ev(`dict get $::out ${k}`);
  postMessage(out);
} catch (e) {
  postMessage({ error: String(e) });
}
