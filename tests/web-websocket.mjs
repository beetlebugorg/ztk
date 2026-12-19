// Tests ztcl::websocket in ztk.wasm with the grant "web:websocket": the
// bridge of web:: of ztcl (ztcl-web.mjs) on a fake WebSocket that echoes
// each message. The events of the WebSocket run in the module from the
// queue of the Interp.
//
//   node tests/web-websocket.mjs zig-out/web/ztk.js
//
// It needs `zig build wasm`.
//
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
import { pathToFileURL } from "node:url";
import { resolve } from "node:path";

const js = resolve(process.argv[2] || "zig-out/web/ztk.js");
const { Interp } = await import(pathToFileURL(js).href);
let failed = 0;
const check = (ok, what) => {
  if (!ok) {
    console.error(`FAIL ${what}`);
    failed++;
  }
};

class MessageEvent extends Event {
  constructor(type, init) {
    super(type);
    this.data = init.data;
  }
}
class CloseEvent extends Event {
  constructor(type, init) {
    super(type);
    this.code = init.code;
    this.reason = init.reason;
    this.wasClean = true;
  }
}
// A WebSocket that opens at the next turn and sends back each message.
const made = [];
class WebSocket extends EventTarget {
  constructor(url, protocols = []) {
    super();
    Object.assign(this, { url, protocols, readyState: 0, binaryType: "blob", sent: [] });
    made.push(this);
    setTimeout(() => {
      this.readyState = 1;
      this.dispatchEvent(new Event("open"));
    }, 1);
  }
  send(data) {
    if (this.readyState !== 1) throw new Error("InvalidStateError");
    this.sent.push(data);
    const copy = typeof data === "string" ? data : new Uint8Array(data).slice().buffer;
    setTimeout(() => this.dispatchEvent(new MessageEvent("message", { data: copy })), 1);
  }
  close(code, reason) {
    this.readyState = 3;
    setTimeout(() => this.dispatchEvent(new CloseEvent("close", { code, reason })), 1);
  }
}
const webRoot = { WebSocket, navigator: {} };
const tick = () => new Promise((res) => setTimeout(res, 5));
const until = async (cond, ms = 10000) => {
  const end = Date.now() + ms;
  while (!cond() && Date.now() < end) {
    await tick();
    t.runEvents();
  }
};

// With no grant there is no ztcl::websocket and no web::.
let t = await Interp.create({ wasm: new URL("ztk.wasm", pathToFileURL(js)) });
let r = t.eval("info commands web::new");
check(r.ok && r.result === "", `no web:: with no grant (got ${r.result})`);
t.close();

t = await Interp.create({ wasm: new URL("ztk.wasm", pathToFileURL(js)), allow: ["web:websocket"], webRoot });
const ev = (s) => t.eval(s);
r = ev("set ::got {}; proc got {tok type data} {lappend ::got [list $tok $type $data]}; set c [ztcl::websocket connect ws://example.test/chat -onmessage got]; lindex [ztcl::websocket state $c] 0");
check(r.ok && r.result === "connecting", `connect gives a token in the state connecting (got ${r.result})`);
check(made.length === 1 && made[0].url === "ws://example.test/chat", "connect makes a WebSocket of the page");
r = ev("ztcl::websocket send $c hello");
check(r.ok, `send before open waits for open (got ${r.result})`);
await until(() => ev("llength $::got").result === "1");
r = ev("set ::got");
check(r.result === `{${ev("set c").result} text hello}`, `the echo comes to -onmessage (got ${r.result})`);
check(ev("lindex [ztcl::websocket state $c] 0").result === "open", "the state is open after the open event");
// A binary message goes as bytes and comes back as bytes.
r = ev("ztcl::websocket send $c binary [binary format c3 {1 2 255}]");
check(r.ok, `send binary (got ${r.result})`);
await until(() => ev("llength $::got").result === "2");
r = ev("lassign [lindex $::got 1] tok type data; binary scan $data cu* v; list $type $v");
check(r.result === "binary {1 2 255}", `a binary echo (got ${r.result})`);
// A message that looks like Tcl syntax is data: it must not run as code.
const tricky = "a]} $x ; [error pwned] {\\";
made[0].dispatchEvent(new MessageEvent("message", { data: tricky }));
await until(() => ev("llength $::got").result === "3");
r = ev("lindex [lindex $::got 2] 1");
check(r.ok && r.result === "text", `a Tcl-like message keeps its type (got ${r.result})`);
r = ev("lindex [lindex $::got 2] 2");
check(r.ok && r.result === tricky, `a Tcl-like message is data (got ${JSON.stringify(r.result)})`);
r = ev("ztcl::websocket close $c 1000 bye");
check(r.ok, `close (got ${r.result})`);
t.close();

// A grant of a group that ztcl does not have fails at the start.
let err = "";
try {
  await Interp.create({ wasm: new URL("ztk.wasm", pathToFileURL(js)), allow: ["web:nosuch"], webRoot });
} catch (e) {
  err = String(e.message);
}
check(/nosuch/.test(err), `an unknown group fails (got ${err})`);

if (failed) {
  console.error(`${failed} failed`);
  process.exit(1);
}
console.log("ok: ztcl::websocket in ztk.wasm");
