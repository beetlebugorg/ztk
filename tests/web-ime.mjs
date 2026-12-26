// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Checks the input method in the browser, in a headless Chromium with
// tests/web-ime.html: CDP Input.imeSetComposition and Input.insertText
// act as an input method on the field of the entry in the page.
//
// 1. The field of the entry (ztk#1224) sits at the insert cursor during
//    a composition, so the window of the candidates opens there.
// 2. A composition shows in the entry before the commit (the entry
//    draws more ink), and its text is not yet in the entry.
// 3. The commit puts the text in the entry, at the insert cursor.
//
// Use: node tests/web-ime.mjs <browser> <profile dir> <url of web-ime.html> [flag ...]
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

// The count of dark pixels of the entry, through a 2D copy of the canvas.
const inkOf = () => value(`(() => {
  const app = window.app;
  app.redraw();
  const ask = (s) => app.eval(s).result;
  const [x, y, w, h] = ["rootx", "rooty", "width", "height"].map((k) => Number(ask("winfo " + k + " .e")));
  const c = app.canvas, r = c.getBoundingClientRect();
  const k = c.width / r.width;
  const t = document.createElement("canvas"); t.width = c.width; t.height = c.height;
  const g = t.getContext("2d", { willReadFrequently: true });
  g.drawImage(c, 0, 0);
  const px = g.getImageData(Math.round(x * k) + 4, Math.round(y * k) + 4, Math.round(w * k) - 8, Math.round(h * k) - 8).data;
  let n = 0;
  for (let i = 0; i < px.length; i += 4) if (px[i] + px[i + 1] + px[i + 2] < 300) n++;
  return n;
})()`);
const tick = async () => { await value("window.app.frame?.(performance.now())"); await wait(150); };

const { result: { targetId } } = await send("Target.createTarget", { url: "about:blank" });
session = (await send("Target.attachToTarget", { targetId, flatten: true })).result.sessionId;
await send("Emulation.setDeviceMetricsOverride", { width: 600, height: 300, deviceScaleFactor: 1, mobile: false });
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
  await value(`document.querySelector("textarea").focus()`);
  await tick();
  const before = await inkOf();
  await send("Input.imeSetComposition", { text: "にほん", selectionStart: 3, selectionEnd: 3 });
  await tick();
  const during = await inkOf();
  // The candidates open at the start of the composition.
  const place = await value(`(() => {
    const ta = document.activeElement.getBoundingClientRect();
    const ask = (s) => window.app.eval(s).result;
    const [ex, ey] = [Number(ask("winfo rootx .e")), Number(ask("winfo rooty .e"))];
    const [bx, by] = ask(".e bbox insert").split(" ").map(Number);
    const r = window.app.canvas.getBoundingClientRect();
    return { dx: ta.left - (r.left + ex + bx), dy: ta.top - (r.top + ey + by) };
  })()`);
  expect(`${ready.renderer}: the field is at the insert cursor`, Math.abs(place.dx) <= 2 && Math.abs(place.dy) <= 2, place);
  const text = await value(`window.app.eval(".e get").result`);
  expect(`${ready.renderer}: the composition shows in the entry`, during > before + 30 && text === "ab", { before, during, text });
  await send("Input.insertText", { text: "日本" });
  await tick();
  const after = await value(`window.app.eval(".e get").result`);
  expect(`${ready.renderer}: the commit puts the text in the entry`, after === "ab日本", after);
  // A space between Hangul words has the width of a space of the font
  // (ztk#1884): the font of the browser for Hangul does not take it.
  const space = await value(`(() => {
    const m = (s) => Number(window.app.eval("font measure {TkDefaultFont 24} {" + s + "}").result);
    return { gap: m("한 글") - m("한글"), space: m("a b") - m("ab") };
  })()`);
  expect(`${ready.renderer}: a space after Hangul is a space of the font`, Math.abs(space.gap - space.space) <= 1, space);
}
clearTimeout(timer);
child.kill();
process.exit(ok ? 0 : 1);
