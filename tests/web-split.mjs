// Checks the web build in parts (ztk#845): zig-out/web-split has the core
// ztk.wasm and parts/, and zig-out/web has the same module in one file.
// The page of this test runs in any browser that takes a URL: it draws
// the same terminal with both and compares the pictures and the results,
// and checks when the page fetches the part. It posts its results to the
// server of this file, so no driver is necessary.
// - A page with no terminal fetches no part.
// - The first ztk::terminal, or package require ztcl::vt, fetches it once.
// - With `loop: false`, whose calls cannot wait, it comes before the start.
// - A synchronous eval before the load gives an error of Tcl, and the app
//   goes on.
// - A part that does not come gives an error of Tcl, and the next use
//   tries again.
// Use: node tests/web-split.mjs BROWSER PROFILE [WEB [SPLIT]]
//   BROWSER is Chromium or Firefox. A browser with no JavaScript Promise
//   Integration takes each part before the start, and the test checks that.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
import fs from "node:fs";
import http from "node:http";
import path from "node:path";
import { spawn } from "node:child_process";
import { fileURLToPath } from "node:url";

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), "..");
const [browser, profile, web = path.join(root, "zig-out/web"), split = path.join(root, "zig-out/web-split")] = process.argv.slice(2);
if (!profile) {
  console.log("usage: node tests/web-split.mjs BROWSER PROFILE [WEB [SPLIT]]");
  process.exit(2);
}
const types = { ".wasm": "application/wasm", ".js": "text/javascript", ".mjs": "text/javascript", ".html": "text/html" };

// The code of the page. /whole, /split, and /flaky have the modules;
// /flaky/parts answers its first request with the status 404.
async function pageTest() {
  const out = [];
  const check = (ok, what, got) => out.push({ ok: Boolean(ok), what: ok ? what : `${what}: got ${JSON.stringify(got)}` });
  const jspi = typeof WebAssembly.Suspending === "function" && typeof WebAssembly.promising === "function";
  try {
    const z = await import("/whole/ztk.js");
    const hits = async () => (await (await fetch("/hits")).json()).parts;
    // Each app has a folder of its own in the URL: the page compiles a
    // file of one URL once, and the checks count the fetches.
    let n = 0;
    const app = async (kind, options, f) => {
      n++;
      const box = document.createElement("div");
      box.style.cssText = "width:700px;height:420px";
      const canvas = document.createElement("canvas");
      box.append(canvas);
      document.body.append(box);
      const before = await hits();
      const a = await z.start(canvas, { renderer: "cpu", wasm: `/${kind}/${n}/ztk.wasm`, fonts: "/whole/fonts/", scale: 1, ...options });
      const started = (await hits()) - before;
      const r = await f(a, async () => (await hits()) - before);
      a.destroy();
      box.remove();
      return { r, started };
    };
    const E = "\\033\\[";
    const terminal = `
      ztk::terminal .t -width 60 -height 15; pack .t; update
      .t write "${E}31mred${E}0m ${E}1;42mbold${E}0m \\u00e9\\u4e2d ${E}4munder${E}0m\\r\\n"
      for {set i 0} {$i < 30} {incr i} { .t write "line $i ${E}38;5;[expr {$i * 7}]mcolor${E}0m\\r\\n" }
      .t yview scroll -9 units; .t configure -width 40 -height 20; update
      list [.t size] [.t yview] [string length [.t get]]`;
    const alt = `.t write "${E}?1049h${E}5;5Halt ${E}48;2;9;99;200mrgb"; .t yview moveto 1; update; list [.t cursor] [.t get]`;
    const vt = `package require ztcl::vt; set v [ztcl::vt new -size {20 3}]; ztcl::vt feed $v "ab${E}2;3Hcd"; list [ztcl::vt rows $v] [ztcl::vt cursor $v]`;
    const draw = (kind) => app(kind, {}, async (a, parts) => {
      const list = [];
      for (const s of [terminal, alt, "destroy .t; ztk::terminal .n -height 5; pack .n; .n write abc; update; .n get"]) {
        const e = await a.evalAsync(s);
        list.push([e.ok, e.result, a.snapshot()]);
      }
      return { list, parts: await parts() };
    });
    const one = await draw("whole");
    const two = await draw("split");
    ["the terminal", "the alternate screen", "a second terminal"].forEach((what, i) => {
      const [x, y] = [one.r.list[i], two.r.list[i]];
      check(x[0] && y[0] && x[1] === y[1], `${what} gives the same results`, [x.slice(0, 2), y.slice(0, 2)]);
      check(x[2].length > 1000 && x[2] === y[2], `${what} has the same picture`, [x[2].length, y[2].length]);
    });
    check(one.r.list[0][2] !== one.r.list[1][2], "the pictures of two steps differ", "equal");
    check(one.r.parts === 0, "the module in one file fetches no part", one.r.parts);
    check(two.r.parts === 1, "two terminals fetch the part once", two.r.parts);
    check(two.started === (jspi ? 0 : 1), "the start fetches the part only with no JSPI", two.started);
    const plain = await app("split", {}, async (a, parts) => [(await a.evalAsync("button .b -text hi; pack .b; update; .b cget -text")).result, await parts()]);
    check(plain.r[0] === "hi" && plain.r[1] === (jspi ? 0 : 1), "a page with no terminal fetches no part", plain.r);
    const vts = [];
    for (const kind of ["whole", "split"]) vts.push(await app(kind, {}, async (a, parts) => [await a.evalAsync(vt), await parts()]));
    check(vts[0].r[0].ok && vts[0].r[0].result === vts[1].r[0].result, "ztcl::vt gives the same results", vts);
    check(vts[1].r[1] === 1, "package require ztcl::vt fetches the part", vts[1].r[1]);
    const early = await app("split", { loop: false }, async (a) => a.eval("ztk::terminal .t; .t size"));
    check(early.started === 1 && early.r.result === "80 24", "with loop false the part comes before the start", early);
    if (jspi) {
      const text = /the part "terminal" of ztk.wasm has not loaded/;
      const sync = await app("split", {}, async (a, parts) => {
        const errors = ["ztk::terminal .t", "package require ztcl::vt"].map((s) => a.eval(`catch {${s}} m; set m`).result);
        return { errors, parts: await parts(), alive: a.eval("expr 1+1").result, later: (await a.evalAsync("package require ztcl::vt; ztk::terminal .t; .t size")).result, sync: a.eval("ztk::terminal .u; .u size").result };
      });
      check(sync.r.errors.every((e) => text.test(e)) && sync.r.parts === 0, "a call that cannot wait gives an error of Tcl", sync.r);
      check(sync.r.alive === "2" && sync.r.later === "80 24" && sync.r.sync === "80 24", "the app goes on after it", sync.r);
      const flaky = await app("flaky", {}, async (a, parts) => [(await a.evalAsync("catch {package require ztcl::vt} m; set m")).result, (await a.evalAsync("ztk::terminal .t; .t size")).result, await parts()]);
      check(text.test(flaky.r[0]) && flaky.r[1] === "80 24" && flaky.r[2] === 2, "a part that does not come gives an error, and the next use tries again", flaky.r);
    }
  } catch (e) {
    out.push({ ok: false, what: `the page stopped: ${e && e.stack ? e + " " + e.stack : e}` });
  }
  await fetch("/result", { method: "POST", body: JSON.stringify({ jspi, agent: navigator.userAgent, out }) });
}

let parts = 0;
let flaky = 1;
let finish;
const result = new Promise((res) => { finish = res; });
const server = http.createServer((q, r) => {
  const u = decodeURIComponent(q.url.split("?")[0]);
  const send = (status, type, body) => { r.writeHead(status, { "content-type": type, "cache-control": "no-store" }); r.end(body); };
  if (u === "/") return send(200, "text/html", `<!doctype html><title>web-split</title><body><script type="module">(${pageTest})()</script>`);
  if (u === "/hits") return send(200, "application/json", JSON.stringify({ parts }));
  if (u === "/result") {
    let text = "";
    q.on("data", (d) => { text += d; });
    q.on("end", () => { send(200, "text/plain", ""); finish(JSON.parse(text)); });
    return;
  }
  const m = /^\/(whole|split|flaky)\/(?:\d+\/)?([A-Za-z0-9_.\/-]+)$/.exec(u);
  if (!m || m[2].includes("..")) return send(404, "text/plain", "");
  if (m[2].startsWith("parts/")) {
    parts++;
    if (m[1] === "flaky" && flaky-- > 0) return send(404, "text/plain", "");
  }
  const file = path.join(m[1] === "whole" ? web : split, m[2]);
  if (!fs.existsSync(file)) return send(404, "text/plain", "");
  send(200, types[path.extname(file)] ?? "application/octet-stream", fs.readFileSync(file));
});
await new Promise((res) => server.listen(0, "127.0.0.1", res));
const url = `http://127.0.0.1:${server.address().port}/`;
fs.mkdirSync(profile, { recursive: true });
const args = /firefox/i.test(browser)
  ? ["--headless", "--no-remote", "--profile", profile, url]
  : ["--headless=new", "--no-sandbox", "--no-first-run", `--user-data-dir=${profile}`, "--remote-debugging-port=0", url];
const child = spawn(browser, args, { stdio: "ignore" });
const timer = setTimeout(() => finish(null), 150000);
const got = await result;
clearTimeout(timer);
child.kill();
server.close();
server.closeAllConnections();
if (!got) {
  console.log("FAIL: the browser gave no result in 150 seconds");
  process.exit(1);
}
console.log(`${got.agent}, JavaScript Promise Integration: ${got.jspi ? "yes" : "no"}`);
for (const c of got.out) console.log(`${c.ok ? "ok" : "FAIL"}: ${c.what}`);
process.exit(got.out.every((c) => c.ok) ? 0 : 1);
