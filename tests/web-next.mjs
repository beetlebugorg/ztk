// Checks ztk_next_ms of ztk.wasm, the time until the module needs the
// next frame, which lets the frame loop of web/ztk.js rest: 0 after a
// change and while an animation or a game loop runs, the time of the
// next timer, and -1 at rest. Also checks that ztk_clock moves the clock
// with no frame, so an animation that starts after a rest starts at the
// time of now. Runs in Node.js with a manual clock.
// Use: node tests/web-next.mjs zig-out/web/ztk.wasm
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
import { giveFonts, fontImports } from "./wasm-fonts.mjs";
import fs from "node:fs";

const dec = new TextDecoder();
const enc = new TextEncoder();
let now = 0;
let ex;
const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]), {
  ztcl_host: { dom: () => -1, web: () => -1 }, ztcl: { thread_create: () => {}, thread_send: () => {}, thread_end: () => {} },
  env: { ...fontImports, ztk_now_ms: () => now, ztk_wait: () => 0, ztk_image_decode: () => 3, ztk_image_pixels: () => {}, ztk_print: () => {} },
});
ex = instance.exports;
let failed = 0;
const check = (ok, what) => {
  console.log(`${ok ? "ok" : "FAIL"}: ${what}`);
  if (!ok) failed++;
};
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
const settle = () => { for (let i = 0; i < 5; i++) ex.ztk_frame(now += 16); };

giveFonts(ex);

ex.ztk_init(320, 200, 1, false, false);
ev("label .l -text hi; pack .l");
check(ex.ztk_next_ms() === 0, "a change needs the next frame");
settle();
check(ex.ztk_next_ms() === -1, "at rest the module needs no frame");
ev("after 500 {set ::x 1}");
check(ex.ztk_next_ms() === 500, `a timer of 500 ms: ${ex.ztk_next_ms()}`);
now += 600;
ex.ztk_frame(now);
settle();
check(ev("set ::x") === "1" && ex.ztk_next_ms() === -1, "the timer ran, and the module rests again");

// A rest of 3 s with no frame, then an animation: ztk_clock gives the
// module the time of now first, as web/ztk.js does before each input.
now += 3000;
ex.ztk_clock(now);
ev("ztk::animate .l -background #2563eb -duration 400");
check(ex.ztk_next_ms() === 0, "an animation that waits for its start needs the next frame");
ex.ztk_frame(now += 16);
check(ev(".l cget -background") !== "#2563eb", "after one frame the animation is in its middle");
now += 1000;
settle();
check(ex.ztk_next_ms() === -1 && ev(".l cget -background") === "#2563eb", "after the animation the module rests");

ev("canvas .c -width 50 -height 50; pack .c; set n 0; proc step {dt} {incr ::n}; ztk::game loop -update step -rate 60");
settle();
const t = ex.ztk_next_ms();
check(t >= 0 && t < 17 && Number(ev("set n")) > 0, `a game loop needs a frame in each step: ${t} ms`);
ev("ztk::game stop");
settle();
check(ex.ztk_next_ms() === -1, "after game stop the module rests");
process.exit(failed ? 1 : 0);
