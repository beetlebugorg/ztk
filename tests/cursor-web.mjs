// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Checks the cursor of the web build in a headless Chromium (ztk#825):
// ztk sets the CSS cursor of the canvas, so the reader sees the cursor
// of the browser. On the playground it makes a button, a disabled
// button, an entry, a label, and a panedwindow, moves the mouse over
// each, and reads the computed CSS cursor of the canvas: the hand over
// the button, the arrow over the disabled button and the label, the
// text cursor over the entry, and the resize cursor over the sash.
// `ztk::style cursors tk` gives the arrow over the button.
//
// Use: node tests/cursor-web.mjs <browser> <profile dir> <url of the playground> [flag ...]
// The playground is zig-out/web/index.html on a local server (tests/cursor-web.sh).
import { spawn } from "node:child_process";

const [browser, profile, url, ...flags] = process.argv.slice(2);
const child = spawn(browser, [
  "--headless=new", "--no-sandbox", "--remote-debugging-pipe", `--user-data-dir=${profile}`,
  "--no-first-run", "--no-default-browser-check", ...flags, "about:blank",
], { stdio: ["ignore", "ignore", "ignore", "pipe", "pipe"] });
const toBrowser = child.stdio[3];
let nextId = 1;
const waiting = new Map();
let buf = Buffer.alloc(0);
child.stdio[4].on("data", (chunk) => {
  buf = Buffer.concat([buf, chunk]);
  let end;
  while ((end = buf.indexOf(0)) >= 0) {
    const msg = JSON.parse(buf.subarray(0, end).toString("utf8"));
    buf = buf.subarray(end + 1);
    if (msg.id && waiting.has(msg.id)) {
      waiting.get(msg.id)(msg);
      waiting.delete(msg.id);
    }
  }
});
let session;
const send = (method, params = {}) => new Promise((res) => {
  const id = nextId++;
  waiting.set(id, res);
  toBrowser.write(JSON.stringify({ id, method, params, ...(session ? { sessionId: session } : {}) }) + "\0");
});
const value = async (expression) => (await send("Runtime.evaluate", { expression, returnByValue: true, awaitPromise: true })).result?.result?.value;
const wait = (ms) => new Promise((res) => setTimeout(res, ms));
const timer = setTimeout(() => { console.log("FAIL: the test did not end in time"); child.kill(); process.exit(1); }, 120000);
let ok = true;
const expect = (what, good, got) => {
  console.log(`${good ? "ok" : "FAIL"}: ${what}${good ? "" : `: ${JSON.stringify(got)}`}`);
  ok &&= good;
};

const { result: { targetId } } = await send("Target.createTarget", { url: "about:blank" });
session = (await send("Target.attachToTarget", { targetId, flatten: true })).result.sessionId;
await send("Emulation.setDeviceMetricsOverride", { width: 900, height: 700, deviceScaleFactor: 1, mobile: false });
await send("Page.navigate", { url });
for (let i = 0; i < 300 && !(await value("Boolean(window.ztk && window.ztkResult)")); i++) await wait(200);
expect("the example runs", await value("window.ztkResult?.ok"), await value("window.ztkResult"));
// The first frames lay out the window.
for (let i = 0; i < 100 && Number(await value("window.ztk.exports.ztk_frames()")) < 3; i++) await wait(100);
await wait(300);
const tcl = (script) => value(`window.ztk.eval(${JSON.stringify(script)}).result`);
// The page point of a place in a widget.
const at = async (w, dx, dy) => {
  const [x, y] = (await tcl(`list [expr {[winfo rootx ${w}]-[winfo rootx .]+${dx}}] [expr {[winfo rooty ${w}]-[winfo rooty .]+${dy}}]`)).split(" ").map(Number);
  const r = await value(`(() => { const r = window.ztk.canvas.getBoundingClientRect(); return [r.left, r.top]; })()`);
  return [r[0] + x, r[1] + y];
};
const cursorOver = async (w, dx, dy) => {
  const [x, y] = await at(w, dx, dy);
  await send("Input.dispatchMouseEvent", { type: "mouseMoved", x, y, button: "none", buttons: 0 });
  await wait(150);
  return value("getComputedStyle(window.ztk.canvas).cursor");
};

await tcl(`foreach w [winfo children .] { destroy $w }
button .b -text Go
button .off -text Off -state disabled
entry .e
label .l -text Plain
panedwindow .p -orient horizontal -width 200 -height 40
frame .p.a -width 90 -height 40
frame .p.b -width 90 -height 40
.p add .p.a .p.b
pack .b .off .e .l .p -pady 4
update`);
await wait(300);
const sash = Number(await tcl("winfo width .p.a"));
for (const [w, dx, dy, want, what] of [
  [".l", 5, 5, "default", "the arrow over a label"],
  [".b", 10, 8, "pointer", "the hand over a button"],
  [".off", 10, 8, "default", "the arrow over a disabled button"],
  [".e", 10, 8, "text", "the text cursor over an entry"],
  [".p", sash + 2, 20, "ew-resize", "the resize cursor over a sash"],
]) {
  const got = await cursorOver(w, dx, dy);
  expect(what, got === want, got);
}
await tcl("ztk::style cursors tk");
await cursorOver(".l", 5, 5);
const tk = await cursorOver(".b", 10, 8);
expect("ztk::style cursors tk gives the arrow over a button", tk === "default", tk);
clearTimeout(timer);
child.kill();
process.exit(ok ? 0 : 1);
