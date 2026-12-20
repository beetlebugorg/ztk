// Checks the built-in fonts of the web build, which has no font of its
// own (ztk#845): the page gives the bytes with ztk_font_set.
// - With no font, ztk_init gives false, with no trap.
// - With the Inter font only, a script that needs the monospace font
//   suspends in ztk_font_wait (JSPI) at its first use, one time, and
//   measures the same widths as a module with both fonts at the start.
//   Inter is a variable font, so its bold needs no file of its own.
// - In a call that cannot suspend, a font that the page did not give
//   has no glyphs: the text has the width 0, and no text is measured or
//   drawn with another font in its place.
// Use: node tests/web-fonts.mjs zig-out/web/ztk.wasm
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
import fs from "node:fs";

const files = ["InterVariable.ttf", "JetBrainsMonoVariable.ttf"];
const bytes = files.map((f) => fs.readFileSync(new URL(`../assets/fonts/${f}`, import.meta.url)));
const enc = new TextEncoder();
const dec = new TextDecoder();
const mod = await WebAssembly.compile(fs.readFileSync(process.argv[2]));
let failed = 0;
const check = (ok, what) => {
  console.log(`${ok ? "ok" : "FAIL"}: ${what}`);
  if (!ok) failed++;
};

async function load(waitFont) {
  let ex;
  const env = {
    ztk_now_ms: () => 0,
    ztk_wait: () => 0,
    ztk_print: () => {},
    ztk_font_wait: waitFont ? new WebAssembly.Suspending(async (slot) => waitFont(ex, slot)) : () => {},
    ztk_pick: () => 0,
    ztk_share: () => 1,
  };
  for (const imp of WebAssembly.Module.imports(mod)) if (imp.kind === "function" && !(imp.name in env)) env[imp.name] = () => 0;
  ex = (await WebAssembly.instantiate(mod, { env, ztcl_host: { dom: () => -1, web: () => -1 }, ztcl: { thread_create: () => {}, thread_send: () => {}, thread_end: () => {} } })).exports;
  return ex;
}
const give = (ex, slot) => {
  const b = bytes[slot] ?? bytes[0];
  const p = ex.ztk_alloc(b.length);
  new Uint8Array(ex.memory.buffer, p, b.length).set(b);
  return ex.ztk_font_set(slot, p, b.length);
};
const withText = (ex, text, f) => {
  const b = enc.encode(text);
  const p = ex.ztk_alloc(Math.max(1, b.length));
  new Uint8Array(ex.memory.buffer, p, b.length).set(b);
  return f(p, b.length);
};
const result = (ex) => dec.decode(new Uint8Array(ex.memory.buffer, ex.ztk_result_ptr(), ex.ztk_result_len()));
const evalSync = (ex, text) => ({ code: withText(ex, text, (p, n) => ex.ztk_eval(p, n)), r: result(ex) });
const evalAsync = async (ex, text) => {
  const code = await withText(ex, text, (p, n) => WebAssembly.promising(ex.ztk_eval_async)(p, n, false));
  return { code, r: result(ex) };
};
const script = "list [font measure {Inter 14} Hello] [font measure {Inter 14 bold} Hello] [font measure {{JetBrains Mono} 14} Hello]";

// No font.
let ex = await load(null);
check(!ex.ztk_init(320, 200, 1, false, false), "ztk_init with no font gives false");

// Each font at the start: the reference.
ex = await load(null);
check([0, 1].every((s) => give(ex, s)), "ztk_font_set accepts each slot");
check(!give(ex, 0), "ztk_font_set refuses a slot that has its bytes");
check(!give(ex, 2), "ztk_font_set refuses a slot past the built-in fonts");
check(ex.ztk_init(320, 200, 1, false, false), "ztk_init with the two fonts");
const want = evalSync(ex, script).r;
const parts = want.split(" ").map(Number);
check(parts.length === 3 && parts[0] !== parts[1] && parts[0] !== parts[2], `three fonts give three widths: ${want}`);

// The Inter font only; the monospace font at its first use.
const waited = [];
ex = await load(async (ex, slot) => {
  waited.push(slot);
  await new Promise((r) => setTimeout(r, 5));
  give(ex, slot);
});
give(ex, 0);
check(ex.ztk_init(320, 200, 1, false, false), "ztk_init with the Inter font");
let r = await evalAsync(ex, script);
check(r.code === 0 && r.r === want, `the widths with fonts at their first use: ${r.r}`);
check(JSON.stringify(waited) === "[1]", `one wait for the monospace font: ${JSON.stringify(waited)}`);
r = await evalAsync(ex, script);
check(JSON.stringify(waited) === "[1]", "no wait for a font that the module has");

// A call that cannot suspend, with no monospace font.
ex = await load(async () => {});
give(ex, 0);
ex.ztk_init(320, 200, 1, false, false);
r = evalSync(ex, "font measure {{JetBrains Mono} 14} Hello");
check(r.code !== 0 || r.r === "0", `no width from another font with no monospace font in a call that cannot suspend: ${r.r}`);
r = evalSync(ex, "font measure {Inter 14 bold} Hello");
check(r.code === 0 && r.r === String(parts[1]), "the bold of Inter needs no other file");

// A widget measured in a call that cannot suspend (a frame of the page,
// a resize) with no monospace font: the next call that can suspend reads
// the font and measures the widget again, before a frame that can draw it.
const label = "label .t -text Hello -font {{JetBrains Mono} 20}; pack .t; update; winfo reqwidth .t";
ex = await load(async () => {});
[0, 1].forEach((s) => give(ex, s));
ex.ztk_init(320, 200, 1, false, false);
const tall = evalSync(ex, label).r;
let later = [];
ex = await load(async (e, slot) => { later.push(slot); give(e, slot); });
give(ex, 0);
ex.ztk_init(320, 200, 1, false, false);
r = evalSync(ex, label);
check(r.r !== tall, `a sync call measures the label with no monospace font: ${r.r}`);
check(ex.ztk_next_ms() === 0, "the module asks for a frame for the font");
await WebAssembly.promising(ex.ztk_frame_async)(16);
r = evalSync(ex, "winfo reqwidth .t");
check(r.r === tall && JSON.stringify(later) === "[1]", `the next frame reads the font and measures again: ${r.r}, want ${tall}`);

process.exit(failed ? 1 : 0);
