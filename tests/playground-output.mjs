// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Checks the Output panel of the playground in a headless Chromium: the
// empty state, the lines of puts in order, the class of an error line,
// the button Clear, a new run that clears the old lines, the cap on the
// kept lines, and the mark of new lines when the panel is out of view.
// It checks that the playground sends no line of a script to the
// console of the browser. Last, it checks the default of `mount` with no
// `log` option: a line of puts goes to console.log. It prints one line
// for each check and exits with 1 when a check fails. With `--shots DIR`
// it writes a screenshot of the panel in the light and dark themes.
// Use: node tests/playground-output.mjs <browser> <profile dir> <url of the playground> [flag ...] [--shots DIR]
import { spawn } from "node:child_process";
import { mkdirSync, writeFileSync } from "node:fs";
import { createServer, request } from "node:http";

const args = process.argv.slice(2);
const at = args.indexOf("--shots");
const shots = at >= 0 ? args.splice(at, 2)[1] : null;
const [browser, profile, base, ...flags] = args;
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
const lines = () => value(`[...document.querySelectorAll("#log > div")].map((d) => ({ text: d.textContent, cls: d.className }))`);
const empty = () => value(`!document.getElementById("out-empty").hidden && document.querySelectorAll("#log > div").length === 0`);
// Runs a script in the playground: the text of the editor and a click on Run.
const run = async (script) => {
  await value(`document.title = ""; document.getElementById("code").value = ${JSON.stringify(script)}; document.getElementById("run").click(); true`);
  const done = await until(`document.title.startsWith("ztk: ")`);
  // The panel adds the lines at the next animation frame.
  await value(`new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(() => r(true))))`);
  return done;
};
const shot = async (name) => {
  if (!shots) return;
  mkdirSync(shots, { recursive: true });
  const b = await value(`(() => { const o = document.getElementById("output"); o.scrollIntoView({ block: "end" }); const r = o.getBoundingClientRect(); return { x: r.left + scrollX, y: r.top + scrollY, width: r.width, height: r.height }; })()`);
  const r = await send("Page.captureScreenshot", { format: "png", clip: { ...b, scale: 1 } });
  writeFileSync(`${shots}/${name}.png`, Buffer.from(r.result.data, "base64"));
  console.log(`shot: ${shots}/${name}.png`);
};

try {
  await send("Target.setDiscoverTargets", { discover: false });
  const { result: { targetId } } = await send("Target.createTarget", { url: "about:blank" });
  session = (await send("Target.attachToTarget", { targetId, flatten: true })).result.sessionId;
  await send("Runtime.enable");
  await send("Emulation.setDeviceMetricsOverride", { width: 1280, height: 800, deviceScaleFactor: 1, mobile: false });
  // The first script has no puts, so the panel stays empty. A #code= link
  // shows its code and waits for Run; it does not run the code on load.
  const first = Buffer.from("label .l -text hi\npack .l\n").toString("base64url");
  await send("Page.navigate", { url: `${base.replace(/\/?$/, "/")}index.html#code=${first}` });
  check(await until(`document.getElementById("code").value.includes("label .l -text hi")`, 10000), "a shared link puts its code in the editor");
  await wait(800);
  check(await value(`window.ztk == null && document.title === "ztk playground"`), "a shared link does not run its code on load");
  await value(`document.getElementById("run").click(); true`);
  check(await until(`document.title.startsWith("ztk: ")`, 60000), "the playground runs its first script");
  await value(`new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(() => r(true))))`);
  check(await value(`document.querySelector("#output h2").textContent === "Output"`), "the panel has the heading Output");
  check(await empty(), "the panel says No output yet before the first line");
  const log = await value(`(() => { const l = document.getElementById("log"); return [l.getAttribute("role"), l.getAttribute("aria-live"), !!document.getElementById(l.getAttribute("aria-labelledby"))]; })()`);
  check(log[0] === "log" && log[1] === "polite" && log[2], `the log has role log, aria-live polite, and a label (${log})`);

  // Two lines of puts, in order.
  const h0 = await value(`document.getElementById("output").offsetHeight`);
  await run("puts alpha-line-one\nputs alpha-line-two\nlabel .l -text two\npack .l\n");
  const two = await lines();
  check(two.length === 2 && two[0].text === "alpha-line-one" && two[1].text === "alpha-line-two" && two.every((l) => l.cls === ""), `two lines of puts in order (${JSON.stringify(two)})`);
  check(await value(`document.getElementById("out-empty").hidden`), "the empty text goes away at the first line");
  check(await value(`document.getElementById("output").offsetHeight`) === h0, "the first line does not change the height of the panel");
  const font = await value(`parseFloat(getComputedStyle(document.querySelector("#log > div")).fontSize)`);
  check(font >= 13, `the lines are 13 px or more (${font})`);
  await shot("output-light");
  await send("Emulation.setEmulatedMedia", { features: [{ name: "prefers-color-scheme", value: "dark" }] });
  await run("puts {a line in the dark theme}\nputs {<b>not markup</b>}\nerror {a script error}\n");
  await shot("output-dark");
  const dark = await lines();
  check(dark.length === 3 && dark[1].text === "<b>not markup</b>" && await value(`document.querySelectorAll("#log b").length === 0`), "the text of a line is text, not markup");
  const colors = await value(`[...document.querySelectorAll("#log > div")].map((d) => getComputedStyle(d).color)`);
  check(colors[0] !== colors[2], `the error line has its own color in the dark theme (${colors})`);
  await send("Emulation.setEmulatedMedia", { features: [{ name: "prefers-color-scheme", value: "light" }] });

  // A script error: the line starts with "error: " and has the class err.
  await run("puts before-the-error\nerror {bad thing}\n");
  const err = await lines();
  check(err.length === 2 && err[0].text === "before-the-error" && err[1].text.startsWith("error: ") && err[1].text.includes("bad thing") && err[1].cls === "err", `the error line has the class err (${JSON.stringify(err)})`);
  const errColors = await value(`[...document.querySelectorAll("#log > div")].map((d) => getComputedStyle(d).color)`);
  check(errColors[0] !== errColors[1], `the error line has its own color in the light theme (${errColors})`);

  // Clear, and a new run that clears the old lines.
  await value(`document.getElementById("out-clear").click(); true`);
  check(await empty(), "Clear gives the empty state");
  await run("puts old-run-line\n");
  await run("puts new-run-line\n");
  const fresh = await lines();
  check(fresh.length === 1 && fresh[0].text === "new-run-line", `a new run clears the old lines (${JSON.stringify(fresh)})`);

  // The cap: the panel keeps the last 2,000 lines.
  await run("for {set i 0} {$i < 2500} {incr i} {puts line-$i}\n");
  const cap = await value(`(() => { const d = [...document.querySelectorAll("#log > div")]; return { n: d.length, first: d[0].textContent, second: d[1].textContent, last: d[d.length - 1].textContent, end: (() => { const l = document.getElementById("log"); return l.scrollHeight - l.scrollTop - l.clientHeight < 8; })() }; })()`);
  check(cap.n === 2001 && cap.first === "(older lines dropped)" && cap.second === "line-500" && cap.last === "line-2499", `the panel keeps the last 2,000 lines (${JSON.stringify(cap)})`);
  check(cap.end, "the panel scrolls to the last line");

  // The mark of new lines when the panel is out of view.
  await send("Emulation.setDeviceMetricsOverride", { width: 1280, height: 300, deviceScaleFactor: 1, mobile: false });
  await value(`scrollTo(0, 0); new Promise((r) => setTimeout(() => r(true), 300))`);
  check(!(await value(`(() => { const r = document.getElementById("output").getBoundingClientRect(); return r.top < innerHeight; })()`)), "the panel is out of view in a short window");
  await run("puts m1\nputs m2\nputs m3\n");
  const mark = await value(`(() => { const e = document.getElementById("out-new"); return [e.hidden, e.textContent]; })()`);
  check(!mark[0] && mark[1].includes("3 new"), `the heading shows 3 new lines out of view (${mark})`);
  await value(`document.getElementById("output").scrollIntoView(); true`);
  check(await until(`document.getElementById("out-new").hidden`, 5000), "the mark goes away when the panel comes into view");
  await send("Emulation.setDeviceMetricsOverride", { width: 1280, height: 800, deviceScaleFactor: 1, mobile: false });

  // No line of a script went to the console of the browser.
  const seen = consoleText.filter((c) => /alpha-line|before-the-error|bad thing|run-line|line-\d|dark theme|not markup|\bm[123]\b/.test(c.text));
  check(seen.length === 0, `the playground sends no line of a script to the console (${JSON.stringify(seen.slice(0, 3))})`);

  // The default of mount with no log option: puts goes to console.log.
  await value(`(async () => {
    const m = await import("./ztk.js");
    const d = document.createElement("div");
    d.style.cssText = "width:200px;height:100px";
    document.body.append(d);
    const app = await m.mount(d, { script: "puts mount-default-line\\nlabel .l -text m\\npack .l" });
    app.destroy();
    return true;
  })()`);
  await wait(300);
  const def = consoleText.filter((c) => c.text.includes("mount-default-line"));
  check(def.length === 1 && def[0].type === "log", `mount with no log option sends puts to console.log (${JSON.stringify(def)})`);

  // A page that is not loopback ignores the test hooks and still waits for
  // Run on a shared link. A small proxy on 127.0.0.2 serves the playground
  // with a host name that is not in the loopback test list.
  const origin = new URL(base);
  const proxy = createServer((req, res) => {
    const up = request({ host: origin.hostname, port: origin.port, path: req.url, method: req.method, headers: { ...req.headers, host: origin.host } }, (r) => {
      res.writeHead(r.statusCode, r.headers);
      r.pipe(res);
    });
    up.on("error", () => { res.writeHead(502); res.end(); });
    req.pipe(up);
  });
  await new Promise((res) => proxy.listen(0, "127.0.0.2", res));
  const hostile = `http://127.0.0.2:${proxy.address().port}${origin.pathname.replace(/\/$/, "/")}index.html`;
  const evil = Buffer.from("label .l -text pwned\npack .l\n").toString("base64url");
  await send("Page.navigate", { url: `${hostile}?test=1&pre=${encodeURIComponent("error hostile")}#code=${evil}` });
  check(await until(`document.getElementById("code")?.value.includes("pwned")`, 10000), "a non-loopback shared link puts its code in the editor");
  await wait(1200);
  check(await value(`window.ztk == null && document.title === "ztk playground" && !document.getElementById("result")`), "a non-loopback page ignores test hooks and does not run shared code");
  await new Promise((res) => proxy.close(res));
} catch (e) {
  check(false, `the test ran to its end (${e.message})`);
} finally {
  child.kill();
}
process.exit(fail);
