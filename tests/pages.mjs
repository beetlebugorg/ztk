// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Checks the pages of the built site in a headless Chromium. It drives
// the browser through the DevTools protocol on a pipe
// (--remote-debugging-pipe): each JSON message ends with a zero byte.
//
// Mode "fonts": it opens each page at 1280x800. The body must use the
// font stack of the site (its first family is Inter), the Inter face must
// load (from the computer or from assets/fonts/), and no request to the
// same site may fail (a status of 400 or more, or a failed load).
//
// Mode "fit": it opens the playground with each example of its picker at
// each window size. The preview pane must show the whole window of the
// script: the CSS box of the canvas (with its scale) is inside the box of
// the pane, the canvas is at least the size of "." (winfo width and
// height), and the page has no horizontal scroll. The report also gives
// the requested size of "." (a script can set a smaller wm geometry). With a
// folder as the last argument, it saves a picture of each page there.
//
// In mode "fonts", SITE_JOBS=N opens N pages at the same time, each in a
// browser context of its own (ztk#1087). The lines keep the order of the
// paths.
//
// Use: node tests/pages.mjs <browser> <profile dir> <base URL> fonts PATH...
//      node tests/pages.mjs <browser> <profile dir> <base URL> fit WxH[,WxH...] [picture folder]
// Exit status: 0 pass, 1 fail.
import { spawn } from "node:child_process";
import { writeFileSync, mkdirSync } from "node:fs";

const [browser, profile, base, mode, ...rest] = process.argv.slice(2);
const child = spawn(browser, [
  "--headless=new", "--no-sandbox", "--remote-debugging-pipe", `--user-data-dir=${profile}`,
  "--no-first-run", "--no-default-browser-check", "--use-angle=swiftshader", "--enable-unsafe-swiftshader", "about:blank",
], { stdio: ["ignore", "ignore", "ignore", "pipe", "pipe"] });
let nextId = 1;
let buf = Buffer.alloc(0);
const waiting = new Map();
// The state of each tab, by its session: the failed requests and the URL
// of each request.
const tabs = new Map();
child.stdio[4].on("data", (chunk) => {
  buf = Buffer.concat([buf, chunk]);
  let end;
  while ((end = buf.indexOf(0)) >= 0) {
    const msg = JSON.parse(buf.subarray(0, end).toString("utf8"));
    buf = buf.subarray(end + 1);
    if (msg.id && waiting.has(msg.id)) { waiting.get(msg.id)(msg); waiting.delete(msg.id); }
    const t = tabs.get(msg.sessionId);
    if (!t) continue;
    if (msg.method === "Network.requestWillBeSent") t.urls.set(msg.params.requestId, msg.params.request.url);
    if (msg.method === "Network.responseReceived" && msg.params.response.status >= 400) t.failed.push(`${msg.params.response.status} ${msg.params.response.url}`);
    if (msg.method === "Network.loadingFailed" && !msg.params.canceled) t.failed.push(`${msg.params.errorText} ${t.urls.get(msg.params.requestId)}`);
  }
});
const send = (method, params = {}, sessionId) => new Promise((done) => {
  const id = nextId++;
  waiting.set(id, done);
  child.stdio[3].write(JSON.stringify({ id, method, params, sessionId }) + "\0");
});
const sleep = (ms) => new Promise((done) => setTimeout(done, ms));
const timer = setTimeout(() => { console.log("FAIL: pages: timeout"); child.kill(); process.exit(1); }, 1500000);

const origin = new URL(base).origin;
// A tab in a new browser context, with the cache off.
const newTab = async () => {
  const { browserContextId } = (await send("Target.createBrowserContext", {})).result;
  const target = await send("Target.createTarget", { url: "about:blank", browserContextId });
  const session = (await send("Target.attachToTarget", { targetId: target.result.targetId, flatten: true })).result.sessionId;
  const t = { session, failed: [], urls: new Map() };
  tabs.set(session, t);
  t.run = async (expression) => (await send("Runtime.evaluate", { expression, returnByValue: true, awaitPromise: true }, session)).result.result?.value;
  t.size = (w, h) => send("Emulation.setDeviceMetricsOverride", { width: w, height: h, deviceScaleFactor: 1, mobile: w < 500 }, session);
  t.open = async (path, ready) => {
    t.failed.length = 0;
    await send("Page.navigate", { url: new URL(path, base).href }, session);
    for (let i = 0; i < 300; i++) {
      await sleep(100);
      if (await t.run(ready)) break;
    }
    await sleep(500);
    return t.failed.filter((f) => f.includes(origin));
  };
  await send("Page.enable", {}, session);
  await send("Network.enable", {}, session);
  await send("Network.setCacheDisabled", { cacheDisabled: true }, session);
  return t;
};
let fail = 0;

if (mode === "fonts") {
  const jobs = Math.max(1, Number(process.env.SITE_JOBS) || 1);
  const lines = [];
  let next = 0;
  const worker = async () => {
    const t = await newTab();
    await t.size(1280, 800);
    while (next < rest.length) {
      const i = next++;
      lines[i] = await fontLine(t, rest[i]);
    }
  };
  await Promise.all(Array.from({ length: Math.min(jobs, rest.length) }, worker));
  for (const l of lines) console.log(l);
} else if (mode === "fit") {
  const t = await newTab();
  const { run, size, open } = t;
  const session = t.session;
  const dir = rest[1];
  if (dir) mkdirSync(dir, { recursive: true });
  for (const win of rest[0].split(",")) {
    const [w, h] = win.split("x").map(Number);
    await size(w, h);
    await open("play/index.html", `!!window.ztkResult`);
    const names = await run(`[...document.getElementById("pick").options].map((o) => o.value)`);
    for (const name of names) {
      const bad = await open(`play/index.html?example=${name}`, `!!window.ztkResult`);
      const r = await run(`(() => {
        const c = window.ztk.canvas, st = document.querySelector(".stage");
        const cr = c.getBoundingClientRect(), sr = st.getBoundingClientRect();
        const req = window.ztk.eval("list [winfo reqwidth .] [winfo reqheight .]").result.split(" ").map(Number);
        const size = window.ztk.eval("list [winfo width .] [winfo height .]").result.split(" ").map(Number);
        return { canvas: [cr.left, cr.top, cr.right, cr.bottom], stage: [sr.left + st.clientLeft, sr.top + st.clientTop, sr.left + st.clientLeft + st.clientWidth, sr.top + st.clientTop + st.clientHeight],
          layout: [c.offsetWidth, c.offsetHeight], req, size, scroll: document.documentElement.scrollWidth > innerWidth };
      })()`);
      const [cl, ct, cr, cb] = r.canvas, [sl, stp, sr, sb] = r.stage;
      const inside = cl >= sl - 1 && ct >= stp - 1 && cr <= sr + 1 && cb <= sb + 1;
      const full = r.layout[0] >= r.size[0] - 1 && r.layout[1] >= r.size[1] - 1;
      const ok = inside && full && !r.scroll && bad.length === 0;
      if (!ok) fail = 1;
      const scale = (cr - cl) / r.layout[0];
      console.log(`${ok ? "ok" : "FAIL"} ${win} ${name}: window ${r.size.join("x")} (requested ${r.req.join("x")}), shown at scale ${scale.toFixed(2)}${inside ? "" : ", cut by the pane"}${full ? "" : ", canvas smaller than the window"}${r.scroll ? ", page scrolls sideways" : ""}${bad.length ? ", failed requests: " + bad.join("; ") : ""}`);
      if (dir) {
        const shot = await send("Page.captureScreenshot", { format: "png" }, session);
        writeFileSync(`${dir}/${name}-${win}.png`, Buffer.from(shot.result.data, "base64"));
      }
    }
  }
}

// The line of the fonts of one page.
async function fontLine(t, path) {
  const bad = await t.open(path, `document.readyState === "complete"`);
  const r = await t.run(`document.fonts.ready.then(() => ({
    font: getComputedStyle(document.body).fontFamily,
    inter: [...document.fonts].some((f) => f.family.replace(/"/g, "") === "Inter" && f.status === "loaded"),
  }))`);
  const first = r.font.split(",")[0].replace(/"/g, "").trim();
  const ok = first === "Inter" && r.inter && bad.length === 0;
  if (!ok) fail = 1;
  return `${ok ? "ok" : "FAIL"} ${path}: body font ${first}${r.inter ? ", Inter loaded" : ", Inter not loaded"}${bad.length ? ", failed requests: " + bad.join("; ") : ""}`;
}
clearTimeout(timer);
child.kill();
process.exit(fail);
