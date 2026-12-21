// Tests the gamepad toy of examples/gamepad.tcl in ztk.wasm with the
// grant "web:gamepad": web::gamepad:: of ztcl on a fake pad of
// navigator.getGamepads. The left stick moves the ball, A changes its
// color, and B puts it back in the middle (ztk#310).
//
//   node tests/web-gamepad.mjs zig-out/web/ztk.js
//
// It needs `zig build wasm`.
//
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
import { pathToFileURL } from "node:url";
import { resolve, dirname } from "node:path";
import { readFileSync } from "node:fs";

const js = resolve(process.argv[2] || "zig-out/web/ztk.js");
const { Interp } = await import(pathToFileURL(js).href);
const toy = readFileSync(resolve(dirname(new URL(import.meta.url).pathname), "../examples/gamepad.tcl"), "utf8");
let failed = 0;
const check = (ok, what) => {
  if (!ok) {
    console.error(`FAIL ${what}`);
    failed++;
  }
};

// One pad of the standard mapping: 4 axes and 17 buttons.
const pad = {
  index: 0, id: "Test pad", mapping: "standard", connected: true, timestamp: 1,
  axes: [0, 0, 0, 0],
  buttons: Array.from({ length: 17 }, () => ({ value: 0, pressed: false })),
};
const press = (i, down) => { pad.buttons[i] = { value: down ? 1 : 0, pressed: down }; pad.timestamp++; };
const webRoot = { navigator: { getGamepads: () => [pad, null, null, null] } };
const wait = (ms) => new Promise((res) => setTimeout(res, ms));
// The Interp runs its timers itself (the `after` of poll).
const run = (t, ms) => wait(ms);

let t = await Interp.create({ wasm: new URL("ztk.wasm", pathToFileURL(js)) });
let r = t.eval("info commands web::gamepad::poll");
check(r.ok && r.result === "", `no web::gamepad:: with no grant (got ${r.result})`);
t.close();

t = await Interp.create({ wasm: new URL("ztk.wasm", pathToFileURL(js)), allow: ["web:gamepad"], webRoot });
t.onEvents = (e) => check(e.ok, `an event of the toy (${e.result})`);
r = t.eval(toy);
check(r.ok, `the toy runs (${r.result})`);
const get = (s) => t.eval(s).result;
await run(t, 100);
check(get(".s cget -text") === "Test pad", `the label names the pad (got ${get(".s cget -text")})`);
const x0 = Number(get("dict get $::pad x"));
pad.axes[0] = 1;
await run(t, 200);
const x1 = Number(get("dict get $::pad x"));
check(x1 > x0 + 8, `the stick moves the ball right (${x0} -> ${x1})`);
pad.axes[0] = 0;
press(0, true);
await run(t, 100);
check(get("dict get $::pad color") === "1", `A changes the color (got ${get("dict get $::pad color")})`);
await run(t, 100);
check(get("dict get $::pad color") === "1", "A held down changes the color once");
press(0, false);
press(1, true);
await run(t, 100);
check(get("dict get $::pad x") === "180", `B puts the ball in the middle (got ${get("dict get $::pad x")})`);
check(get(".c coords ball").split(" ")[0] === "166.0", `the ball is drawn there (got ${get(".c coords ball")})`);
t.close();

if (failed) {
  console.error(`${failed} check(s) failed`);
  process.exit(1);
}
console.log("ok: web-gamepad");
