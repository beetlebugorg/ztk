// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Tests the clipboard of the system in the web build (web/ztk.js): Copy,
// Cut, and Paste of the browser (the keys of the system, sent through the
// DevTools Protocol as a real key press) reach the widget with the focus,
// and the text goes to and from the clipboard of the system.
// Use: node tests/clipboard-web.mjs <chromium> <zig-out/web>   (after: zig build wasm)
import { spawn } from "node:child_process";
import { cpSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const [browser, web] = process.argv.slice(2);
if (!browser || !web) { console.log("Use: node tests/clipboard-web.mjs <chromium> <zig-out/web>"); process.exit(2); }
// A copy of the web build with a page of a text widget and an entry.
const dir = mkdtempSync(join(tmpdir(), "ztk-clip-"));
cpSync(web, dir, { recursive: true });
writeFileSync(join(dir, "clip.html"), `<!doctype html><meta charset=utf-8><div id=app style="width:400px;height:200px"></div>
<script type=module>
import * as ztk from "./ztk.js";
window.zapp = await ztk.mount(document.getElementById("app"), {
  script: "text .t -width 30 -height 5; pack .t; .t insert end {hello [world] \\$x}; entry .e; pack .e",
});
window.ready = true;
</script>`);
const port = 20000 + Math.floor(Math.random() * 20000);
const dport = port + 1;
const srv = spawn("python3", ["-m", "http.server", String(port), "--bind", "127.0.0.1", "-d", dir], { stdio: "ignore", detached: true });
const prof = join(dir, "profile");
const ch = spawn(browser, ["--headless=new", `--remote-debugging-port=${dport}`, `--user-data-dir=${prof}`, "about:blank"], { stdio: "ignore", detached: true });
let list; for (let i = 0; i < 50; i++) { try { list = await (await fetch(`http://127.0.0.1:${dport}/json`)).json(); if (list.length) break; } catch {} await sleep(200); }
const ws = new WebSocket(list.find((t) => t.type === "page").webSocketDebuggerUrl);
await new Promise((r) => ws.addEventListener("open", r));
let id = 0; const wait = new Map();
const send = (method, params = {}) => new Promise((r) => { const i = ++id; wait.set(i, r); ws.send(JSON.stringify({ id: i, method, params })); });
ws.addEventListener("message", (e) => { const m = JSON.parse(e.data); if (m.method === "Runtime.exceptionThrown") console.log("PAGE EXC", JSON.stringify(m.params.exceptionDetails).slice(0, 300)); if (m.method === "Runtime.consoleAPICalled") console.log("CONSOLE", JSON.stringify(m.params.args.map(a => a.value ?? a.description)).slice(0, 300)); if (m.method === "Network.loadingFailed") console.log("NETFAIL", m.params.errorText); if (m.id && wait.has(m.id)) { wait.get(m.id)(m.result ?? m.error); wait.delete(m.id); } });
const ev = async (x) => { const r = await send("Runtime.evaluate", { expression: x, awaitPromise: true, returnByValue: true }); if (r.exceptionDetails) console.log("EXC", r.exceptionDetails.exception?.description?.slice(0, 200)); return r.result?.value; };
await sleep(800);
await send("Runtime.enable"); await send("Network.enable");
await send("Emulation.setFocusEmulationEnabled", { enabled: true });
await send("Browser.grantPermissions", { origin: `http://127.0.0.1:${port}`, permissions: ["clipboardReadWrite", "clipboardSanitizedWrite"] });
await send("Page.navigate", { url: `http://127.0.0.1:${port}/clip.html` });
for (let i = 0; i < 120 && !(await ev("window.ready === true")); i++) await sleep(250);
const input = `document.querySelector("textarea, input")`;
let fails = 0;
const cmd = async (name, key, code) => {
  await ev(`document.querySelector("textarea").focus()`);
  await send("Input.dispatchKeyEvent", { type: "keyDown", modifiers: 2, key, code, windowsVirtualKeyCode: key.toUpperCase().charCodeAt(0), commands: [name] });
  await send("Input.dispatchKeyEvent", { type: "keyUp", modifiers: 2, key, code, windowsVirtualKeyCode: key.toUpperCase().charCodeAt(0) });
  await sleep(200);
};
const ok = (name, c, got) => { if (!c) fails++; console.log(`${c ? "ok" : "FAIL"} ${name}${c ? "" : ": " + JSON.stringify(got)}`); };
// Copy from the text widget.
await ev(`zapp.eval("focus .t; .t tag add sel 1.0 {1.0 lineend}")`); await cmd("copy", "c", "KeyC");
let clip = await ev("navigator.clipboard.readText()");
ok("copy of a text widget goes to the system clipboard", clip === "hello [world] $x", clip);
// The key of Copy selects the copied text in the field of the widget before
// the copy runs, so a browser that copies through its Edit menu (Firefox
// on macOS) has a selection to copy. The field then has the text of the
// widget again (ztk#2031, ztk#1224).
await ev(`window.seen = null; addEventListener("copy", () => { const a = document.activeElement; window.seen = a.value.slice(a.selectionStart, a.selectionEnd); }, { capture: true, once: true })`);
await ev(`zapp.eval("focus .t; .t tag remove sel 1.0 end; .t tag add sel 1.0 1.5")`); await cmd("copy", "c", "KeyC");
const sel = await ev("window.seen");
ok("the key of Copy selects the text in the field", sel === "hello", sel);
const left = await ev(`document.activeElement.value === zapp.eval(".t get 1.0 end-1c").result`);
ok("the field has the text of the widget after the copy", left, left);
// Cut from the entry.
await ev(`zapp.eval(".e insert 0 {cut me}; focus .e; .e selection range 0 3")`); await cmd("cut", "x", "KeyX");
clip = await ev("navigator.clipboard.readText()");
ok("cut of an entry goes to the system clipboard", clip === "cut", clip);
ok("cut removes the text", (await ev(`zapp.eval(".e get").result`)) === " me", await ev(`zapp.eval(".e get")`));
// Copy with no selection keeps the clipboard.
await ev(`zapp.eval("focus .t; .t tag remove sel 1.0 end")`); await cmd("copy", "c", "KeyC");
clip = await ev("navigator.clipboard.readText()");
ok("copy with no selection keeps the clipboard", clip === "cut", clip);
// Paste from the system.
await ev(`navigator.clipboard.writeText("from {system} [x]")`);
await ev(`zapp.eval(".e delete 0 end; focus .e")`); await cmd("paste", "v", "KeyV");
const got = await ev(`zapp.eval(".e get")`);
ok("paste of the system clipboard", String(got?.result).includes("from {system} [x]"), got);
ws.close();
// Each process of the browser and the server is in its own group.
for (const p of [ch, srv]) { try { process.kill(-p.pid); } catch {} }
await sleep(300);
rmSync(dir, { recursive: true, force: true });
process.exit(fails ? 1 : 0);
