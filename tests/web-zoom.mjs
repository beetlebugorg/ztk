// Checks the zoom of the window in the web build (ztk#2541). The page
// gives the size and the scale of the window of "." at a zoom of 1. `wm
// attributes . -zoom Z` divides that size by Z and multiplies the scale
// by Z, as on a phone. The size rounds, and a frame has the pixels of
// the page at each zoom, so the canvas keeps its size. A new size or a
// new scale of the page keeps the zoom. So `ztk::game view . -fit
// letterbox` fits a game into a page of the size of a phone, and the
// fit stays when the page gives its size again. Runs in Node.js on the
// exports of the module, with the part of `mount` of web/ztk.js for the
// size "fill" done here.
//
//   node tests/web-zoom.mjs zig-out/web/ztk.wasm
//
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
import { giveFonts, fontImports } from "./wasm-fonts.mjs";
import fs from "node:fs";

const enc = new TextEncoder(), dec = new TextDecoder();
const mod = await WebAssembly.compile(fs.readFileSync(process.argv[2]));
let failed = 0;
const check = (ok, what) => { console.log(`${ok ? "ok" : "FAIL"}: ${what}`); if (!ok) failed++; };

// A module on a page of W by H CSS pixels with SCALE pixels in each.
// With FILL, the page does as `mount` does with the size "fill": when a
// frame changes the size of the canvas, and the canvas then differs from
// its element by more than half a CSS pixel, the page gives the size of
// the element again.
async function start(w, h, scale, fill) {
  let now = 0;
  const env = { ...fontImports, ztk_now_ms: () => now, ztk_wait: () => 0, ztk_print: () => {} };
  for (const i of WebAssembly.Module.imports(mod)) if (i.kind === "function" && i.module === "env" && !(i.name in env)) env[i.name] = () => 0;
  const ex = (await WebAssembly.instantiate(mod, { env, ztcl_host: { dom: () => -1, web: () => -1 }, ztcl: { thread_create: () => {}, thread_send: () => {}, thread_end: () => {} } })).exports;
  giveFonts(ex);
  if (!ex.ztk_init(w, h, scale, false, true, true)) throw new Error("ztk_init failed");
  const ev = (t) => {
    const b = enc.encode(t);
    const p = ex.ztk_alloc(Math.max(1, b.length));
    new Uint8Array(ex.memory.buffer, p, b.length).set(b);
    const c = ex.ztk_eval(p, b.length);
    const r = dec.decode(new Uint8Array(ex.memory.buffer, ex.ztk_result_ptr(), ex.ztk_result_len()));
    ex.ztk_free(p, Math.max(1, b.length));
    if (c !== 0) throw new Error(`${t}: ${r}`);
    return r;
  };
  const page = { w, h, scale, gave: 0 };
  let seen = "";
  const frame = () => {
    ex.ztk_frame(now += 16);
    if (!fill) return;
    // The size of the canvas in CSS pixels, as web/ztk.js sets it.
    const cw = ex.ztk_scene_width() / page.scale, ch = ex.ztk_scene_height() / page.scale;
    const sizes = `${cw} ${ch} ${page.w} ${page.h}`;
    if (sizes === seen) return;
    seen = sizes;
    if (Math.abs(cw - page.w) > 0.5 || Math.abs(ch - page.h) > 0.5) { page.gave++; ex.ztk_resize(page.w, page.h, page.scale); }
  };
  const settle = () => { for (let i = 0; i < 16; i++) frame(); };
  // A new size of the element, such as a turn of the phone, and a new
  // scale of the page.
  const resize = (w2, h2) => { page.w = w2; page.h = h2; ex.ztk_resize(w2, h2, page.scale); settle(); };
  const rescale = (s) => { page.scale = s; ex.ztk_scale(s); settle(); };
  const state = () => `${ev("wm attributes . -zoom")} ${ev("winfo width .")}x${ev("winfo height .")} ${ex.ztk_scene_width()}x${ex.ztk_scene_height()}`;
  return { ex, ev, settle, resize, rescale, state, page };
}

{
  // A phone of 412 by 839 CSS pixels with 2.625 pixels in each: the
  // canvas of the page has 1082 by 2202 pixels at a zoom of 1.
  const { ex, ev, settle, resize, rescale, state } = await start(412, 839, 2.625, true);
  ev("frame .f; pack .f -fill both -expand 1");
  settle();
  check(state() === "1.0 412x839 1082x2202" && ex.ztk_zoom() === 1, `a zoom of 1: ${state()}`);
  // Half of 839 rounds up to 420 logical pixels, or 2205 pixels at the
  // scale 5.25. The frame has the 2202 pixels of the page, so the canvas
  // keeps its size.
  ev("wm attributes . -zoom 2");
  settle();
  check(state() === "2 206x420 1082x2202" && ex.ztk_zoom() === 2, `a zoom of 2 halves the size, doubles the scale, and keeps the pixels: ${state()}`);
  resize(412, 839);
  check(state() === "2 206x420 1082x2202", `the same size from the page keeps the zoom: ${state()}`);
  // A turn of the phone.
  resize(839, 412);
  check(state() === "2 420x206 2202x1082", `a new size from the page is divided by the zoom: ${state()}`);
  // The page moves to a screen with 2 pixels in each CSS pixel: 1678
  // by 824 pixels.
  rescale(2);
  check(state() === "2 420x206 1678x824", `a new scale from the page is multiplied by the zoom: ${state()}`);
  ev("wm attributes . -zoom 1.14");
  settle();
  check(state() === "1.14 736x361 1678x824" && Math.abs(ex.ztk_zoom() - 1.14) < 1e-6, `the size of a new zoom comes from the size of the page: ${state()}`);
  ev("wm attributes . -zoom 1");
  settle();
  check(state() === "1 839x412 1678x824", `a zoom of 1 gives the size of the page again: ${state()}`);
}
{
  // A size from the script, as with the size "auto" and with a fixed
  // size of `mount`: a zoom keeps the pixels of that size, and the next
  // size of the page comes in its place.
  const { ev, settle, resize, state } = await start(400, 300, 1, false);
  ev("frame .f; pack .f -fill both -expand 1; wm geometry . 300x200");
  settle();
  check(state() === "1.0 300x200 300x200", `wm geometry gives the size: ${state()}`);
  ev("wm attributes . -zoom 2");
  settle();
  check(state() === "2 150x100 300x200", `a zoom keeps the pixels of a size of the script: ${state()}`);
  ev("wm attributes . -zoom 0.5");
  settle();
  check(state() === "0.5 600x400 300x200", `a second zoom keeps them too: ${state()}`);
  resize(400, 300);
  check(state() === "0.5 800x600 400x300", `the next size of the page is divided by the zoom: ${state()}`);
}
{
  // The script of ztk#2541: a game of 360 by 640 on a page of 412 by
  // 839. The largest zoom at which the game fits is 412 / 360, 1.14,
  // and the game is in the middle, with a padding that the fit keeps
  // when it changes by one pixel.
  const { ev, settle, resize, state, page } = await start(412, 839, 2.625, true);
  ev(`canvas .c -width 360 -height 640 -background #2b3a67 -highlightthickness 0
    pack .c
    ztk::game view . -size {360 640} -fit letterbox
    ztk::game loop -update {apply {{dt} {}}}
    set ::configures 0
    bind . <Configure> {+incr ::configures}`);
  settle();
  const game = () => {
    const [x, y, gw, gh, tw, th] = ev("list [winfo x .c] [winfo y .c] [winfo width .c] [winfo height .c] [winfo width .] [winfo height .]").split(" ").map(Number);
    return gw === 360 && gh === 640 && Math.abs(x - (tw - gw) / 2) <= 1.5 && Math.abs(y - (th - gh) / 2) <= 1.5;
  };
  check(state() === "1.14 361x736 1082x2202" && game(), `the game fills the width of the page: ${state()}, the game at ${ev("list [winfo x .c] [winfo y .c]")}`);
  const before = [page.gave, ev("set ::configures")].join();
  settle();
  check([page.gave, ev("set ::configures")].join() === before, `the fit rests: the page gave its size ${page.gave} times`);
  resize(412, 839);
  check(state() === "1.14 361x736 1082x2202" && game(), `the fit stays when the page gives its size again: ${state()}`);
  resize(839, 412);
  check(state() === "0.64 1311x644 2202x1082" && game(), `the fit follows a turn of the phone: ${state()}, the game at ${ev("list [winfo x .c] [winfo y .c]")}`);
  resize(412, 839);
  check(state() === "1.14 361x736 1082x2202" && game(), `and the turn back: ${state()}, the game at ${ev("list [winfo x .c] [winfo y .c]")}`);
}
if (failed) { console.log(`${failed} failed`); process.exit(1); }
