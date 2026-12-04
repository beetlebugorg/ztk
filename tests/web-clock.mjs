// Checks `clock` of the web build (ztk#1057): the page gives the time
// origin and the name of its time zone, as web/ztk.js does, before
// ztk_init. `clock milliseconds` grows, `clock seconds` is the time of
// the host, `clock format` gives the year and the hour of the host in
// the zone of the page, and a zone of `-timezone` comes from the IANA
// data of the build. msgcat starts in the language that the page gives
// (`ztk_locale`, from navigator.languages; ztk#1068). Runs ztk.wasm in Node.js with the clock of Node.
// Use: TZ=America/New_York node tests/web-clock.mjs zig-out/web/ztk.wasm
// SPDX-License-Identifier: BSD-2-Clause
import { giveFonts, fontImports } from "./wasm-fonts.mjs";
import fs from "node:fs";

const dec = new TextDecoder();
const enc = new TextEncoder();
let ex;
const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]), {
  env: { ...fontImports, ztk_now_ms: () => performance.now(), ztk_wait: () => 0, ztk_image_decode: () => 3, ztk_image_pixels: () => {}, ztk_print: () => {} },
});
ex = instance.exports;
let failed = 0;
const check = (ok, what) => {
  console.log(`${ok ? "ok" : "FAIL"}: ${what}`);
  if (!ok) failed++;
};
const put = (t) => {
  const b = enc.encode(t);
  const p = ex.ztk_alloc(Math.max(1, b.length));
  new Uint8Array(ex.memory.buffer, p, b.length).set(b);
  return [p, b.length];
};
const ev = (t) => {
  const [p, n] = put(t);
  const c = ex.ztk_eval(p, n);
  const r = dec.decode(new Uint8Array(ex.memory.buffer, ex.ztk_result_ptr(), ex.ztk_result_len()));
  ex.ztk_free(p, Math.max(1, n));
  return { ok: c === 0, r };
};
giveFonts(ex);
const zone = Intl.DateTimeFormat().resolvedOptions().timeZone;
ex.ztk_time_origin(performance.timeOrigin);
const [zp, zn] = put(zone);
ex.ztk_zone(zp, zn);
ex.ztk_free(zp, zn);
const [lp, ln] = put("de-CH");
ex.ztk_locale(lp, ln);
ex.ztk_free(lp, ln);
ex.ztk_init(320, 200, 1, false, false);

const a = ev("clock milliseconds");
const until = performance.now() + 20;
while (performance.now() < until);
const b = ev("clock milliseconds");
check(a.ok && b.ok && Number(b.r) - Number(a.r) >= 20, `clock milliseconds grows: ${a.r} then ${b.r}`);
const s = ev("clock seconds");
check(s.ok && Math.abs(Number(s.r) - Date.now() / 1000) < 2, `clock seconds is the time of the host: ${s.r}`);
const us = ev("clock microseconds");
check(us.ok && Math.abs(Number(us.r) / 1000 - Date.now()) < 2000, `clock microseconds: ${us.r}`);
const y = ev("clock format [clock seconds] -format %Y");
check(y.ok && y.r === String(new Date().getFullYear()), `the year of the host: ${y.r}`);
// The hour of a fixed time in the zone of the page.
const t = 1700000000;
const hour = new Intl.DateTimeFormat("en-US", { hour: "2-digit", hourCycle: "h23", timeZone: zone }).format(new Date(t * 1000));
const h = ev(`clock format ${t} -format %H`);
check(h.ok && h.r === hour, `the zone of the page (${zone}): ${h.r}, want ${hour}`);
const ny = ev(`clock format ${t} -format {%Y-%m-%d %H:%M %Z} -timezone :America/New_York`);
check(ny.r === "2023-11-14 17:13 EST", `a zone of the IANA data: ${ny.r}`);
const tk = ev(`clock format ${t} -format {%H:%M %Z} -timezone :Asia/Tokyo`);
check(tk.r === "07:13 JST", `another zone: ${tk.r}`);
const mc = ev("package require msgcat; list [msgcat::mclocale] [msgcat::mcpreferences]");
check(mc.r === "de_ch {de_ch de {}}", `msgcat has the language of the page: ${mc.r}`);
process.exit(failed ? 1 : 0);
