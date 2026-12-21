// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Checks the launch page of `ztk bundle --target web` (ztk#1185) in a
// headless Chromium. It serves the folder of the zip itself, with four
// forms of the module under four paths:
//
//   /slow/     Name.wasm in chunks of 256 KB, 40 ms apart: the launch
//              screen shows, the bar of the download moves, and the app
//              takes the page at its first frame
//   /chunked/  the same with no Content-Length: the bar has no value
//   /missing/  Name.wasm answers 404: the error of a failed download
//   /broken/   Name.wasm is not a module: the error of the script, its
//              Details and Copy, and Try again
//
// With --shots DIR it writes the launch screen and the error, light and
// dark, at 1280 and 390 pixels.
//
//   node tests/web-launch.mjs CHROMIUM PROFILE FOLDER [--shots DIR]
import { spawn } from "node:child_process";
import { createServer } from "node:http";
import { mkdirSync, readFileSync, writeFileSync, existsSync } from "node:fs";
import { join, extname, basename } from "node:path";

const args = process.argv.slice(2);
let shots = null;
const k = args.indexOf("--shots");
if (k >= 0) {
  shots = args[k + 1];
  args.splice(k, 2);
  mkdirSync(shots, { recursive: true });
}
const [browser, profile, folder] = args;
const name = basename(folder);
const types = { ".html": "text/html", ".js": "text/javascript", ".mjs": "text/javascript", ".wasm": "application/wasm", ".png": "image/png", ".svg": "image/svg+xml", ".ttf": "font/ttf", ".webmanifest": "application/manifest+json" };
const sleep = (ms) => new Promise((res) => setTimeout(res, ms));

const server = createServer(async (req, res) => {
  res.on("error", () => {});
  const url = new URL(req.url, "http://x");
  const [, mode, ...rest] = url.pathname.split("/");
  const file = join(folder, rest.join("/") || "index.html");
  const isModule = file.endsWith(`${name}.wasm`);
  if (isModule && mode === "missing") { res.writeHead(404); res.end(); return; }
  if (!existsSync(file)) { res.writeHead(404); res.end(); return; }
  let data = readFileSync(file);
  if (isModule && mode === "broken") data = Buffer.from("not a module");
  const head = { "content-type": types[extname(file)] || "application/octet-stream", "cache-control": "no-store" };
  if (!(isModule && (mode === "slow" || mode === "chunked"))) {
    res.writeHead(200, { ...head, "content-length": data.length });
    res.end(data);
    return;
  }
  res.writeHead(200, mode === "slow" ? { ...head, "content-length": data.length } : head);
  for (let at = 0; at < data.length && !res.destroyed; at += 256 * 1024) {
    res.write(data.subarray(at, at + 256 * 1024));
    await sleep(40);
  }
  res.end();
});
// A reload drops a slow download: its socket ends with a reset.
server.on("connection", (sock) => sock.on("error", () => {}));
await new Promise((r) => server.listen(0, "127.0.0.1", r));
const base = `http://127.0.0.1:${server.address().port}`;

const child = spawn(browser, [
  "--headless=new", "--no-sandbox", "--remote-debugging-pipe", `--user-data-dir=${profile}`,
  "--no-first-run", "--no-default-browser-check", "--enable-unsafe-swiftshader", "about:blank",
], { stdio: ["ignore", "ignore", "ignore", "pipe", "pipe"] });
const toBrowser = child.stdio[3];
const fromBrowser = child.stdio[4];
let nextId = 1;
const waiting = new Map();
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
    }
  }
});
let sessionId;
const send = (method, params = {}) => new Promise((res) => {
  const id = nextId++;
  waiting.set(id, res);
  toBrowser.write(JSON.stringify({ id, method, params, ...(sessionId ? { sessionId } : {}) }) + "\0");
});
let failed = 0;
const check = (ok, what) => {
  console.log(`${ok ? "ok" : "FAIL"}: ${what}`);
  if (!ok) failed++;
};
const stop = (code) => { child.kill(); server.close(); process.exit(code); };
setTimeout(() => { console.log("FAIL: the test did not end in 180 s"); stop(1); }, 180000);
const evalJs = async (expression) => {
  const r = await send("Runtime.evaluate", { expression, returnByValue: true, awaitPromise: true });
  return r.result?.result?.value;
};
const until = async (expression, ms = 30000) => {
  const t0 = Date.now();
  while (Date.now() - t0 < ms) {
    if (await evalJs(expression)) return true;
    await sleep(50);
  }
  return false;
};
const shot = async (file) => {
  if (!shots) return;
  const r = await send("Page.captureScreenshot", { format: "png" });
  writeFileSync(join(shots, file), Buffer.from(r.result.data, "base64"));
};
const open = async (path, { width = 1280, height = 800, scheme = "light" } = {}) => {
  await send("Emulation.setDeviceMetricsOverride", { width, height, deviceScaleFactor: shots ? 2 : 1, mobile: width < 600 });
  await send("Emulation.setEmulatedMedia", { features: [{ name: "prefers-color-scheme", value: scheme }] });
  await send("Page.navigate", { url: `${base}${path}` });
};

const t = await send("Target.createTarget", { url: "about:blank" });
const a = await send("Target.attachToTarget", { targetId: t.result.targetId, flatten: true });
sessionId = a.result.sessionId;
await send("Page.enable");
await send("Runtime.enable");

// The download: the bar moves, then the app takes the page.
await open("/slow/index.html");
check(await until("document.getElementById('launch') && document.getElementById('bar').value > 0"), "the launch screen shows the bar of the download");
const first = await evalJs("document.getElementById('bar').value");
await sleep(400);
const second = await evalJs("document.getElementById('bar') ? document.getElementById('bar').value : 1");
check(second > first, `the bar moves (${first.toFixed(2)} to ${Number(second).toFixed(2)})`);
check(await evalJs("document.getElementById('status').textContent") === "Downloading" || second === 1, "the status says Downloading");
check(await until("!document.getElementById('launch')", 60000), "the launch screen goes at the first frame of the app");
check(await evalJs("!!document.querySelector('#app canvas')"), "the app has its canvas");

// No Content-Length: a bar with no value.
await open("/chunked/index.html");
check(await until("document.getElementById('bar') && !document.getElementById('bar').hasAttribute('value') && document.getElementById('status').textContent === 'Downloading'", 10000), "with no Content-Length the bar has no value");
check(await until("!document.getElementById('launch')", 60000), "the app starts after a download with no Content-Length");

// The errors.
await open("/missing/index.html");
check(await until("!document.getElementById('error').hidden"), "a 404 of the module shows the error");
check(/did not download/.test(await evalJs("document.getElementById('why').textContent")), "the error says that the app did not download");
check(await evalJs("document.activeElement === document.querySelector('#error h1')"), "the focus is on the heading of the error");

await open("/broken/index.html");
check(await until("!document.getElementById('error').hidden"), "a broken module shows the error");
check(/stopped with an error/.test(await evalJs("document.getElementById('why').textContent")), "the error says that the app stopped");
check(await evalJs("document.getElementById('details').hidden && document.getElementById('copy').hidden"), "the details wait behind a button");
await evalJs("document.getElementById('more').click()");
check(await evalJs("!document.getElementById('details').hidden && document.getElementById('details').textContent.length > 0 && document.getElementById('more').getAttribute('aria-expanded') === 'true'"), "Details shows the text of the error");
check(await evalJs("!document.getElementById('copy').hidden"), "Copy shows with the details");
await evalJs("document.getElementById('again').click()");
check(await until("document.readyState === 'complete' && !document.getElementById('error').hidden", 15000), "Try again loads the page again");

// The pictures.
if (shots) {
  for (const scheme of ["light", "dark"]) {
    for (const [width, height] of [[1280, 800], [390, 844]]) {
      await open("/chunked/index.html", { width, height, scheme });
      await until("document.getElementById('bar')", 10000);
      await sleep(300);
      await shot(`launch-${scheme}-${width}.png`);
      await open("/broken/index.html", { width, height, scheme });
      await until("!document.getElementById('error').hidden");
      await evalJs("document.getElementById('more').click()");
      await sleep(200);
      await shot(`error-${scheme}-${width}.png`);
    }
  }
}
console.log(failed ? `web-launch: ${failed} failed` : "web-launch: ok");
stop(failed ? 1 : 0);
