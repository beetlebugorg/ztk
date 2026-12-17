// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Checks the pane of a command in the search panel of a built site, in a
// headless Chromium (ztk#1869): in the drop-down of the header field of
// a page of the reference, and on the search page. The pane of `button`
// and of `winfo` must have the usage line, the description, the
// example, "Run it here" with a run that gives no error, and the list of
// the options or subcommands, and no error in data-ztk-error or in the
// console. The docs workflow runs it on the built site before the
// deploy, and on https://beetlebug.org/ztk/ after it.
//
// Use: node tests/site-panel.mjs <browser> <profile dir> <url of the site root>
import { spawn } from "node:child_process";

const [browser, profile, root] = process.argv.slice(2);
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

// The parts of the pane, in order of the checks: of a pane with the
// usage line, or of a pane with the part of the page of the command
// (.fm-part, as the page shows it).
const partOfPage = [
  [".fm-part .ref-lead", "the description"],
  [".fm-part pre", "the example"],
  [".fm-run", '"Run it here"'],
  [".fm-part table", "the options or the subcommands"],
];
const parts = [
  [".fm-usage", "the usage line"],
  [".fm-desc", "the description"],
  [".fm-code", "the example"],
  [".fm-run", '"Run it here"'],
  [".fm-related", "the options or the subcommands"],
];
const paneOf = (sel) => `document.querySelector(${JSON.stringify(sel)})`;

async function checkPane(where, pane, name) {
  check(await until(`!!${pane}?.querySelector(".fm-related, .fm-part table, [data-ztk-error]")`), `${where} ${name}: the pane is full`);
  const err = await js(`${pane}?.querySelector("[data-ztk-error]")?.dataset.ztkError ?? ""`);
  check(err === "", `${where} ${name}: no error in the pane ${err}`);
  // The pane can show the usage line first and the part of the page
  // later, and it fills the part in steps: wait for each part, and take
  // the layout of the last of them (ztk Docs run of 2026-12-12).
  const last = `${pane}?.querySelector(".fm-part table, .fm-related")`;
  await until(`!!${last} && !!${pane}?.querySelector(".fm-run")`, 10000);
  // The pane can still swap the usage line for the part of the page here:
  // each wait reads the layout that the pane has at that moment.
  const whats = [...new Set([...parts, ...partOfPage].map(([, what]) => what))];
  for (const what of whats) {
    const sel = (list) => JSON.stringify(list.find(([, w]) => w === what)?.[0] ?? "");
    const pick = `(${pane}?.querySelector(".fm-part") ? ${sel(partOfPage)} : ${sel(parts)})`;
    check(await until(`${pick} === "" || !!${pane}?.querySelector(${pick})`, 10000), `${where} ${name}: ${what}`);
  }
  check(await until(`(${pane}?.querySelector(".fm-run-out")?.textContent ?? "") !== ""`), `${where} ${name}: the run gives an output`);
  const out = await js(`${pane}?.querySelector(".fm-run-out")?.textContent ?? ""`);
  check(!/^error/m.test(out), `${where} ${name}: the run gives no error: ${out.slice(0, 80)}`);
}

await send("Emulation.setDeviceMetricsOverride", { width: 1280, height: 900, deviceScaleFactor: 1, mobile: false });
for (const name of ["button", "winfo"]) {
  // The drop-down of the header field of a page of the reference.
  events.length = 0;
  await send("Page.navigate", { url: new URL("reference/place/", root).href });
  check(await until(`!!document.getElementById("site-q")`), `drop-down ${name}: the page has the header field`);
  await js(`document.getElementById("site-q").focus()`);
  await send("Input.insertText", { text: name });
  check(await until(`document.documentElement.dataset.fmReady === "1"`), `drop-down ${name}: the panel starts`);
  // The drop-down loads the data of the extensions, such as the model of
  // the ranking by meaning, after the panel starts, and then shows the
  // query again. The pane can then change its form: the part of the page
  // first, and the live window with the usage line after the data. So a
  // check before the data can wait for a part that the new pane does not
  // have (ztk Docs run of 2026-12-12 on main 85124eea): wait for
  // data-fm-data, the signal of panel.js after that pane.
  check(await until(`document.documentElement.dataset.fmData === "1"`), `drop-down ${name}: the panel has its data`);
  check(await until(`(${paneOf(".fm-pane-head a")}?.textContent ?? "") === ${JSON.stringify(name)}`), `drop-down ${name}: the pane shows ${name}`);
  await checkPane("drop-down", paneOf(".fm-pane-body"), name);
  let errs = errors();
  check(errs.length === 0, `drop-down ${name}: no error in the console ${errs.join(" | ")}`);
  // The search page.
  events.length = 0;
  await send("Page.navigate", { url: new URL(`search/?q=${name}`, root).href });
  check(await until(`document.documentElement.dataset.fmReady === "1"`), `search page ${name}: the panel starts`);
  check(await until(`document.documentElement.dataset.fmData === "1"`), `search page ${name}: the panel has its data`);
  check(await until(`(${paneOf(".fm-pane-head a")}?.textContent ?? "") === ${JSON.stringify(name)}`), `search page ${name}: the pane shows ${name}`);
  await checkPane("search page", paneOf(".fm-pane-body"), name);
  errs = errors();
  check(errs.length === 0, `search page ${name}: no error in the console ${errs.join(" | ")}`);
}
// The language of the menu (localStorage "ztk-docs-lang" of
// docs/site/tabs.js): the pane of `button` shows its example in Go, with
// no "Run it here", and the pane of `winfo`, which has no Go form, says
// that its code is in Tcl only.
await send("Page.navigate", { url: new URL("reference/place/", root).href });
await until(`!!document.getElementById("site-q")`);
await js(`localStorage.setItem("ztk-docs-lang", "Go")`);
for (const [url, name] of [["reference/place/", "button"], ["search/?q=button", ""], ["reference/place/", "winfo"]]) {
  const where = `Go ${url} ${name}`;
  events.length = 0;
  await send("Page.navigate", { url: new URL(url, root).href });
  if (name) {
    check(await until(`!!document.getElementById("site-q")`), `${where}: the page has the header field`);
    await js(`document.getElementById("site-q").focus()`);
    await send("Input.insertText", { text: name });
  }
  check(await until(`document.documentElement.dataset.fmReady === "1"`), `${where}: the panel starts`);
  check(await until(`document.documentElement.dataset.fmData === "1"`), `${where}: the panel has its data`);
  const pane = paneOf(".fm-pane-body");
  if ((name || "button") === "button") {
    check(await until(`!!${pane}?.querySelector('.ztk-lang-ex[data-lang="Go"] pre')`), `${where}: the example in Go`);
    check(!(await js(`!!${pane}?.querySelector(".fm-run")`)), `${where}: no "Run it here"`);
  } else {
    check(await until(`(${pane}?.querySelector(".lang-note")?.textContent ?? "").includes("Tcl only")`), `${where}: the note "in Tcl only"`);
  }
  const errs = errors();
  check(errs.length === 0, `${where}: no error in the console ${errs.join(" | ")}`);
}
// The pane of an option shows the block "Set and get" in the language of
// the menu (ztk#1868): the create, the set, and the get of -activebackground
// in Go, and the note of the binding that has no getter for -textvariable.
for (const [q, text, what] of [["button -activebackground", "GetActivebackground", "the getter in Go"], ["button -textvariable", "no getter", "the note of the missing getter"]]) {
  const where = `Go option ${q}`;
  events.length = 0;
  await send("Page.navigate", { url: new URL(`search/?q=${encodeURIComponent(q)}`, root).href });
  check(await until(`document.documentElement.dataset.fmReady === "1"`), `${where}: the panel starts`);
  check(await until(`document.documentElement.dataset.fmData === "1"`), `${where}: the panel has its data`);
  const pane = paneOf(".fm-pane-body");
  check(await until(`(${paneOf(".fm-pane-head a")}?.textContent ?? "") === ${JSON.stringify(q)}`), `${where}: the pane shows the option`);
  check(await until(`(${pane}?.querySelector(".ref-sg")?.textContent ?? "") === "Set and get"`), `${where}: the block Set and get`);
  check(await until(`(${pane}?.textContent ?? "").includes(${JSON.stringify(text)})`), `${where}: ${what}`);
  const err = await js(`${pane}?.querySelector("[data-ztk-error]")?.dataset.ztkError ?? ""`);
  check(err === "", `${where}: no error in the pane ${err}`);
  const errs = errors();
  check(errs.length === 0, `${where}: no error in the console ${errs.join(" | ")}`);
}
await js(`localStorage.removeItem("ztk-docs-lang")`);
child.kill();
console.log(failed ? `site-panel: ${failed} failed` : "site-panel: ok");
process.exit(failed ? 1 : 0);
