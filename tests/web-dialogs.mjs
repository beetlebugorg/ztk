// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Checks the dialogs of ztk in a browser, in a headless Chromium through
// the DevTools protocol on a pipe. It opens the playground of a web
// build (zig-out/web) with a script that has one button for each -type
// of tk_messageBox, a button for tk_dialog, and a button for
// tk_chooseColor. The frame loop of the page runs in real time. For each
// type, a click on its button opens the dialog on its own layer (a
// toplevel in a canvas over the page, ztk#1397), and a key,
// a click, or a tap gives the answer. The check reads the answer of the
// command from the script, so the binding of the button must wait for
// the answer and then go on. It checks the layer and the grab while the
// dialog shows, the focus on the default button, Tab, Shift-Tab, Enter,
// Escape, a click and a tap on a button, and that the app gets clicks
// again after the dialog. Before these, a dialog at the top of the main
// script shows, and the script goes on after the answer. It prints one line
// for each check and exits with 1 when a check fails. With `--shots DIR`
// it writes a screenshot of each dialog to DIR.
// Use: node tests/web-dialogs.mjs <browser> <profile dir> <url of zig-out/web> [flag ...] [--shots DIR]
import { spawn } from "node:child_process";
import { mkdirSync, writeFileSync } from "node:fs";

const args = process.argv.slice(2);
let shots = null;
const k = args.indexOf("--shots");
if (k >= 0) {
  shots = args[k + 1];
  args.splice(k, 2);
  mkdirSync(shots, { recursive: true });
}
const [browser, profile, base, ...flags] = args;
const child = spawn(browser, [
  "--headless=new", "--no-sandbox", "--remote-debugging-pipe", `--user-data-dir=${profile}`,
  "--no-first-run", "--no-default-browser-check", ...flags, "about:blank",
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
    if (msg.method === "Runtime.exceptionThrown") process.stderr.write(`exception: ${msg.params.exceptionDetails.exception?.description ?? msg.params.exceptionDetails.text}\n`);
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
const sleep = (ms) => new Promise((res) => setTimeout(res, ms));
let failed = 0;
const check = (ok, what) => {
  console.log(`${ok ? "ok" : "FAIL"}: ${what}`);
  if (!ok) failed++;
};
setTimeout(() => { console.log("FAIL: the test did not end in 240 s"); child.kill(); process.exit(1); }, 240000);

const evalJs = async (expression) => {
  const r = await send("Runtime.evaluate", { expression, returnByValue: true, awaitPromise: true });
  return r.result?.result?.value;
};
// The result of a Tcl script. The script runs as a script of the event loop of a wait.
const tcl = (script) => evalJs(`window.ztk ? window.ztk.eval(${JSON.stringify(script)}).result : null`);
const mouse = async (type, x, y, button = "left") => send("Input.dispatchMouseEvent", { type, x, y, button, clickCount: 1 });
const click = async (x, y) => {
  await mouse("mouseMoved", x, y);
  await mouse("mousePressed", x, y);
  await mouse("mouseReleased", x, y);
};
const tap = async (x, y) => {
  await send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [{ x, y }] });
  await send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
};
const codes = { Enter: [13, "\r"], Escape: [27], Tab: [9] };
const key = async (name, shift = false) => {
  const [code, text] = codes[name];
  const modifiers = shift ? 8 : 0;
  await send("Input.dispatchKeyEvent", { type: "keyDown", key: name, code: name, windowsVirtualKeyCode: code, text, modifiers });
  await send("Input.dispatchKeyEvent", { type: "keyUp", key: name, code: name, windowsVirtualKeyCode: code, modifiers });
};
// The center of a widget in CSS pixels of the page. The canvas is at the
// top left of the page and the page has the scale 1.
const center = async (path) => {
  const g = (await tcl(`list [winfo rootx ${path}] [winfo rooty ${path}] [winfo width ${path}] [winfo height ${path}]`)) || "0 0 0 0";
  const [x, y, w, h] = g.split(" ").map(Number);
  return [x + w / 2, y + h / 2];
};
const shot = async (name) => {
  if (!shots) return;
  const r = await send("Page.captureScreenshot", { format: "png" });
  writeFileSync(`${shots}/${name}.png`, Buffer.from(r.result.data, "base64"));
};
const waitFor = async (script, want, ms = 3000) => {
  let got;
  for (let t = 0; t < ms; t += 50) {
    got = await tcl(script);
    if (got === want) return got;
    await sleep(50);
  }
  return got;
};

const script = String.raw`
wm geometry . 460x300
set answer none
set after 0
set i 0
foreach t {ok okcancel yesno yesnocancel retrycancel abortretryignore} ic {info warning question error info warning} {
    button .b$t -text $t -command [list ask $t $ic]
    grid .b$t -row [expr {$i / 3}] -column [expr {$i % 3}] -padx 4 -pady 4 -sticky ew
    incr i
}
button .bdialog -text tk_dialog -command {set ::answer [tk_dialog .d Question "Pick one" {} 1 A B C]; incr ::after}
button .bcolor -text color -command {set ::answer [tk_chooseColor -initialcolor #ff0000]; incr ::after}
button .bplain -text plain -command {set ::answer plain}
grid .bdialog .bcolor .bplain -padx 4 -pady 4 -sticky ew
proc ask {t ic} {
    set opts [list -type $t -icon $ic -title "Title $t" -message "The message of $t" -detail "The detail text."]
    if {$t eq "yesnocancel"} { lappend opts -default no }
    set ::answer [tk_messageBox {*}$opts]
    incr ::after
}
set ::top [tk_messageBox -type yesno -message "At the top of the script"]
`;
const code = Buffer.from(script, "utf8").toString("base64").replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");

const { result: { targetId } } = await send("Target.createTarget", { url: "about:blank" });
sessionId = (await send("Target.attachToTarget", { targetId, flatten: true })).result.sessionId;
await send("Emulation.setDeviceMetricsOverride", { width: 700, height: 500, deviceScaleFactor: 1, mobile: false });
await send("Emulation.setTouchEmulationEnabled", { enabled: true, maxTouchPoints: 5 });
await send("Runtime.enable");
await send("Page.navigate", { url: `${base}/index.html?size=460x300&light#code=${code}` });
for (let t = 0; t < 100 && !(await evalJs("document.getElementById('code').value.includes('tk_messageBox')")); t++) await sleep(100);
await evalJs("document.getElementById('run').click()");
for (let t = 0; t < 100 && !(await evalJs("Boolean(window.ztk)")); t++) await sleep(100);
const jspi = await evalJs("typeof WebAssembly.Suspending === 'function' && typeof WebAssembly.promising === 'function'");
if (!jspi) {
  console.log("SKIP: the browser has no JavaScript Promise Integration");
  child.kill();
  process.exit(77);
}
// The dialog at the top of the main script shows before the rest of the script ran.
await sleep(600);
const top = await tcl("list [winfo exists .__tk__messagebox] [winfo exists .bplain] [focus]");
const busy = await evalJs("window.ztk.waiting");
check(top === "1 1 .__tk__messagebox.yes" && busy === true, `a tk_messageBox at the top of the main script shows and the script waits (${top}, ${busy})`);
await shot("top");
await click(...(await center(".__tk__messagebox.no")));
const topAfter = await waitFor("list $::top [winfo exists .__tk__messagebox]", "no 0");
check(topAfter === "no 0", `a click on No ends the wait, and the main script goes on with the answer (${topAfter})`);

// type, the action, the answer, the focus at the start.
const cases = [
  ["ok", "Enter", "ok", "ok"],
  ["okcancel", "Escape", "cancel", "ok"],
  ["yesno", "Tab Enter", "no", "yes"],
  ["yesnocancel", "Enter", "no", "no"],
  ["retrycancel", "click cancel", "cancel", "retry"],
  ["abortretryignore", "tap ignore", "ignore", "abort"],
  ["abortretryignore", "ShiftTab Enter", "ignore", "abort"],
];
let n = 0;
for (const [type, action, want, focus] of cases) {
  const before = Number(await tcl("set ::after"));
  const [bx, by] = await center(`.b${type}`);
  await click(bx, by);
  await sleep(500);
  const m = ".__tk__messagebox";
  const state = await tcl(`list [winfo exists ${m}] [winfo toplevel ${m}] [grab current] [focus] $::after`);
  const layers = await evalJs(`document.querySelectorAll("[data-ztk-layers] canvas").length`);
  check(state === `1 ${m} ${m} ${m}.${focus} ${before}` && layers === 1, `${type}: the dialog shows on its layer with the grab and the focus on ${focus}, and the binding waits (${state}, ${layers} layer)`);
  await shot(`messagebox-${type}-${n++}`);
  // A click on another button of the app, under the grab of the dialog, invokes no command.
  const [px, py] = await center(".bplain");
  await click(px, py);
  await sleep(100);
  check(await tcl("set ::answer") !== "plain", `${type}: a click on a button of the app under the grab invokes no command`);
  for (const a of action.split(" ")) {
    if (a === "Enter" || a === "Escape" || a === "Tab") await key(a);
    else if (a === "ShiftTab") await key("Tab", true);
    else if (a === "click") await click(...(await center(`${m}.${action.split(" ")[1]}`)));
    else if (a === "tap") await tap(...(await center(`${m}.${action.split(" ")[1]}`)));
    await sleep(120);
  }
  const got = await waitFor("list $::answer $::after [winfo exists .__tk__messagebox] [grab current]", `${want} ${before + 1} 0 {}`);
  check(got === `${want} ${before + 1} 0 {}`, `${type}: ${action} gives ${want}, the binding goes on, and the dialog and the grab are gone (${got})`);
}

// tk_dialog with the default button 1, and Tab to the next button.
{
  const [bx, by] = await center(".bdialog");
  await click(bx, by);
  await sleep(500);
  check(await tcl("list [winfo exists .d] [focus]") === "1 .d.button1", "tk_dialog shows with the focus on its default button");
  await shot("tk_dialog");
  await key("Tab");
  await sleep(100);
  await key("Enter");
  const got = await waitFor("list $::answer [winfo exists .d]", "2 0");
  check(got === "2 0", `tk_dialog: Tab and Enter give 2 (${got})`);
}
// tk_chooseColor: Enter gives the initial color.
{
  const [bx, by] = await center(".bcolor");
  await click(bx, by);
  await sleep(500);
  check(await tcl("winfo exists .__tk__color") === "1", "tk_chooseColor shows");
  await shot("tk_chooseColor");
  await key("Enter");
  const got = await waitFor("list [string equal $::answer #ff0000] [winfo exists .__tk__color]", "1 0");
  check(got === "1 0", `tk_chooseColor: Enter gives the initial color (${got})`);
}
// After the dialogs, a click reaches the app.
{
  const [px, py] = await center(".bplain");
  await click(px, py);
  check(await waitFor("set ::answer", "plain") === "plain", "a click reaches the app after the dialogs");
}
child.kill();
process.exit(failed ? 1 : 0);
