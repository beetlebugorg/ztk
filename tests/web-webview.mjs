// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Checks the engine of ztk::webview in the web build (src/webview/web.zig)
// in a headless Chromium, with tests/web-webview.html: a web view of
// -html under a frame of 40 pixels.
//
// 1. The iframe of the view is at the content box of the widget.
// 2. The page loads, and <<WebviewLoaded>> and <<WebviewTitle>> come.
// 3. A click in the page runs ztk.call, whose answer comes from `bind`,
//    and ztk.emit runs the command of `on`.
// 4. `eval -command` gives the value of a script of the page.
// 5. The iframe hides with `pack forget`, comes back with `pack`, and
//    goes with `destroy`.
//
// Use: node tests/web-webview.mjs <browser> <profile dir> <url of web-webview.html> [flag ...]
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

const tcl = (script) => value(`window.app.eval(${JSON.stringify(script)})`);
const until = async (expression, ms = 10000) => {
  let v;
  for (let i = 0; i < ms / 100 && !(v = await value(expression)); i++) await wait(100);
  return v;
};
const frameBox = `(() => { const f = document.querySelector("[data-ztk-webviews] iframe"); if (!f) return null;
  const r = f.getBoundingClientRect(), c = window.app.canvas.getBoundingClientRect();
  return { x: r.left - c.left, y: r.top - c.top, w: r.width, h: r.height, shown: getComputedStyle(f).display !== "none" }; })()`;

const { result: { targetId } } = await send("Target.createTarget", { url: "about:blank" });
session = (await send("Target.attachToTarget", { targetId, flatten: true })).result.sessionId;
await send("Emulation.setDeviceMetricsOverride", { width: 600, height: 400, deviceScaleFactor: 1, mobile: false });
await send("Page.navigate", { url: `${url}?renderer=cpu` });
const ready = await until("window.ready", 30000);
expect("the app starts", ready?.ok === true, ready);
if (ready?.ok) {
  const loaded = await until(`(() => { const r = window.app.eval("set ::log"); return /loaded=about:srcdoc/.test(r.result ?? r) && /title=first/.test(r.result ?? r) ? r : null; })()`);
  expect("the page loads, with <<WebviewLoaded>> and <<WebviewTitle>>", !!loaded, await tcl("set ::log"));
  // The canvas can show the window at another size: q is its CSS pixels in one pixel of the window.
  const box = await value(frameBox);
  const want = await value(`(() => {
    const q = window.app.canvas.getBoundingClientRect().width / Number(window.app.eval("winfo width .").result);
    const g = window.app.eval("list [winfo x .w] [winfo y .w] [winfo width .w] [winfo height .w]").result.split(" ").map(Number);
    return { x: g[0] * q, y: g[1] * q, w: g[2] * q, h: g[3] * q };
  })()`);
  const near = (a, b) => Math.abs(a - b) < 0.5;
  expect("the iframe is at the content box of the widget", box && box.shown && near(box.x, want.x) && near(box.y, want.y) && near(box.w, want.w) && near(box.h, want.h), { box, want });
  // The page gets the click after two frames of the browser, when the
  // iframe has its place and the page has its layout.
  await value("new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r)))");
  await wait(300);
  const c = await value(`(() => { const r = document.querySelector("[data-ztk-webviews] iframe").getBoundingClientRect(); return [r.left + r.width / 2, r.top + r.height / 2]; })()`);
  for (const type of ["mousePressed", "mouseReleased"]) {
    await send("Input.dispatchMouseEvent", { type, x: c[0], y: c[1], button: "left", clickCount: 1 });
  }
  const called = await until(`(() => { const r = window.app.eval("set ::log"); return /title=\\S*sum 5/.test(r.result ?? r) && /done=5/.test(r.result ?? r) ? r : null; })()`);
  expect("a click runs ztk.call and ztk.emit", !!called, await tcl("set ::log"));
  await tcl(".w eval -command {apply {{v} {set ::ev $v}}} {6 * 7}");
  const ev = await until(`(() => { const r = window.app.eval("info exists ::ev"); return (r.result ?? r) === "1"; })()`);
  expect("eval -command gives the value of the page", ev && (await tcl("set ::ev"))?.result === "42", await tcl("set ::ev"));
  await tcl("pack forget .w");
  await wait(300);
  expect("the iframe hides with pack forget", (await value(frameBox))?.shown === false, await value(frameBox));
  await tcl("pack .w");
  await wait(300);
  expect("the iframe shows again with pack", (await value(frameBox))?.shown === true, await value(frameBox));
  await tcl("destroy .w");
  await wait(300);
  expect("the iframe goes with destroy", (await value(frameBox)) === null, await value(frameBox));
}
clearTimeout(timer);
child.kill();
process.exit(ok ? 0 : 1);
