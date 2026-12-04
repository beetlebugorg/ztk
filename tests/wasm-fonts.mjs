// Gives a ztk.wasm in Node.js its three built-in fonts before ztk_init,
// as web/ztk.js does with no JSPI: the module has no font of its own
// (ztk#845). A module of a build before that has no ztk_font_set and
// gets nothing.
// SPDX-License-Identifier: BSD-2-Clause
import fs from "node:fs";

const files = ["Inter-Regular.ttf", "Inter-Bold.ttf", "JetBrainsMono-Regular.ttf"];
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
export const fontImports = { ztk_font_wait: () => {}, ztk_share: () => 1 };
