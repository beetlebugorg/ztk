// Tests the Interp of web/ztk.js in Node.js with a fake DOM (ztk#1404):
// the command `dom` is absent with no grant, the grant "dom" gives the
// command of ztcl with the checks of DomHost, an event of `dom on` runs
// its script, the limits stop a script, and `ztk::snapshot` draws a
// widget after loadFonts.
//
//   zig build wasm && node tests/web-dom.mjs zig-out/web/ztk.js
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

class El {
  constructor(tag, attrs = {}, text = "") {
    Object.assign(this, { tag, attrs: { ...attrs }, kids: [], parent: null, own: text, style: { setProperty() {}, getPropertyValue: () => "" } });
  }
  add(...kids) {
    for (const k of kids) {
      k.parent = this;
      this.kids.push(k);
    }
    return this;
  }
  get textContent() {
    return this.own + this.kids.map((k) => k.textContent).join("");
  }
  set textContent(t) {
    this.own = t;
    this.kids = [];
  }
  getAttribute(n) {
    return n in this.attrs ? this.attrs[n] : null;
  }
  setAttribute(n, v) {
    this.attrs[n] = v;
  }
  contains(e) {
    for (; e; e = e.parent) if (e === this) return true;
    return false;
  }
  get parentNode() {
    return this.parent;
  }
  get nodeType() {
    return 1;
  }
  get tagName() {
    return this.tag.toUpperCase();
  }
  matches(sel) {
    if (sel[0] === "#") return this.attrs.id === sel.slice(1);
    return this.tag === sel;
  }
  querySelectorAll(sel) {
    const out = [];
    const walk = (e) => e.kids.forEach((k) => (k.matches(sel) && out.push(k), walk(k)));
    walk(this);
    return out;
  }
  querySelector(sel) {
    return this.querySelectorAll(sel)[0] ?? null;
  }
  addEventListener(type, fn) {
    (this.on ??= {})[type] = fn;
  }
  removeEventListener(type, fn) {
    if (this.on?.[type] === fn) delete this.on[type];
  }
  fire(type, props = {}) {
    const ev = { type, target: this, ...props };
    for (let e = this; e; e = e.parent) e.on?.[type]?.(ev);
  }
}
const root = new El("div").add(new El("p", { id: "msg" }, "hello"));

// No grant: no command dom.
const plain = await Interp.create(pathToFileURL(resolve(js, "../ztk.wasm")));
check(plain.eval("info commands dom").result === "", "dom is absent by default");
check(plain.eval("expr {1 + 2}").result === "3", "eval");
plain.close();

let threw = false;
try {
  await Interp.create({ wasm: pathToFileURL(resolve(js, "../ztk.wasm")), allow: ["file"] });
} catch {
  threw = true;
}
check(threw, "no other grant");

const t = await Interp.create({ wasm: pathToFileURL(resolve(js, "../ztk.wasm")), allow: ["dom"], domRoot: root, computeLimit: 5_000_000 });
check(t.eval("dom text [dom query #msg]").result === "hello", "dom query and dom text");
const bad = t.eval("dom attr [dom query #msg] onclick alert(1)");
check(!bad.ok && /can run code/.test(bad.result), "DomHost refuses an event attribute");
check(!t.eval("dom html [dom query #msg] <b>x</b>").ok, "dom html needs dom-html");
t.eval("dom on [dom query #msg] click {set ::got %x}");
const done = new Promise((res) => (t.onEvents = res));
root.kids[0].fire("click", { clientX: 7 });
const r = await done;
check(r.ok && t.eval("set ::got").result === "7", "an event of dom on runs its script");
const loop = t.eval("while 1 {}");
check(!loop.ok, "the compute limit stops a loop");
check(t.eval("expr {2 * 3}").result === "6", "each eval has the limit again");
check(t.eval("puts hi").output === "hi\n", "the output of puts");
const timed = t.eval("time {expr 1} 3");
check(timed.ok && /^[\d.]+ microseconds per iteration$/.test(timed.result), "time measures with the clock of the page: " + timed.result);
await t.loadFonts();
const shot = t.eval("ttk::button .b -text Go; pack .b; ztk::snapshot .b");
check(shot.ok && shot.result.startsWith("iVBOR"), "ztk::snapshot after loadFonts: " + shot.result.slice(0, 80));
t.close();

if (failed) {
  console.error(`${failed} failed`);
  process.exit(1);
}
console.log("web dom ok");
