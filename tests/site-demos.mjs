// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Checks the height of each live demo of a built site (ztk#1883) in a
// headless Chromium, over the DevTools protocol. It finds each page of
// the site folder with a `.live-demo`, opens it at 1280 by 900, and 5
// seconds after the load reads the height of each `.live-demo`: none is
// more than 1,200 px high. A demo that grows past that, such as the
// code of a demo wrapped in a column 1 px wide, fails with its page.
// The demos of the games of docs/toys/ show the whole code of a game, up
// to 150 lines: such a demo is high with no script too. So the limit of
// a demo is the larger of 1,200 px and its height with no script (the
// page again with the scripts off) plus 100 px. Eight pages load at the
// same time, each in a tab of its own.
//
// Then the bar of the demos (ztk#1856) on a page of a fixed window
// (widgets/text) and of a resizable window (flex), at 1280, 1024, 768,
// 390, and 320 px, in light and in dark: the bar is one row of 44 px,
// and each control of the bar is whole in the box of the bar.
// A control that does not fit is in the menu More.
//
// Use: node tests/site-demos.mjs <chromium> <profile dir> <site folder> <url of the site root>
import { spawn } from "node:child_process";
import { readdirSync, readFileSync } from "node:fs";
import { join, relative, sep } from "node:path";

const [browser, profile, dir, root] = process.argv.slice(2);
const MAX = 1200, WAIT = 5000, TABS = 8;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// The pages of the site with a live demo, as paths below the root.
const pages = [];
(function walk(d) {
  for (const e of readdirSync(d, { withFileTypes: true })) {
    const p = join(d, e.name);
    if (e.isDirectory()) walk(p);
    else if (e.name === "index.html" && readFileSync(p, "utf8").includes('class="live-demo')) {
      pages.push(relative(dir, d).split(sep).join("/"));
    }
  }
})(dir);
pages.sort();

const child = spawn(browser, ["--headless=new", "--no-sandbox", "--remote-debugging-pipe", `--user-data-dir=${profile}`,
  "--no-first-run", "--no-default-browser-check", "about:blank"], { stdio: ["ignore", "ignore", "ignore", "pipe", "pipe"] });
let id = 0, buf = Buffer.alloc(0);
const waiting = new Map();
child.stdio[4].on("data", (chunk) => {
  buf = Buffer.concat([buf, chunk]);
  let end;
  while ((end = buf.indexOf(0)) >= 0) {
    const msg = JSON.parse(buf.subarray(0, end).toString("utf8"));
    buf = buf.subarray(end + 1);
    if (msg.id && waiting.has(msg.id)) { waiting.get(msg.id)(msg); waiting.delete(msg.id); }
  }
});
const send = (method, params = {}, sessionId) => new Promise((res) => {
  const n = ++id;
  waiting.set(n, res);
  child.stdio[3].write(JSON.stringify({ id: n, method, params, ...(sessionId ? { sessionId } : {}) }) + "\0");
});

// A tab: open(url) loads a page and waits for its load.
async function tab() {
  const t = await send("Target.createTarget", { url: "about:blank" });
  const s = (await send("Target.attachToTarget", { targetId: t.result.targetId, flatten: true })).result.sessionId;
  await send("Page.enable", {}, s);
  await send("Emulation.setDeviceMetricsOverride", { width: 1280, height: 900, deviceScaleFactor: 1, mobile: false }, s);
  const evaluate = async (expr) => (await send("Runtime.evaluate", { expression: expr, returnByValue: true }, s)).result?.result?.value;
  return {
    evaluate,
    send: (method, params) => send(method, params, s),
    scripts: (on) => send("Emulation.setScriptExecutionDisabled", { value: !on }, s),
    async open(u) {
      await send("Page.navigate", { url: u }, s);
      for (let i = 0; i < 100 && (await evaluate("document.readyState")) !== "complete"; i++) await sleep(100);
    },
  };
}

let failed = 0;
const queue = pages.slice();
async function worker() {
  const t = await tab();
  for (let p; (p = queue.shift()) !== undefined;) {
    await t.open(root.replace(/\/?$/, "/") + (p ? p + "/" : ""));
    await sleep(WAIT);
    const read = "[...document.querySelectorAll('.live-demo')].map((e) => [e.id || e.dataset.name || '', Math.round(e.getBoundingClientRect().height)])";
    const hs = (await t.evaluate(read)) ?? [];
    if (!hs.length) { failed++; console.log(`FAIL /${p}: no .live-demo after the load`); continue; }
    const big = hs.some(([, h]) => h > MAX);
    let still = [];
    if (big) {
      await t.scripts(false);
      await t.open(root.replace(/\/?$/, "/") + (p ? p + "/" : ""));
      still = (await t.evaluate(read)) ?? [];
      await t.scripts(true);
    }
    hs.forEach(([name, h], i) => {
      const s = still[i]?.[1] ?? 0;
      const limit = Math.max(MAX, s + 100);
      const ok = h > 0 && h <= limit;
      if (!ok) failed++;
      console.log(`${ok ? "ok" : "FAIL"} /${p} ${name}: ${h} px${s ? `, ${s} px with no script` : ""}, limit ${limit}`);
    });
  }
}
await Promise.all(Array.from({ length: Math.min(TABS, pages.length) }, worker));

// The bar of the demos.
const barRead = `(() => {
  const bar = document.querySelector(".live-demo .ld-bar");
  if (!bar) return null;
  const b = bar.getBoundingClientRect();
  const out = [];
  for (const e of bar.children) {
    if (getComputedStyle(e).display === "none") continue;
    const r = e.getBoundingClientRect();
    if (r.left < b.left - 0.5 || r.right > b.right + 0.5 || r.top < b.top - 0.5 || r.bottom > b.bottom + 0.5) out.push(e.dataset.act || e.className);
  }
  const menu = document.querySelector(".live-demo .ld-menu");
  return { h: Math.round(b.height), clipped: out, more: menu ? menu.children.length : 0 };
})()`;
{
  const t = await tab();
  for (const p of ["widgets/text", "flex"]) {
    if (!pages.includes(p)) { failed++; console.log(`FAIL /${p}: no live demo`); continue; }
    for (const scheme of ["light", "dark"]) {
      await t.send("Emulation.setEmulatedMedia", { features: [{ name: "prefers-color-scheme", value: scheme }] });
      for (const w of [1280, 1024, 768, 390, 320]) {
        await t.send("Emulation.setDeviceMetricsOverride", { width: w, height: 900, deviceScaleFactor: 1, mobile: false });
        await t.open(root.replace(/\/?$/, "/") + p + "/");
        await sleep(1500);
        const r = await t.evaluate(barRead);
        const ok = r && r.h === 44 && r.clipped.length === 0;
        if (!ok) failed++;
        console.log(`${ok ? "ok" : "FAIL"} /${p} bar ${scheme} ${w}: ${JSON.stringify(r)}`);
      }
    }
  }
}
child.kill();
console.log(failed ? `site-demos: ${failed} failed of ${pages.length} pages` : `site-demos: ok, ${pages.length} pages`);
process.exit(failed ? 1 : 0);
