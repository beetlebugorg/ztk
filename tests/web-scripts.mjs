// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Checks the fonts of the browser for text that the built-in fonts lack
// (src/platform/webtext.zig), in a headless Chromium with
// tests/web-scripts.html, for each renderer that the browser has:
//
// 1. Two Hangul syllables draw two different images, where the box of
//    a missing glyph is the same for both.
// 2. An emoji draws in color.
// 3. A line of Latin with a Hangul syllable is wider than the Latin
//    alone, and Arabic and Devanagari have a width.
//
// Use: node tests/web-scripts.mjs <browser> <profile dir> <url of web-scripts.html> [flag ...]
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

// The pixels of a widget, read through a 2D copy of the canvas, as an
// array of RGBA bytes.
const pixelsOf = (w) => value(`(() => {
  const app = window.app;
  app.redraw();
  const ask = (s) => app.eval(s).result;
  const [x, y, ww, hh] = ["rootx", "rooty", "width", "height"].map((k) => Number(ask("winfo " + k + " ${w}")));
  const c = app.canvas, r = c.getBoundingClientRect();
  const k = c.width / r.width;
  const t = document.createElement("canvas"); t.width = c.width; t.height = c.height;
  const g = t.getContext("2d", { willReadFrequently: true });
  g.drawImage(c, 0, 0);
  return Array.from(g.getImageData(Math.round(x * k), Math.round(y * k), Math.max(1, Math.round(ww * k)), Math.max(1, Math.round(hh * k))).data);
})()`);
const measure = (text) => value(`Number(window.app.eval("font measure {TkDefaultFont 24} {${text}}").result)`);

const { result: { targetId } } = await send("Target.createTarget", { url: "about:blank" });
session = (await send("Target.attachToTarget", { targetId, flatten: true })).result.sessionId;
await send("Emulation.setDeviceMetricsOverride", { width: 600, height: 400, deviceScaleFactor: 1, mobile: false });
await send("Runtime.enable");
for (const renderer of ["webgl2", "cpu"]) {
  await send("Page.navigate", { url: `${url}?renderer=${renderer}` });
  let ready = null;
  for (let i = 0; i < 200 && !ready; i++) {
    await wait(100);
    ready = await value("window.ready || null");
  }
  if (!ready?.ok) {
    expect(`${renderer}: the page starts`, false, ready);
    continue;
  }
  await wait(300);
  const han = await pixelsOf(".han");
  const guk = await pixelsOf(".guk");
  const same = han.length === guk.length && han.every((v, i) => v === guk[i]);
  const ink = (px) => px.some((v, i) => i % 4 !== 3 && v < 128);
  expect(`${ready.renderer}: 한 and 국 draw two different images`, ink(han) && ink(guk) && !same, { han: ink(han), guk: ink(guk), same });
  const smile = await pixelsOf(".smile");
  let colored = 0;
  for (let i = 0; i < smile.length; i += 4) if (Math.max(smile[i], smile[i + 1], smile[i + 2]) - Math.min(smile[i], smile[i + 1], smile[i + 2]) > 60) colored++;
  expect(`${ready.renderer}: the emoji is in color`, colored > 20, colored);
  const [abc, mixed, arabic, hindi] = [await measure("abc"), await measure("ab 한c"), await measure("مرحبا"), await measure("नमस्ते")];
  expect(`${ready.renderer}: a Hangul syllable widens a Latin line`, mixed > abc + 15, { abc, mixed });
  expect(`${ready.renderer}: Arabic and Devanagari have a width`, arabic > 20 && hindi > 20, { arabic, hindi });
}
clearTimeout(timer);
child.kill();
process.exit(ok ? 0 : 1);
