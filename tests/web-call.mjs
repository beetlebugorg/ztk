// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Checks `app.call`, `app.callAsync`, and `app.tcl` of web/ztk.js
// (ztk#1138) in a headless Chromium, through the DevTools protocol on a
// pipe. The page mounts apps with an import of ztk.js. The words of a
// call never run as code. An error is a TclError. A function is a
// callback, and its command ends with its widget. A command that waits
// gives a promise, and with no JSPI the promise rejects.
// Use: node tests/web-call.mjs <browser> <profile dir> <url of zig-out/web> [flag ...]
import { spawn } from "node:child_process";

const [browser, profile, base, ...flags] = process.argv.slice(2);
const child = spawn(browser, [
  "--headless=new", "--no-sandbox", "--remote-debugging-pipe", `--user-data-dir=${profile}`,
  "--no-first-run", "--no-default-browser-check", ...flags, "about:blank",
], { stdio: ["ignore", "ignore", "ignore", "pipe", "pipe"] });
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
let sessionId;
const send = (method, params = {}) => new Promise((res) => {
  const id = nextId++;
  waiting.set(id, res);
  child.stdio[3].write(JSON.stringify({ id, method, params, ...(sessionId ? { sessionId } : {}) }) + "\0");
});
setTimeout(() => { console.log("FAIL: the test did not end in 60 s"); child.kill(); process.exit(1); }, 60000);

// Runs in the page. Gives [ok, what] of each check.
async function inPage(base) {
  const ztk = await import(`${base}/ztk.js`);
  const out = [];
  const check = (ok, what) => out.push([Boolean(ok), what]);
  const same = (got, want, what) => check(got === want, got === want ? what : `${what}: ${JSON.stringify(got)}, want ${JSON.stringify(want)}`);
  const error = async (f) => { try { await f(); return null; } catch (e) { return e; } };
  const until = async (f) => { for (let i = 0; i < 200 && !f(); i++) await new Promise((res) => setTimeout(res, 20)); return f(); };
  document.body.innerHTML = '<div id="a" style="width:400px;height:300px"></div><div id="b" style="width:400px;height:300px"></div>';
  const el = document.getElementById("a");
  const app = await ztk.mount(el, { renderer: "cpu", computeLimit: 2000000, log: () => {} });

  // The example of the issue.
  app.tcl.package.require("Tk");
  same(app.tcl.label(".foo", "-text", "Hello World"), ".foo", "a method gives the result of its command");
  app.tcl.pack(".foo");
  same(app.tcl.winfo.manager(".foo"), "pack", "a subcommand is a property");

  // Words, not code.
  const nasty = ["a b", "[set ::bad 1]", "{", "}", "a}{b", "$::tcl_version", "\"", "\\", "a\nb", "x; set ::bad 1", "\n", "#", "", "-", "﻿x", "é \u{1f600}", "a\0b"];
  for (const v of nasty) {
    app.call(".foo", "configure", "-text", v);
    same(app.tcl[".foo"].cget("-text"), v, `the word ${JSON.stringify(v)}`);
  }
  same(app.tcl.info.exists("::bad"), "0", "no word ran as code");
  check((await error(() => app.call("set ::bad 1"))) instanceof ztk.TclError, "the name of a command is one word");
  same(app.tcl.llength(nasty), String(nasty.length), "an array is a list");
  same(nasty.every((v, i) => app.tcl.lindex(nasty, i) === v), true, "the items of a list");
  same(app.tcl.lindex([1, [true, ["[x]"]]], 1, 1, 0), "[x]", "a list in a list");
  same(app.tcl.expr(6, "*", 7n), "42", "numbers");
  const e = await error(() => app.tcl.error("a message", "some info", ["MY", "CODE"]));
  check(e instanceof ztk.TclError && e.message === "a message" && e.code === "MY CODE" && e.info.startsWith("some info"), `the fields of an error: ${e?.message} | ${e?.code} | ${e?.info}`);
  for (const bad of [null, undefined, {}]) check((await error(() => app.tcl.set("x", bad))) instanceof TypeError, `a TypeError for ${bad}`);
  check((await error(() => app.call())) instanceof TypeError, "a call with no words");
  let deep = "x";
  for (let i = 0; i < 1000; i++) deep = [deep];
  check(/arrays in an array/.test((await error(() => app.tcl.llength(deep)))?.message), "the limit of nested arrays");

  // Callbacks.
  const names = () => app.eval("info commands ::ztk::js::*").result;
  let clicks = 0;
  app.tcl.button(".b", "-command", () => { clicks++; return ["a b", "[c]"]; });
  same(app.tcl[".b"].invoke(), "{a b} {[c]}", "the result of a function");
  same(clicks, 1, "a function runs one time");
  app.tcl.pack(".b");
  let seen = null;
  app.tcl.bind(".b", "<<Try>>", [(...a) => { seen = a; }, "%W", "$x [y]"]);
  app.tcl.update();
  app.tcl.event.generate(".b", "<<Try>>");
  same(JSON.stringify(seen), JSON.stringify([".b", "$x [y]"]), "the arguments of a function in a list");
  app.tcl[".b"].configure("-command", () => { throw new Error("no [exit] $x"); });
  same((await error(() => app.tcl[".b"].invoke()))?.message, "no [exit] $x", "an error of a function");
  app.tcl[".b"].configure("-command", () => app.tcl.set("inner", app.tcl.string.length("a b")));
  same(app.tcl[".b"].invoke(), "3", "a call in a function");
  app.tcl[".b"].configure("-command", () => app.tcl.destroy(".b"));
  app.tcl[".b"].invoke();
  same(app.tcl.winfo.exists(".b"), "0", "a function destroys its widget");
  same(names(), "", "the commands end with the widget");
  check(await error(() => app.tcl.button(".c", "-nosuch", () => {})), "a bad option");
  same(names(), "", "a call that fails keeps no command");
  // A call in a function counts down from the limit of the call around it.
  app.tcl.set("cb", "");
  app.tcl.proc("loop", ["f"], "while 1 {$f}");
  check(/limit/.test((await error(() => app.tcl.loop(() => app.tcl.set("x", 1))))?.message), "the compute limit holds in a function");

  // Commands that wait.
  const jspi = typeof WebAssembly.Suspending === "function";
  if (jspi) {
    const p = app.tcl.tkwait("window", ".foo");
    check(p instanceof Promise, "tkwait gives a promise");
    let done = false;
    p.then(() => { done = true; });
    await new Promise((res) => setTimeout(res, 100));
    check(!done && app.waiting, "tkwait waits");
    check(/another call of the app waits/.test((await error(() => app.tcl.vwait("::never")))?.message), "a second wait rejects");
    app.tcl.destroy(".foo");
    same(await p, "", "tkwait ends with the window");
    app.eval("proc later {v} {after 20 [list set ::r $v]; vwait ::r; return $::r}");
    same(await app.callAsync("later", "$a [b]"), "$a [b]", "callAsync of a proc that waits");
    check((await error(() => app.callAsync("later")))?.code?.startsWith("TCL WRONGARGS"), "an error of callAsync");
    // A dialog that a function of a frame opens.
    let answer = null;
    app.tcl.after(1, async () => { answer = await app.tcl.tk_messageBox("-type", "yesno", "-message", "a [b] $c"); });
    const shown = await until(() => app.eval("grab current").result !== "");
    check(shown, "a dialog opens from a function of a timer");
    app.eval("set d [grab current]; event generate [focus] <Return>");
    await until(() => answer !== null);
    same(answer, "yes", "the answer of the dialog");
  }
  // destroy in a function of a binding.
  app.tcl.button(".close", "-command", () => app.destroy());
  app.tcl.after(1, ".close invoke");
  check(await until(() => !el.querySelector("canvas")), "a function destroys the app");
  check(await error(() => app.tcl.set("x", 1)), "a call after destroy throws");

  // A browser with no JSPI.
  const { Suspending } = WebAssembly;
  delete WebAssembly.Suspending;
  const plain = await ztk.mount(document.getElementById("b"), { renderer: "cpu", script: "label .foo; pack .foo", log: () => {} });
  same(plain.tcl.string.length("a b"), "3", "a call with no JSPI");
  const w = plain.tcl.tkwait("window", ".foo", () => {});
  check(w instanceof Promise && /JSPI/.test((await error(() => w))?.message), "a wait with no JSPI names JSPI");
  let gone = 0;
  plain.tcl.after(1, () => { gone++; plain.destroy(); });
  check(await until(() => gone === 1 && !document.querySelector("#b canvas")), "a function destroys the app in a frame with no JSPI");
  WebAssembly.Suspending = Suspending;
  return { out, jspi };
}

const { result: { targetId } } = await send("Target.createTarget", { url: "about:blank" });
sessionId = (await send("Target.attachToTarget", { targetId, flatten: true })).result.sessionId;
await send("Page.enable");
// A file of the same server, so the import and the fetches have its origin.
await send("Page.navigate", { url: `${base}/ztk.js` });
let r;
for (let i = 0; i < 100; i++) {
  r = await send("Runtime.evaluate", { expression: "location.href + document.readyState", returnByValue: true });
  if (r.result?.result?.value?.startsWith(base) && r.result.result.value.endsWith("complete")) break;
  await new Promise((res) => setTimeout(res, 50));
}
r = await send("Runtime.evaluate", { expression: `(${inPage})(${JSON.stringify(base)})`, awaitPromise: true, returnByValue: true });
child.kill();
const v = r.result?.result?.value;
if (!v) {
  console.log(`FAIL: the page: ${r.result?.exceptionDetails?.exception?.description ?? JSON.stringify(r)}`);
  process.exit(1);
}
for (const [ok, what] of v.out) console.log(`${ok ? "ok" : "FAIL"}: ${what}`);
if (!v.jspi) console.log("SKIP: no JSPI in this browser, so no command waited");
process.exit(v.out.every(([ok]) => ok) ? 0 : 1);
