// Checks `time` of the web build, which measures with the clock of the
// page: the result form of Tcl, the mean of a count, an error of the
// script, and no `clock` command when the page gives no time origin
// (tests/web-clock.mjs has the clock of the page). Runs ztk.wasm in
// Node.js with a fake clock that moves 10 us at each read.
// Use: node tests/web-time.mjs zig-out/web/ztk.wasm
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
  env: { ...fontImports, ztk_now_ms: () => (now += 0.01), ztk_wait: () => 0, ztk_image_decode: () => 3, ztk_image_pixels: () => {}, ztk_print: () => {} },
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
  return { ok: c === 0, r };
};
giveFonts(ex);
ex.ztk_init(320, 200, 1, false, false);
let r = ev("time {set x 1}");
check(r.ok && /^\d+ microseconds per iteration$/.test(r.r), `one run: ${r.r}`);
r = ev("set n 0; time {incr n} 4");
check(r.ok && /^[\d.]+ microseconds per iteration$/.test(r.r) && ev("set n").r === "4", `a count runs the script that many times: ${r.r}`);
check(ev("time {} 0").r === "0 microseconds per iteration", "a count of 0");
r = ev("time {error boom}");
check(!r.ok && r.r === "boom", "an error of the script is the error of time");
check(ev("time").r === 'wrong # args: should be "time command ?count?"', "the usage");
check(ev("info commands clock").r === "", "with no time origin from the page, the web build has no clock command");
process.exit(failed ? 1 : 0);
