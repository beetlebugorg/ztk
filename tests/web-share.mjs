// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Checks the share sheet of the web build (ztk#1004) in a headless
// Chromium, through the DevTools protocol on a pipe, with a fake
// navigator.share that keeps its data. On a page of zig-out/web it
// mounts an app with ztk.js and a button that calls ztk::share::sheet:
//
// 1. `ztk::has share::sheet` gives 1, and a click on the button calls
//    navigator.share with the text and the link, while the page has the
//    activation of the click (the browser needs it).
// 2. The end of the promise gives `done` to -command.
// 3. An AbortError gives `cancelled`.
// 4. With no navigator.share, `ztk::has share::sheet` gives 0.
//
// Use: node tests/web-share.mjs <browser> <profile dir> <url of a page of zig-out/web> [flag ...]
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
  const r = await send("Runtime.evaluate", { expression, returnByValue: true, awaitPromise: true });
  if (r.result?.exceptionDetails) return { error: r.result.exceptionDetails.exception?.description ?? r.result.exceptionDetails.text };
  return r.result?.result?.value;
};
const wait = (ms) => new Promise((res) => setTimeout(res, ms));
const timer = setTimeout(() => { console.log("FAIL: the test did not end in time"); child.kill(); process.exit(1); }, 90000);
let ok = true;
const expect = (what, good, got) => {
  console.log(`${good ? "ok" : "FAIL"}: ${what}${good ? "" : `: ${JSON.stringify(got)}`}`);
  ok &&= good;
};

const { result: { targetId } } = await send("Target.createTarget", { url: "about:blank" });
session = (await send("Target.attachToTarget", { targetId, flatten: true })).result.sessionId;
await send("Page.enable");
// The fake share sheet: it keeps the data and the activation of the
// call, and ends as window.shareEnd says.
await send("Page.addScriptToEvaluateOnNewDocument", { source: `
  if (location.search.includes("noshare")) {
    delete Navigator.prototype.share;
    delete Navigator.prototype.canShare;
  } else {
    window.shareCalls = [];
    window.shareEnd = "done";
    Navigator.prototype.share = function (data) {
      window.shareCalls.push({ data, active: navigator.userActivation ? navigator.userActivation.isActive : null });
      return window.shareEnd === "abort" ? Promise.reject(new DOMException("closed", "AbortError")) : Promise.resolve();
    };
    Navigator.prototype.canShare = function () { return true; };
  }
` });
const load = async (u) => {
  await send("Page.navigate", { url: u });
  for (let i = 0; i < 100 && (await value("document.readyState")) !== "complete"; i++) await wait(100);
};
const script = `
  button .b -text Share -command {
    ztk::share::sheet show -text {Hello from ztk} -url https://example.com/a -command {lappend ::ends}
  }
  pack .b -expand 1 -fill both
`;
const mount = () => value(`import("./ztk.js").then(async (z) => {
  const el = document.createElement("div");
  el.style.cssText = "position:fixed;left:0;top:0;z-index:1000;";
  document.body.appendChild(el);
  window.app = await z.mount(el, { size: [300, 200], script: ${JSON.stringify(script)} });
  return "ok";
}).catch((e) => "error: " + e.message)`);
const tcl = (s) => value(`window.app.eval(${JSON.stringify(s)}).result`);
const click = async () => {
  const [x, y] = await value(`(() => { const r = window.app.canvas.getBoundingClientRect(); return [r.left + r.width / 2, r.top + r.height / 2]; })()`);
  for (const type of ["mousePressed", "mouseReleased"]) await send("Input.dispatchMouseEvent", { type, x, y, button: "left", clickCount: 1 });
};
const ends = async (n) => {
  for (let i = 0; i < 50; i++) {
    const e = await tcl("llength [set ::ends]");
    if (Number(e) >= n) break;
    await wait(100);
  }
  return tcl("set ::ends");
};

await load(url);
expect("an app mounts", (await mount()) === "ok");
await tcl("set ::ends {}");
expect("ztk::has share::sheet gives 1", (await tcl("ztk::has share::sheet")) === "1", await tcl("ztk::has share::sheet"));

// 1 and 2.
await click();
const got = await ends(1);
const calls = await value("window.shareCalls");
expect("a click calls navigator.share with the text and the link", calls?.length === 1 && calls[0].data.text === "Hello from ztk" && calls[0].data.url === "https://example.com/a", calls);
expect("the call has the activation of the click", calls?.[0]?.active === true, calls?.[0]);
expect("the end gives done", got === "{status done service {}}", got);

// 3.
await value(`window.shareEnd = "abort"`);
await click();
const got2 = await ends(2);
expect("an AbortError gives cancelled", got2 === "{status done service {}} {status cancelled service {}}", got2);

// 4.
await load(url + (url.includes("?") ? "&" : "?") + "noshare");
expect("an app mounts with no navigator.share", (await mount()) === "ok");
expect("ztk::has share::sheet gives 0", (await tcl("ztk::has share::sheet")) === "0", await tcl("ztk::has share::sheet"));

clearTimeout(timer);
child.kill();
process.exit(ok ? 0 : 1);
