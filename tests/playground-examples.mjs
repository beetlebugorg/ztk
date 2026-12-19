// Runs each example of the playground (web/index.html) in a headless
// Chromium with the limits of the playground (a compute limit of 100
// million units and 256 MiB of memory), and fails when one ends with an
// error, such as a limit that trips. It also checks two parameters of
// the link: ?example=none selects no example, and a ?colorspace= that a
// canvas does not have runs as the default. tests/site.sh runs it.
// Use: node tests/playground-examples.mjs <browser> <profile dir> <url of the playground> [flag ...]
//
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
import { spawn } from "node:child_process";

const [browser, profile, base, ...flags] = process.argv.slice(2);
const child = spawn(browser, [
  "--headless=new", "--no-sandbox", "--remote-debugging-pipe", `--user-data-dir=${profile}`,
  "--no-first-run", "--no-default-browser-check", ...flags, "about:blank",
], { stdio: ["ignore", "ignore", "ignore", "pipe", "pipe"] });
const toBrowser = child.stdio[3];
let nextId = 1;
const waiting = new Map();
const consoleText = [];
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
    } else if (msg.method === "Runtime.consoleAPICalled") {
      consoleText.push({ type: msg.params.type, text: msg.params.args.map((a) => String(a.value ?? a.description ?? "")).join(" ") });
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
  if (r.result?.exceptionDetails) throw new Error(`${expression}: ${JSON.stringify(r.result.exceptionDetails.exception?.description)}`);
  return r.result?.result?.value;
};
const wait = (ms) => new Promise((res) => setTimeout(res, ms));
const until = async (expression, ms = 30000) => {
  const t0 = Date.now();
  while (Date.now() - t0 < ms) {
    if (await value(expression)) return true;
    await wait(100);
  }
  return false;
};
let fail = 0;
const check = (ok, text) => {
  console.log(`${ok ? "ok" : "FAIL"}: ${text}`);
  if (!ok) fail = 1;
};
const url = (q) => `${base.replace(/\/?$/, "/")}index.html?${q}`;
// Opens the playground and gives { ok, result } of its run.
const runOf = async (q) => {
  await send("Page.navigate", { url: url(q) });
  if (!(await until(`window.ztkResult != null`, 90000))) return { ok: false, result: "no run in 90 s" };
  return value(`({ ok: window.ztkResult.ok, result: String(window.ztkResult.result) })`);
};

try {
  await send("Target.setDiscoverTargets", { discover: false });
  const { result: { targetId } } = await send("Target.createTarget", { url: "about:blank" });
  session = (await send("Target.attachToTarget", { targetId, flatten: true })).result.sessionId;
  await send("Runtime.enable");
  await send("Emulation.setDeviceMetricsOverride", { width: 1280, height: 800, deviceScaleFactor: 1, mobile: false });
  await send("Page.navigate", { url: url("example=none") });
  check(await until(`document.getElementById("pick").options.length > 0`, 10000), "the playground lists its examples");
  await wait(500);
  const none = await value(`({ index: document.getElementById("pick").selectedIndex, code: document.getElementById("code").value })`);
  check(none.index === -1 && none.code === "", `?example=none selects no example and has no code (index ${none.index})`);
  const examples = await value(`[...document.getElementById("pick").options].map((o) => o.value)`);
  for (const name of examples) {
    const r = await runOf(`example=${name}`);
    check(r.ok, `the example ${name} runs in the limits${r.ok ? "" : `: ${r.result}`}`);
  }
  const cs = await runOf("example=counter&colorspace=bogus");
  check(cs.ok, `?colorspace=bogus runs with the default color space${cs.ok ? "" : `: ${cs.result}`}`);
} finally {
  child.kill();
}
process.exit(fail);
