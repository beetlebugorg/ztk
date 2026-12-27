// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Checks the keyboard of a phone in the browser (ztk#2589), in a headless
// Chromium with tests/web-keyboard.html. The page puts a stand-in in the
// place of window.visualViewport and makes it lower by 260 pixels.
//
// 1. `tk insets` gives keyboard 260 then, with one <<Insets>> event.
// 2. The same viewport again gives no second event.
// 3. The keyboard goes: 0, with one more event.
// 4. A page that a person zoomed in has a smaller viewport and no keyboard.
// 5. A canvas in a long page goes on below the window: no keyboard there.
// 6. A phone that hides the bar of the browser shows more than clientHeight.
//
// Use: node tests/web-keyboard.mjs <browser> <profile dir> <url of web-keyboard.html> [flag ...]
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
const timer = setTimeout(() => { console.log("FAIL: the test did not end in time"); child.kill(); process.exit(1); }, 60000);
let ok = true;
const expect = (what, good, got) => {
  console.log(`${good ? "ok" : "FAIL"}: ${what}${good ? "" : `: ${JSON.stringify(got)}`}`);
  ok &&= good;
};

const { result: { targetId } } = await send("Target.createTarget", { url: "about:blank" });
session = (await send("Target.attachToTarget", { targetId, flatten: true })).result.sessionId;
await send("Emulation.setDeviceMetricsOverride", { width: 390, height: 700, deviceScaleFactor: 2, mobile: true });
await send("Page.navigate", { url });
let ready = null;
for (let i = 0; i < 300 && !ready; i++) {
  await wait(100);
  ready = await value("window.ready || null");
}
if (!ready?.ok) {
  expect("the page starts", false, ready);
} else if (url.includes("early")) {
  expect("a page that opens under the keyboard knows it at once", ready.got.start === 260, ready.got);
} else {
  const g = ready.got;
  expect("no keyboard at the start", g.start === 0, g);
  expect("the keyboard covers 260 pixels of the window", g.up === 260, g);
  expect("it goes away again", g.down === 0, g);
  expect("a page that is zoomed in has no keyboard", g.zoomed === 0, g);
  expect("a canvas that gets shorter has less under the keyboard, with no event of the viewport", g.host100 === 160 && g.host260 === 0 && g.host0 === 260, g);
  expect("a canvas that goes on below the window has no keyboard there", JSON.stringify(g.long) === "[0,0,0,0]", g);
  expect("the keyboard over a long canvas covers 260 pixels, and less where its foot is higher", JSON.stringify(g.longUp) === "[260,260,60]", g);
  expect("with the bar of the browser hidden the keyboard has its whole height", JSON.stringify(g.bar) === "[0,260]", g);
  expect("one <<Insets>> event for each change", JSON.stringify(g.events) === "[260,0,260,160,0,260,0]", g);
}
clearTimeout(timer);
child.kill();
process.exit(ok ? 0 : 1);
