// Gives a ztk.wasm in Node.js its two built-in fonts before ztk_init,
// as web/ztk.js does with no JSPI: the module has no font of its own
// (ztk#845). A module of a build before that has no ztk_font_set and
// gets nothing.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
import fs from "node:fs";

const files = ["InterVariable.ttf", "JetBrainsMonoVariable.ttf"];
const root = new URL("../assets/fonts/", import.meta.url);

/// Gives the fonts to the exports EX of a module.
export function giveFonts(ex) {
  if (!ex.ztk_font_set) return;
  files.forEach((name, slot) => {
    const b = fs.readFileSync(new URL(name, root));
    const p = ex.ztk_alloc(b.length);
    new Uint8Array(ex.memory.buffer, p, b.length).set(b);
    if (!ex.ztk_font_set(slot, p, b.length)) throw new Error(`ztk_font_set ${slot} failed`);
  });
}

/// The import of the module that waits for a font. With all fonts given
/// first, the module never calls it.
/// The import `ztk_webview` of ztk::webview (src/webview/web.zig) does
/// no work: no test makes a webview.
export const fontImports = { ztk_font_wait: () => {}, ztk_part_wait: () => 0, ztk_pick: () => 0, ztk_share: () => 1, ztk_js_call: () => 1, ztk_js_drop: () => {}, ztk_text_open: () => -1, ztk_text_metrics: () => {}, ztk_text_glyph: () => 0, ztk_text_advance: () => 0, ztk_text_shape: () => 0, ztk_text_glyphs: () => {}, ztk_text_raster: () => {}, ztk_text_color: () => 0, ztk_text_pixels: () => {}, ztk_webview: () => {} };
