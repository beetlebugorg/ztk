// Checks that the web build tells the truth about the parts of the
// desktop that a browser has (ztk#845): no tray, no global shortcut,
// and a taskbar only when the page can show an app badge
// (navigator.setAppBadge), with the count of `ztk::taskbar badge`. It
// also checks `tk touchscreen` with the touch value of the page (ztk#897).
//
//   node tests/web-platform.mjs zig-out/web/ztk.wasm
//
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
import fs from "node:fs";

const enc = new TextEncoder(), dec = new TextDecoder();
const mod = await WebAssembly.compile(fs.readFileSync(process.argv[2]));
const fonts = ["InterVariable.ttf", "JetBrainsMonoVariable.ttf"];
const fontDir = new URL("fonts/", new URL(`file://${fs.realpathSync(process.argv[2])}`));
let failed = 0;
const check = (ok, what) => { console.log(`${ok ? "ok" : "FAIL"}: ${what}`); if (!ok) failed++; };

// A module, with the badge of the page on or off.
async function start(badge, touch = false) {
  const env = { ztk_now_ms: () => 0, ztk_wait: () => 0, ztk_print: () => {}, ztk_font_wait: () => {}, ztk_part_wait: () => 0, ztk_pick: () => 0, ztk_share: () => 1 };
  for (const i of WebAssembly.Module.imports(mod)) if (i.kind === "function" && !(i.name in env)) env[i.name] = () => 0;
  const ex = (await WebAssembly.instantiate(mod, { env, ztcl_host: { dom: () => -1, web: () => -1 }, ztcl: { thread_create: () => {}, thread_send: () => {}, thread_end: () => {} } })).exports;
  const put = (b) => { const p = ex.ztk_alloc(b.length || 1); new Uint8Array(ex.memory.buffer, p, b.length).set(b); return [p, b.length]; };
  // A build with the fonts as files gets them first.
  if (ex.ztk_font_set) fonts.forEach((f, slot) => ex.ztk_font_set(slot, ...put(fs.readFileSync(new URL(f, fontDir)))));
  ex.ztk_taskbar(badge);
  if (!ex.ztk_init(400, 300, 1, false, true, touch)) throw new Error("ztk_init failed");
  const ev = (t) => {
    const code = ex.ztk_eval(...put(enc.encode(t)));
    return [code, dec.decode(new Uint8Array(ex.memory.buffer, ex.ztk_result_ptr(), ex.ztk_result_len()))];
  };
  return { ex, ev };
}

{
  const { ex, ev } = await start(false);
  check(ev("ztk::has tray")[1] === "0", "ztk::has tray is 0");
  check(ev("ztk::has taskbar")[1] === "0", "ztk::has taskbar is 0 with no app badge");
  const [c, m] = ev("ztk::tray create -tooltip hi");
  check(c === 1 && m === "this platform has no tray", `ztk::tray create fails: ${m}`);
  check(ev("ztk::tray names")[1] === "", "ztk::tray names is empty");
  check(ev("ztk::tray destroy t1")[1] === 'tray "t1" doesn\'t exist', "ztk::tray destroy of no tray fails");
  check(ev("ztk::hotkey names")[1] === "", "ztk::hotkey names is empty");
  check(ev("ztk::hotkey add Ctrl-k {}")[0] === 1, "ztk::hotkey add fails");
  ev("ztk::taskbar badge 4");
  check(ex.ztk_badge() === 4, "the count of the badge is kept with no app badge");
}
{
  const { ex, ev } = await start(true);
  check(ev("ztk::has taskbar")[1] === "1", "ztk::has taskbar is 1 with the app badge");
  check(ex.ztk_badge() === 0, "no badge at the start");
  ev("ztk::taskbar badge 7");
  check(ex.ztk_badge() === 7, "ztk_badge gives the count of ztk::taskbar badge");
  ev("ztk::taskbar badge 0");
  check(ex.ztk_badge() === 0, "badge 0 removes the badge");
  check(ev("ztk::taskbar attention")[0] === 0, "ztk::taskbar attention is no error");
}
{
  const { ev } = await start(false);
  check(ev("tk touchscreen")[1] === "0", "tk touchscreen is 0 on a page with no touch");
  check(ev("ztk::platform form")[1] === "desktop", "ztk::platform form is desktop with no touch");
}
{
  // A phone: the page reports touch points or a coarse pointer.
  const { ev } = await start(false, true);
  check(ev("tk touchscreen")[1] === "1", "tk touchscreen is 1 on a touch page");
  check(ev("ztk::platform form")[1] === "phone", `ztk::platform form is phone at 400x300: ${ev("ztk::platform form")[1]}`);
  ev("ztk::style add {@media (pointer: coarse) { Frame.big { background-color: #123456 } }}; frame .f; ztk::class .f add big");
  const bg = ev("lindex [ztk::debug why .f -background] 3")[1];
  check(bg === "#123456", `@media (pointer: coarse) applies on a touch page: ${bg}`);
}
if (failed) { console.log(`${failed} failed`); process.exit(1); }
