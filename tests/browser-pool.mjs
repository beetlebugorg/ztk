// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Runs many cases of tests/browser.mjs in one headless Chromium, several
// at the same time (ztk#1087). Each case opens a page and writes the text
// of the element with the id "result", as tests/browser.mjs prints it,
// to its own file. A page with no result before the limit of its case
// gives "{}".
//
// The cases file has one JSON object on each line:
//   {"out": FILE, "url": URL, "viewport": "WxHxR", "window": "W,H",
//    "timeoutMs": N, "flags": [FLAG ...]}
// Only "out" and "url" are needed. The cases with the same flags share
// one browser, which starts at the first of them. Each case gets a new
// browser context (Target.createBrowserContext), with its own storage as
// a new profile has, and a new target in it with the window size and the
// viewport of the case. A case that passes its limit ends alone: its
// context closes and the browser stays up for the other cases.
//
// The browser runs as in tests/browser.mjs, on a pipe: the messages are
// JSON, each one ends with a zero byte, and the browser reads them on
// fd 3 and writes on fd 4.
//
// Use: node tests/browser-pool.mjs <browser> <profile dir> <jobs> <cases file>
// The status is 0 when each case wrote its file, and 1 after an error
// of the browser.
import { spawn } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";

const [browser, profile, jobsText, casesFile] = process.argv.slice(2);
const jobs = Math.max(1, Number(jobsText) || 1);
const cases = readFileSync(casesFile, "utf8").split("\n").filter((l) => l.trim()).map((l) => JSON.parse(l));

// One browser for each set of flags.
const browsers = new Map();
function browserFor(flags) {
  const key = JSON.stringify(flags);
  if (browsers.has(key)) return browsers.get(key);
  const child = spawn(browser, [
    "--headless=new", "--no-sandbox", "--remote-debugging-pipe", `--user-data-dir=${profile}/${browsers.size}`,
    "--no-first-run", "--no-default-browser-check", ...flags, "about:blank",
  ], { stdio: ["ignore", "ignore", "ignore", "pipe", "pipe"] });
  const b = { child, nextId: 1, waiting: new Map(), buf: Buffer.alloc(0), dead: false };
  child.on("exit", () => {
    b.dead = true;
    for (const res of b.waiting.values()) res({ error: { message: "the browser ended" } });
    b.waiting.clear();
  });
  child.stdio[4].on("data", (chunk) => {
    b.buf = Buffer.concat([b.buf, chunk]);
    let end;
    while ((end = b.buf.indexOf(0)) >= 0) {
      const msg = JSON.parse(b.buf.subarray(0, end).toString("utf8"));
      b.buf = b.buf.subarray(end + 1);
      if (msg.id && b.waiting.has(msg.id)) {
        b.waiting.get(msg.id)(msg);
        b.waiting.delete(msg.id);
      }
    }
  });
  b.send = (method, params = {}, sessionId) => new Promise((res) => {
    if (b.dead) return res({ error: { message: "the browser ended" } });
    const id = b.nextId++;
    b.waiting.set(id, res);
    child.stdio[3].write(JSON.stringify({ id, method, params, ...(sessionId ? { sessionId } : {}) }) + "\0");
  });
  browsers.set(key, b);
  return b;
}

const sleep = (ms) => new Promise((res) => setTimeout(res, ms));
let broken = false;

async function runCase(c) {
  const b = browserFor(c.flags || []);
  const deadline = Date.now() + (c.timeoutMs || 60000);
  let result = "{}";
  let context = null;
  const step = async (method, params, sessionId) => {
    const left = deadline - Date.now();
    if (left <= 0) throw new Error("timeout");
    const r = await Promise.race([b.send(method, params, sessionId), sleep(left).then(() => ({ error: { message: "timeout" } }))]);
    if (r.error) throw new Error(`${method}: ${r.error.message}`);
    return r.result;
  };
  try {
    ({ browserContextId: context } = await step("Target.createBrowserContext", { disposeOnDetach: true }));
    const target = { url: "about:blank", browserContextId: context };
    // The window size of the case, as --window-size gives it to a new browser.
    if (c.window) {
      const [width, height] = c.window.split(",").map(Number);
      Object.assign(target, { width, height, newWindow: true });
    }
    const { targetId } = await step("Target.createTarget", target);
    const { sessionId } = await step("Target.attachToTarget", { targetId, flatten: true });
    if (c.viewport) {
      const [width, height, deviceScaleFactor] = c.viewport.split("x").map(Number);
      await step("Emulation.setDeviceMetricsOverride", { width, height, deviceScaleFactor, mobile: false }, sessionId);
    }
    await step("Page.navigate", { url: c.url }, sessionId);
    const expression = "(() => { const e = document.getElementById('result'); return e ? e.textContent : null; })()";
    for (;;) {
      const r = await step("Runtime.evaluate", { expression, returnByValue: true }, sessionId);
      const v = r?.result?.value;
      if (typeof v === "string") {
        result = v;
        break;
      }
      await sleep(Math.min(200, Math.max(0, deadline - Date.now())));
    }
  } catch (e) {
    if (e.message !== "timeout" && !e.message.endsWith(": timeout")) {
      process.stderr.write(`browser-pool: ${c.out}: ${e.message}\n`);
      if (b.dead) broken = true;
    }
  }
  writeFileSync(c.out, result + "\n");
  if (context && !b.dead) await Promise.race([b.send("Target.disposeBrowserContext", { browserContextId: context }), sleep(5000)]);
}

// The cases start in the order of the file, `jobs` at a time.
let next = 0;
async function worker() {
  while (next < cases.length) await runCase(cases[next++]);
}
await Promise.all(Array.from({ length: Math.min(jobs, cases.length) }, worker));
for (const b of browsers.values()) b.child.kill();
process.exit(broken ? 1 : 0);
