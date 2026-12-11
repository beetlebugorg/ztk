// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Checks the threads of the web build in a headless Chromium (ztk#2262).
// tests/web-threads.html mounts an app with the grant "thread" and an
// app with no grant, and an app of `ztk bundle` with `allow thread` in
// its manifest. Each thread is a Web Worker with ztcl-async.wasm.
// The test makes a thread, sends it scripts with `thread::send -async`,
// gets a script of the thread in the main interpreter, runs a job of a
// pool, checks the errors of the commands that wait and of
// `-isolation process`, and checks that the app with no grant has no
// command `thread::create`.
//
// Use: node tests/web-threads.mjs <browser> <profile dir> <url of web-threads.html> [flag ...]
// tests/web-threads.sh serves the page next to the files of zig build wasm.
import { spawn } from "node:child_process";

const [browser, profile, url, ...flags] = process.argv.slice(2);
const child = spawn(browser, [
  "--headless=new", "--no-sandbox", "--remote-debugging-pipe", `--user-data-dir=${profile}`,
  "--no-first-run", "--no-default-browser-check", ...flags, "about:blank",
], { stdio: ["ignore", "ignore", "ignore", "pipe", "pipe"] });
const toBrowser = child.stdio[3];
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
let session;
const send = (method, params = {}) => new Promise((res) => {
  const id = nextId++;
  waiting.set(id, res);
  toBrowser.write(JSON.stringify({ id, method, params, ...(session ? { sessionId: session } : {}) }) + "\0");
});
const value = async (expression) => (await send("Runtime.evaluate", { expression, returnByValue: true, awaitPromise: true })).result?.result?.value;
const wait = (ms) => new Promise((res) => setTimeout(res, ms));
const timer = setTimeout(() => { console.log("FAIL: the test did not end in time"); child.kill(); process.exit(1); }, 120000);
let ok = true;
const expect = (what, good, got) => {
  console.log(`${good ? "ok" : "FAIL"}: ${what}${good ? "" : `: ${JSON.stringify(got)}`}`);
  ok &&= good;
};
// A script in the app: [code ok, result].
const tcl = async (script, app = "app") => {
  const r = await value(`window.${app}.evalAsync(${JSON.stringify(script)}).then((r) => [r.ok, r.result])`);
  return r ?? [false, "no result"];
};
// Runs `script` until it gives `want`, for at most 5 s: a reply of a worker comes between scripts.
const until = async (script, want) => {
  let r;
  for (let i = 0; i < 50; i++) {
    r = await tcl(script);
    if (r[0] && r[1] === want) return r[1];
    await wait(100);
  }
  return r[1];
};

const { result: { targetId } } = await send("Target.createTarget", { url: "about:blank" });
session = (await send("Target.attachToTarget", { targetId, flatten: true })).result.sessionId;
await send("Page.navigate", { url });
let ready;
for (let i = 0; i < 150 && !(ready = await value("window.ready")); i++) await wait(200);
expect("the two apps start", ready?.ok === true, ready);

expect("the package Thread", (await tcl("package present Thread"))[1] === "2.8.11", await tcl("package present Thread"));
expect("the main thread is tid0x1", (await tcl("thread::id"))[1] === "tid0x1", await tcl("thread::id"));
let r = await tcl("set t [thread::create {proc sq {x} {expr {$x * $x}}; thread::wait}]");
expect("thread::create gives an id", r[0] && /^tid0x[0-9a-f]+$/.test(r[1]), r);
r = await tcl("thread::exists $t");
expect("the thread exists", r[1] === "1", r);
r = await tcl("thread::send -async $t {sq 7} ::r");
expect("thread::send -async", r[0], r);
expect("the reply sets the variable", (await until("expr {[info exists ::r] ? $::r : {}}", "49")) === "49");
// A value keeps its kind: the list has its four items.
await tcl("thread::send -async $t {list 1 2.5 abc [list x y]} ::kinds");
expect("a list crosses", (await until("expr {[info exists ::kinds] ? [llength $::kinds] : 0}", "4")) === "4");
// An error of the thread: the variable gets the message.
await tcl("thread::send -async $t {error boom} ::e");
expect("an error crosses", (await until("expr {[info exists ::e] ? $::e : {}}", "boom")) === "boom");
// The thread sends a script to the main interpreter.
await tcl("thread::send -async $t [list thread::send -async [thread::id] {set ::back yes}]");
expect("a script of the thread runs in the main interpreter", (await until("expr {[info exists ::back] ? $::back : {}}", "yes")) === "yes");
// vwait gets the reply while the script waits.
r = await tcl("thread::send -async $t {sq 9} ::v; vwait ::v; set ::v");
expect("vwait gets the reply", r[0] && r[1] === "81", r);
// A pool runs a job in a worker.
await tcl("set p [tpool::create -maxworkers 2 -initcmd {proc tw {x} {expr {$x * 3}}}]; set j [tpool::post $p {tw 5}]");
expect("a job of a pool", (await until("catch {tpool::get $p $j} v; set v", "15")) === "15");
r = await tcl("thread::send $t {sq 2}");
expect("a send that waits names the limit", !r[0] && r[1] === "thread::send without -async needs a cross-origin isolated page (COOP and COEP headers)", r);
r = await tcl("thread::create -isolation process {}");
expect("-isolation process names the level", !r[0] && r[1] === "thread::create -isolation process: the WebAssembly build has only the level interp", r);
// The thread ends: thread::names has the main thread only.
await tcl("thread::release $t; tpool::release $p");
expect("the threads end", (await until("llength [thread::names]", "1")) === "1");
let b;
for (let i = 0; i < 50 && (b = await tcl("expr {[info exists ::r] ? $::r : {}}", "bundled"))[1] !== "36"; i++) await wait(100);
expect("an app with allow thread in its manifest runs a thread", b[1] === "36", b);
r = await tcl("info commands thread::create", "plain");
expect("an app with no grant has no thread::create", r[0] && r[1] === "", r);
const logs = await value("window.logs");
// The log has the two errors that the test asks for, and no other.
const expected = /cross-origin isolated page|only the level interp/;
expect("no other error in the log", !logs.some((t) => /error/i.test(t) && !expected.test(t)), logs);

clearTimeout(timer);
child.kill();
console.log(ok ? "web-threads: all passed" : "web-threads: FAILED");
process.exit(ok ? 0 : 1);
