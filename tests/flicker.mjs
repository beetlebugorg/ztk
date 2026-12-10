// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Loads a page of the site in a headless Chromium on a slow network and
// records what a person sees: each frame that the page paints (the
// screencast of the DevTools protocol), the layout shifts, the boxes of
// the pictures and of the live demos, and the sources that each picture
// loaded. It prints one JSON object; tests/flicker.py compares the frames.
// The browser runs as in tests/browser.mjs, on a pipe.
// Use: node tests/flicker.mjs <browser> <profile dir> <url> [flag ...]
// Environment:
//   ZTK_FLICKER_SCHEME=light|dark   the color scheme of the system
//   ZTK_FLICKER_THEME=auto|light|dark  the choice of the theme button
//   ZTK_FLICKER_SETTLE_MS=N  the quiet time after the load (default 3000)
//   ZTK_BROWSER_TIMEOUT_MS=N the longest run (default 90000)
import { spawn } from "node:child_process";

const [browser, profile, url, ...flags] = process.argv.slice(2);
const scheme = process.env.ZTK_FLICKER_SCHEME || "light";
const theme = process.env.ZTK_FLICKER_THEME || "auto";
const settleMs = Number(process.env.ZTK_FLICKER_SETTLE_MS || 3000);
const timeoutMs = Number(process.env.ZTK_BROWSER_TIMEOUT_MS || 90000);
const [vw, vh] = [1280, 900];

const child = spawn(browser, [
  "--headless=new", "--no-sandbox", "--remote-debugging-pipe", `--user-data-dir=${profile}`,
  "--no-first-run", "--no-default-browser-check", "--hide-scrollbars", ...flags, "about:blank",
], { stdio: ["ignore", "ignore", "ignore", "pipe", "pipe"] });
const toBrowser = child.stdio[3];
const fromBrowser = child.stdio[4];

let nextId = 1;
const waiting = new Map();
const listeners = [];
let buf = Buffer.alloc(0);
fromBrowser.on("data", (chunk) => {
  buf = Buffer.concat([buf, chunk]);
  let end;
  while ((end = buf.indexOf(0)) >= 0) {
    const msg = JSON.parse(buf.subarray(0, end).toString("utf8"));
    buf = buf.subarray(end + 1);
    if (msg.id && waiting.has(msg.id)) {
      waiting.get(msg.id)(msg);
      waiting.delete(msg.id);
    } else if (msg.method) {
      for (const f of listeners) f(msg);
    }
  }
});
const send = (method, params = {}, sessionId) => new Promise((res) => {
  const id = nextId++;
  waiting.set(id, res);
  toBrowser.write(JSON.stringify({ id, method, params, ...(sessionId ? { sessionId } : {}) }) + "\0");
});
const finish = (text) => {
  child.kill();
  process.stdout.write(text + "\n", () => process.exit(0));
};
setTimeout(() => finish(JSON.stringify({ error: "timeout" })), timeoutMs);

const { result: { targetId } } = await send("Target.createTarget", { url: "about:blank" });
const { result: { sessionId } } = await send("Target.attachToTarget", { targetId, flatten: true });
const s = (m, p) => send(m, p, sessionId);
await s("Page.enable");
await s("Network.enable");
await s("Network.setCacheDisabled", { cacheDisabled: true });
// A slow connection: 400 ms of latency and 400 kbit/s down.
await s("Network.emulateNetworkConditions", { offline: false, latency: 400, downloadThroughput: 50 * 1024, uploadThroughput: 20 * 1024 });
await s("Emulation.setDeviceMetricsOverride", { width: vw, height: vh, deviceScaleFactor: 1, mobile: false });
await s("Emulation.setEmulatedMedia", { features: [{ name: "prefers-color-scheme", value: scheme }] });
// Before each script of the page: the choice of the theme button, the
// observer of the layout shifts, and a record of each picture that loads.
await s("Page.addScriptToEvaluateOnNewDocument", { source: `
  try { ${theme === "auto" ? `localStorage.removeItem("beetlebug-theme")` : `localStorage.setItem("beetlebug-theme", ${JSON.stringify(theme)})`} } catch (e) {}
  window.__shifts = [];
  window.__loads = [];
  window.__live = {};
  // The end of the parse of the page, on the clock of the screencast.
  window.__parsed = 0;
  document.addEventListener("DOMContentLoaded", () => { window.__parsed = Date.now() / 1000; });
  new MutationObserver((rs) => {
    for (const r of rs) if (r.target.dataset && r.target.dataset.live === "1" && !window.__live[r.target.id]) window.__live[r.target.id] = Date.now() / 1000;
  }).observe(document, { attributes: true, subtree: true, attributeFilter: ["data-live"] });
  try {
    const name = (n) => !n ? "" : n.nodeType === 1 ? n.tagName.toLowerCase() + (n.id ? "#" + n.id : "") + (n.className && typeof n.className === "string" ? "." + n.className.trim().split(/\\s+/).join(".") : "") : "#text in " + name(n.parentElement);
    const rect = (r) => [Math.round(r.x), Math.round(r.y), Math.round(r.width), Math.round(r.height)].join(",");
    new PerformanceObserver((l) => { for (const e of l.getEntries()) window.__shifts.push({ value: e.value, t: e.startTime, hadInput: e.hadRecentInput,
      sources: (e.sources || []).map((x) => name(x.node) + " " + rect(x.previousRect) + " -> " + rect(x.currentRect)) }); })
      .observe({ type: "layout-shift", buffered: true });
  } catch (e) {}
  document.addEventListener("load", (e) => {
    const t = e.target;
    // \`at\`: the time of the screencast (seconds since 1970).
    if (t && t.tagName === "IMG") window.__loads.push({ src: t.currentSrc, t: performance.now(), at: Date.now() / 1000 });
  }, true);
` });

const frames = [];
listeners.push((msg) => {
  if (msg.method !== "Page.screencastFrame" || msg.sessionId !== sessionId) return;
  frames.push({ t: msg.params.metadata.timestamp, png: msg.params.data });
  send("Page.screencastFrameAck", { sessionId: msg.params.sessionId }, sessionId);
});
let loaded = false;
listeners.push((msg) => { if (msg.method === "Page.loadEventFired") loaded = true; });

await s("Page.startScreencast", { format: "png", everyNthFrame: 1, maxWidth: vw, maxHeight: vh });
await s("Page.navigate", { url });
while (!loaded) await new Promise((r) => setTimeout(r, 50));
// The quiet time: lazy pictures and fonts come after the load.
// At most 15 s: a live demo with a blinking cursor paints on and on.
const settle = async () => {
  let last = frames.length;
  let quiet = 0;
  for (let waited = 0; quiet < settleMs && waited < 15000; waited += 250) {
    await new Promise((r) => setTimeout(r, 250));
    quiet = frames.length === last ? quiet + 250 : 0;
    last = frames.length;
  }
};
await settle();
// The web build of a live demo is large: the rest of the run has a fast
// network, so each demo in view goes live and its canvas replaces its
// poster while the screencast records.
await s("Network.emulateNetworkConditions", { offline: false, latency: 0, downloadThroughput: -1, uploadThroughput: -1 });
const liveNow = async () => (await s("Runtime.evaluate", { returnByValue: true, expression:
  `[...document.querySelectorAll(".live-demo")].filter((f) => { const r = f.getBoundingClientRect(); return r.bottom > 0 && r.top < innerHeight; })
     .every((f) => f.dataset.live === "1" || !f.querySelector(".ld-err").hidden)` })).result.result.value;
// At most 30 s: a demo that does not go live is a failure of the result.
for (let k = 0; k < 120 && !(await liveNow()); k++) await new Promise((r) => setTimeout(r, 250));
await settle();
await s("Page.stopScreencast");
const shot = await s("Page.captureScreenshot", { format: "png" });
const facts = await s("Runtime.evaluate", { returnByValue: true, expression: `(() => {
  const boxes = [];
  // A picture of the page, and the frame of each live demo, with the
  // time (Date.now() / 1000, as the screencast) when its demo went live.
  for (const el of document.querySelectorAll("picture img, .live-demo .ld-frame")) {
    const fig = el.closest(".live-demo");
    if (el.tagName === "IMG" && fig) continue;
    const r = el.getBoundingClientRect();
    if (r.width < 8 || r.height < 8 || r.bottom <= 0 || r.top >= innerHeight) continue;
    boxes.push({ kind: el.tagName === "IMG" ? "picture" : "demo " + fig.id,
      x: Math.max(0, r.left), y: Math.max(0, r.top), w: Math.min(r.right, innerWidth) - Math.max(0, r.left), h: Math.min(r.bottom, innerHeight) - Math.max(0, r.top),
      src: el.currentSrc || "", live: fig ? window.__live[fig.id] || 0 : 0 });
  }
  const demos = [...document.querySelectorAll(".live-demo")].filter((f) => { const r = f.getBoundingClientRect(); return r.bottom > 0 && r.top < innerHeight; })
    .map((f) => ({ id: f.id, live: f.dataset.live || "", error: f.querySelector(".ld-err").hidden ? "" : f.querySelector(".ld-err").textContent.split("\\n")[0] }));
  return { boxes, demos, shifts: window.__shifts, loads: window.__loads, parsed: window.__parsed, theme: document.documentElement.dataset.theme || "auto" };
})()` });
finish(JSON.stringify({ url, scheme, theme, frames, final: shot.result.data, ...facts.result.result.value }));
