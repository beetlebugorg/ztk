// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Checks drag and drop of the web build in a headless Chromium, with
// the example examples/dnd.tcl of the playground (docs/drag-and-drop.md):
//
// 1. An in-app drag by mouse (Input.dispatchMouseEvent) moves a task
//    from the list "To do" to the list "Done".
// 2. The same drag by touch (Input.dispatchTouchEvent, with touch
//    emulation) moves the next task.
// 3. A drop of text from outside the page (Input.dispatchDragEvent with
//    text/plain) on the box gives <<Drop:DND_Text>>.
// 4. A drop of a file from outside the page (the files of the drag data)
//    gives <<Drop:DND_Files>> with a path that `ztk::dnd read` reads.
// 5. A drag on a canvas makes no HTML drag: the page gets no dragstart.
//
// ZTK_DND_SHOT=FILE.png writes a screenshot of the page at the end.
// Use: node tests/dnd-web.mjs <browser> <profile dir> <url of the playground> <file to drop> [flag ...]
// The playground is zig-out/web/index.html on a local server (tests/dnd-web.sh).
import { spawn } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";

const [browser, profile, url, dropFile, ...flags] = process.argv.slice(2);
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
await value(`window.dragStarts = 0; document.addEventListener("dragstart", () => window.dragStarts++, true)`);
const tcl = (script) => value(`window.ztk.eval(${JSON.stringify(script)}).result`);
// The page point of a place in a widget.
const at = async (w, dx, dy) => {
  const [x, y] = (await tcl(`list [expr {[winfo rootx ${w}]-[winfo rootx .]+${dx}}] [expr {[winfo rooty ${w}]-[winfo rooty .]+${dy}}]`)).split(" ").map(Number);
  const r = await value(`(() => { const r = window.ztk.canvas.getBoundingClientRect(); return [r.left, r.top]; })()`);
  return [r[0] + x, r[1] + y];
};
const frames = () => wait(150);
const lists = () => tcl("list [.lists.todo get 0 end] [.lists.done get 0 end]");

// The highlight of a target is var(--ring-soft) of the theme (rgba(37, 99,
// 235, 0.2) in the light scheme), and cget gives a color with no alpha.
const highlight = "#2563eb";

// 1. Mouse.
{
  const [ax, ay] = await at(".lists.todo", 20, 8);
  const [bx, by] = await at(".lists.done", 40, 40);
  const mouse = (type, x, y, buttons) => send("Input.dispatchMouseEvent", { type, x, y, button: "left", buttons, clickCount: 1 });
  await mouse("mouseMoved", ax, ay, 0);
  await mouse("mousePressed", ax, ay, 1);
  await frames();
  for (let k = 1; k <= 8; k++) { await mouse("mouseMoved", ax + (bx - ax) * k / 8, ay + (by - ay) * k / 8, 1); await frames(); }
  const lit = await tcl(".lists.done cget -background");
  await mouse("mouseReleased", bx, by, 0);
  await frames();
  expect("a drag by mouse lights the target list", lit === highlight, lit);
  const l = await lists();
  expect("a drag by mouse moves a task to the other list", l === "{{Call the bank} {Water the plants} {Book the tickets}} {{Write the report}}", l);
}

// 2. Touch.
{
  await send("Emulation.setTouchEmulationEnabled", { enabled: true, maxTouchPoints: 5 });
  const [ax, ay] = await at(".lists.todo", 20, 8);
  const [bx, by] = await at(".lists.done", 40, 60);
  const touch = (type, x, y) => send("Input.dispatchTouchEvent", { type, touchPoints: type === "touchEnd" ? [] : [{ x, y, id: 1 }] });
  await touch("touchStart", ax, ay);
  await frames();
  for (let k = 1; k <= 8; k++) { await touch("touchMove", ax + (bx - ax) * k / 8, ay + (by - ay) * k / 8); await frames(); }
  await touch("touchEnd");
  await frames();
  const l = await lists();
  expect("a drag by touch moves a task to the other list", l === "{{Water the plants} {Book the tickets}} {{Write the report} {Call the bank}}", l);
  await send("Emulation.setTouchEmulationEnabled", { enabled: false });
}
const starts = await value("window.dragStarts");
expect("a drag on the canvas makes no HTML drag", starts === 0, starts);

// 3 and 4. Drops from outside the page.
const drop = async (data) => {
  const [x, y] = await at(".box", 30, 20);
  for (const type of ["dragEnter", "dragOver"]) await send("Input.dispatchDragEvent", { type, x, y, data });
  await frames();
  const lit = await tcl(".box cget -background");
  await send("Input.dispatchDragEvent", { type: "drop", x, y, data });
  for (let i = 0; i < 20; i++) await frames();
  return lit;
};
{
  const lit = await drop({ items: [{ mimeType: "text/plain", data: "Hello from another page" }], dragOperationsMask: 1 });
  expect("a drag of text from outside lights the box", lit === highlight, lit);
  const t = await tcl(".box cget -text");
  expect("a drop of text from outside gives <<Drop:DND_Text>>", t === "Text: Hello from another page", t);
}
{
  const size = readFileSync(dropFile).length;
  const name = dropFile.split("/").pop();
  await tcl("bind .box <<Drop>> {+set ::got %D}");
  await drop({ items: [], files: [dropFile], dragOperationsMask: 1 });
  const t = await tcl(".box cget -text");
  expect("a drop of a file gives its name and its size from ztk::dnd read", t === `${name}: ${size} bytes`, t);
  const text = await tcl("ztk::dnd read [lindex $::got 0]");
  expect("ztk::dnd read gives the content of the dropped file", text === readFileSync(dropFile, "latin1"), text);
  const other = await tcl("catch {ztk::dnd read /etc/hostname}");
  expect("ztk::dnd read gives an error for a path that is not part of a drop", other === "1", other);
}
// ZTK_DND_SHOT=FILE.png writes a screenshot of the page at the end.
if (process.env.ZTK_DND_SHOT) {
  const shot = await send("Page.captureScreenshot", { format: "png" });
  writeFileSync(process.env.ZTK_DND_SHOT, Buffer.from(shot.result.data, "base64"));
}
clearTimeout(timer);
const gone = new Promise((res) => child.once("exit", res));
child.kill();
await gone;
process.exit(ok ? 0 : 1);
