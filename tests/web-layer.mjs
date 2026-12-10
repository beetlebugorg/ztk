// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Checks the option `transparent` of ztk.mount in a headless Chromium,
// with tests/web-layer.html: a ztk layer over the whole page, with a
// clear toplevel (the style `Ztk { background: transparent; }`) and
// `pointer-events: none` on its canvas. For each renderer that the
// browser has (WebGPU, WebGL 2, CPU):
//
// 1. The canvas is clear where the app draws nothing, so the page shows.
// 2. The canvas is opaque where the app draws (an oval).
// 3. A click on a link of the page under the layer reaches the link.
//
// Use: node tests/web-layer.mjs <browser> <profile dir> <url of web-layer.html> [flag ...]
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
const value = async (expression) => {
  const r = (await send("Runtime.evaluate", { expression, returnByValue: true, awaitPromise: true })).result;
  if (r?.exceptionDetails) console.log(`error: ${r.exceptionDetails.exception?.description ?? r.exceptionDetails.text}`.split("\n")[0]);
  return r?.result?.value;
};
const wait = (ms) => new Promise((res) => setTimeout(res, ms));
const timer = setTimeout(() => { console.log("FAIL: the test did not end in time"); child.kill(); process.exit(1); }, 120000);
let ok = true;
const expect = (what, good, got) => {
  console.log(`${good ? "ok" : "FAIL"}: ${what}${good ? "" : `: ${JSON.stringify(got)}`}`);
  ok &&= good;
};

// The alpha of the canvas at a point of the page, read through a 2D copy.
// A WebGPU canvas drops its texture after the browser shows it, so the
// app draws again in the same task as the copy.
const alphaAt = (x, y) => value(`(() => {
  window.app.redraw();
  const c = window.app.canvas, r = c.getBoundingClientRect();
  const k = c.width / r.width;
  const t = document.createElement("canvas"); t.width = c.width; t.height = c.height;
  const g = t.getContext("2d", { willReadFrequently: true });
  g.drawImage(c, 0, 0);
  return g.getImageData(Math.round((${x} - r.left) * k), Math.round((${y} - r.top) * k), 1, 1).data[3];
})()`);

const { result: { targetId } } = await send("Target.createTarget", { url: "about:blank" });
session = (await send("Target.attachToTarget", { targetId, flatten: true })).result.sessionId;
await send("Emulation.setDeviceMetricsOverride", { width: 600, height: 400, deviceScaleFactor: 1, mobile: false });
for (const renderer of ["webgpu", "webgl2", "cpu"]) {
  await send("Page.navigate", { url: `${url}?renderer=${renderer}` });
  let ready;
  for (let i = 0; i < 150 && !(ready = await value("window.ready")); i++) await wait(200);
  if (!ready?.ok && renderer === "webgpu") { console.log(`skip: ${renderer}: ${ready?.error ?? "no result"}`); continue; }
  expect(`${renderer}: the layer starts`, ready?.ok === true, ready);
  if (!ready?.ok) continue;
  for (let i = 0; i < 50 && Number(await value("window.app.exports.ztk_frames()")) < 2; i++) await wait(100);
  await wait(300);
  const clear = await alphaAt(100, 350);
  expect(`${renderer}: the canvas is clear where the app draws nothing (alpha ${clear})`, clear === 0, clear);
  const drawn = await alphaAt(250, 250);
  expect(`${renderer}: the canvas is opaque where the app draws (alpha ${drawn})`, drawn === 255, drawn);
  const box = await value(`(() => { const r = document.getElementById("link").getBoundingClientRect(); return [r.left + r.width / 2, r.top + r.height / 2]; })()`);
  for (const type of ["mousePressed", "mouseReleased"]) {
    await send("Input.dispatchMouseEvent", { type, x: box[0], y: box[1], button: "left", clickCount: 1 });
  }
  await wait(100);
  const clicked = await value("window.clicked || 0");
  expect(`${renderer}: a click on a link under the layer reaches the link`, clicked === 1, clicked);
}
clearTimeout(timer);
child.kill();
process.exit(ok ? 0 : 1);
