// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Checks the damage of the WebGL 2 renderer of the web build in a
// headless Chromium (ztk#689): a frame draws only in the boxes where the
// scene changed, on the pixels that the canvas keeps. After each change
// (a canvas item that moves over others, a typed entry, a new color of a
// label, a scroll of a listbox, a destroyed widget), the canvas must equal
// a full draw of the same scene: ztk_damage_forget, then a snapshot. It
// also checks that a frame with no change draws nothing.
//
// Use: node tests/web-damage.mjs <browser> <profile dir> <url of the playground> [flag ...]
// The playground is zig-out/web/index.html on a local server (tests/web-damage.sh).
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
const timer = setTimeout(() => { console.log("FAIL: the test did not end in time"); child.kill(); process.exit(1); }, 180000);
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
const want = new URL(url).searchParams.get("renderer");
expect(`the renderer is ${want}`, (await value("window.ztk.renderer")) === want, await value("window.ztk.renderer"));
for (let i = 0; i < 100 && Number(await value("window.ztk.exports.ztk_frames()")) < 3; i++) await wait(100);
const tcl = (script) => value(`window.ztk.eval(${JSON.stringify(script)}).result`);
// The pixels of the canvas as it is, and of a full draw of the same
// scene, in the same task: the count of pixels that differ.
const differ = () => value(`(async () => {
  const z = window.ztk;
  const read = async (url) => {
    const img = new Image();
    img.src = url;
    await img.decode();
    const c = new OffscreenCanvas(img.width, img.height);
    const g = c.getContext("2d");
    g.drawImage(img, 0, 0);
    return g.getImageData(0, 0, img.width, img.height).data;
  };
  // A WebGPU canvas keeps no image after the frame, so a draw with no
  // change copies the kept frame to it. WebGL 2 draws nothing then.
  z.redraw();
  const kept = z.canvas.toDataURL();
  z.exports.ztk_damage_forget();
  const full = z.snapshot();
  const a = await read(kept), b = await read(full);
  if (a.length !== b.length) return -1;
  let n = 0;
  for (let i = 0; i < a.length; i += 4) if (a[i] !== b[i] || a[i + 1] !== b[i + 1] || a[i + 2] !== b[i + 2]) n++;
  return n;
})()`);
// The boxes of the last frame: ztk_damage counts them, so a wrapper
// keeps the last answers.
await value(`(() => { const ex = window.ztk.exports; const f = ex.ztk_damage; window.dmg = []; ex.ztk_damage = (v) => { const r = f(v); window.dmg.push(r); return r; }; return 1; })()`);
const settle = async () => { await wait(400); };

await tcl(`foreach w [winfo children .] { destroy $w }
canvas .c -width 420 -height 260 -background #20242c -highlightthickness 0
for {set i 0} {$i < 200} {incr i} {
    .c create rectangle [expr {$i * 37 % 400}] [expr {$i * 53 % 240}] [expr {$i * 37 % 400 + 30}] [expr {$i * 53 % 240 + 14}] -fill [lindex {#556677 #7a8b5c #a05050} [expr {$i % 3}]] -outline ""
}
.c create polygon 0 260 120 120 240 260 -fill #3a5f3a
.c create oval 20 100 60 140 -fill red -outline white -width 2 -tags ball
entry .e -width 20
label .l -text "A label" -background #ffffff
listbox .lb -height 3
foreach x {one two three four five six seven} { .lb insert end $x }
button .b -text "Destroy me"
pack .c .e .l .lb .b -pady 2
update`);
await settle();
expect("the first frame equals a full draw", (await differ()) === 0, await differ());
for (let i = 0; i < 6; i++) {
  await tcl(".c move ball 37 9; update");
  await settle();
  const d = await differ();
  expect(`a moved item, step ${i + 1}: the canvas equals a full draw`, d === 0, d);
}
const parts = await value("window.dmg.filter((n) => n > 0).length");
expect("a moved item draws only its boxes", parts > 0, await value("window.dmg"));
for (const [what, script] of [
  ["a place past the window", "pack forget .c; place .c -x -30 -y -20; .c moveto ball 10 5; update"],
  ["an item half off the window", ".c moveto ball 20 6; update"],
  ["the canvas back in its place", "place forget .c; pack .c -before .e -pady 2; update"],
  ["a typed entry", "focus .e; .e insert end {hello there}; update"],
  ["a new color of a label", ".l configure -background #ffcc66 -text {A longer label}; update"],
  ["a scroll of a listbox", ".lb yview 3; .lb selection set 4; update"],
  ["a destroyed widget", "destroy .b; update"],
]) {
  await tcl(script);
  await settle();
  const d = await differ();
  expect(`${what}: the canvas equals a full draw`, d === 0, d);
}
// No change: a draw has no box. The ring of the entry fades out first.
await tcl("after cancel all; focus .c; update");
await wait(600);
await value("window.dmg.length = 0, 1");
await wait(600);
await value("window.ztk.redraw(), 1");
const still = await value("window.dmg");
expect("a frame with no change draws nothing", still.length > 0 && still.every((n) => n === 0), still);
// 24 pictures of 256 by 256 at a zoom: the image page grows past its 1024
// rows (ztk#2573), and the texture of the renderer with it. Each picture has
// a color of its own, and its center must have it.
await tcl(`.c delete all; .c configure -zoom 0.25
for {set i 0} {$i < 24} {incr i} {
    image create photo grow$i -width 256 -height 256
    grow$i put [format #%02x%02x80 [expr {$i * 10}] [expr {250 - $i * 10}]] -to 0 0 256 256
    .c create image [expr {$i % 6 * 256}] [expr {$i / 6 * 256}] -image grow$i -anchor nw
}
update`);
await settle();
const rows = await value("window.ztk.exports.ztk_image_rows()");
expect("the image page grows for 24 pictures", rows > 1024, rows);
const at = await tcl("list [winfo rootx .c] [winfo rooty .c]");
const wrong = await value(`(async () => {
  const [cx, cy] = ${JSON.stringify(at)}.split(" ").map(Number);
  const z = window.ztk;
  const img = new Image();
  img.src = z.snapshot();
  await img.decode();
  const c = new OffscreenCanvas(img.width, img.height);
  const g = c.getContext("2d");
  g.drawImage(img, 0, 0);
  const out = [];
  for (let i = 0; i < 24; i++) {
    const [r, gr, b] = g.getImageData(cx + (i % 6) * 64 + 32, cy + Math.floor(i / 6) * 64 + 32, 1, 1).data;
    if (Math.abs(r - i * 10) > 8 || Math.abs(gr - 250 + i * 10) > 8 || Math.abs(b - 128) > 8) out.push([i, r, gr, b]);
  }
  return out;
})()`);
expect("each of the 24 pictures has its color", wrong?.length === 0, wrong);
const d24 = await differ();
expect("24 pictures: the canvas equals a full draw", d24 === 0, d24);
clearTimeout(timer);
child.kill();
process.exit(ok ? 0 : 1);
