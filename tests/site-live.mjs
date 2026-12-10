// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Checks the live widgets of the search panel of a site build with the
// web build (tools/site.tcl OUT after `zig build wasm`, ztk#1404) in a
// headless Chromium: the panel runs in play/ztk.wasm and loads no
// ztcl-host.wasm, the cells of the widget strip get pictures of
// ztk::snapshot, the pane of a widget has a live window over its
// picture, a click and a key reach the live widget, "Run it here" runs
// its example in a live window, and the page logs no error. With a
// folder, it writes the pictures live-ztk-*.png at 1280 and 390 pixels.
//
// Use: node tests/site-live.mjs <browser> <profile dir> <url of the site root> [shots folder]
import { spawn } from "node:child_process";
import { writeFileSync } from "node:fs";

const [browser, profile, root, shots] = process.argv.slice(2);
const child = spawn(browser, [
  "--headless=new", "--no-sandbox", "--remote-debugging-pipe", `--user-data-dir=${profile}`,
  "--no-first-run", "--no-default-browser-check", "--enable-unsafe-swiftshader", "about:blank",
], { stdio: ["ignore", "ignore", "ignore", "pipe", "pipe"] });
const toBrowser = child.stdio[3];
let nextId = 1;
const waiting = new Map();
const events = [];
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
    } else if (msg.method) events.push(msg);
  }
});
let session;
const send = (method, params = {}) => new Promise((res) => {
  const id = nextId++;
  waiting.set(id, res);
  toBrowser.write(JSON.stringify({ id, method, params, ...(session ? { sessionId: session } : {}) }) + "\0");
});
const js = async (expr) => (await send("Runtime.evaluate", { expression: expr, awaitPromise: true, returnByValue: true })).result?.result?.value;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const until = async (expr, ms = 30000) => {
  for (const t0 = Date.now(); Date.now() - t0 < ms; await sleep(100)) if (await js(expr)) return true;
  return false;
};
let failed = 0;
const check = (ok, what) => {
  console.log(`${ok ? "ok" : "FAIL"} ${what}`);
  if (!ok) failed++;
};

const t = await send("Target.createTarget", { url: "about:blank" });
session = (await send("Target.attachToTarget", { targetId: t.result.targetId, flatten: true })).result.sessionId;
await send("Runtime.enable");
await send("Network.enable");
await send("Page.enable");
const errors = () => events.filter((e) => (e.method === "Runtime.consoleAPICalled" && e.params.type === "error") || e.method === "Runtime.exceptionThrown")
  .map((e) => JSON.stringify(e.params.args?.map((a) => a.value) ?? e.params.exceptionDetails?.exception?.description ?? e.params).slice(0, 300));
const requested = (re) => events.some((e) => e.method === "Network.requestWillBeSent" && re.test(e.params.request.url));
const shot = async (name) => {
  if (!shots) return;
  const r = await send("Page.captureScreenshot", { format: "png" });
  writeFileSync(`${shots}/live-ztk-${name}.png`, Buffer.from(r.result.data, "base64"));
};

for (const [w, h] of [[1280, 900], [390, 844]]) {
  events.length = 0;
  await send("Emulation.setDeviceMetricsOverride", { width: w, height: h, deviceScaleFactor: w < 600 ? 3 : 1, mobile: w < 600 });
  // The search page of a query with widgets.
  await send("Page.navigate", { url: new URL("search/?q=button", root).href });
  check(await until(`document.documentElement.dataset.fmReady === "1"`), `${w}: the panel starts`);
  check(await js(`!!document.querySelector('meta[name="fm-ztk"]')`), `${w}: the page names the web build`);
  check(await until(`[...document.querySelectorAll(".fm-strip .ztk-cell img")].some((i) => i.src.startsWith("data:image/png"))`),
    `${w}: a cell of the strip has a picture of ztk::snapshot`);
  // A click on the cell of the first widget opens its pane, also on a
  // narrow screen, where the pane folds below the result.
  await js(`document.querySelector(".fm-strip .ztk-cell")?.click()`);
  check(await until(`!!document.querySelector('.ztk-live-look .fm-live[data-fm-live-state="1"] canvas')`), `${w}: the pane has a live window of the widget`);
  check(await until(`!!document.querySelector('.fm-run-live .fm-live[data-fm-live-state="1"]')`), `${w}: "Run it here" runs in a live window`);
  const out = await js(`document.querySelector(".fm-run-out")?.textContent ?? ""`);
  check(!/^error/m.test(out), `${w}: the run gives no error: ${out.slice(0, 80)}`);
  check(!requested(/ztcl-host\.wasm/), `${w}: no ztcl-host.wasm`);
  // A click on the live widget gives it the keys.
  await js(`document.querySelector('.ztk-live-look')?.scrollIntoView({block: "center"})`);
  await sleep(300);
  const pos = await js(`(() => { const c = document.querySelector('.ztk-live-look .fm-live canvas'); if (!c) return [0, 0]; const r = c.getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2]; })()`);
  for (const type of ["mousePressed", "mouseReleased"]) await send("Input.dispatchMouseEvent", { type, x: pos[0], y: pos[1], button: "left", clickCount: 1 });
  await sleep(200);
  check(await js(`!!document.activeElement?.closest(".fm-live")`), `${w}: a click gives the keys to the live window`);
  await send("Runtime.evaluate", { expression: `document.querySelector(".fm-strip")?.scrollIntoView({block: "start"})` });
  await sleep(300);
  await shot(`strip-${w}`);
  await send("Runtime.evaluate", { expression: `document.querySelector(".fm-run-live")?.scrollIntoView({block: "center"})` });
  await sleep(300);
  await shot(`run-${w}`);
  const errs = errors();
  check(errs.length === 0, `${w}: no error in the console ${errs.join(" | ")}`);
}
child.kill();
console.log(failed ? `site-live: ${failed} failed` : "site-live: ok");
process.exit(failed ? 1 : 0);
