// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
//
// Runs scripts that never end their recursion in the web build (ztk.wasm)
// and checks that each one gives the error of Tcl and that the module works
// after it (ztk#2479). The interpreter must stop before two stacks end: the
// one of the module ("memory access out of bounds"), and the one of the
// browser ("Maximum call stack size exceeded"). After either one the
// module is dead.
// Usage: node tests/web-recursion.mjs zig-out/web/ztk.wasm
import fs from "node:fs";
import { giveFonts } from "./wasm-fonts.mjs";

const enc = new TextEncoder(), dec = new TextDecoder();
let onPrint = null;
const env = { ztk_now_ms: () => 0, ztk_wait: () => 0, ztk_print: () => onPrint?.() };
const mod = await WebAssembly.compile(fs.readFileSync(process.argv[2]));
for (const i of WebAssembly.Module.imports(mod)) if (i.kind === "function" && !(i.name in env)) env[i.name] = () => 0;

async function start() {
  const ex = (await WebAssembly.instantiate(mod, { env, ztcl_host: { dom: () => -1, web: () => -1 }, ztcl: { thread_create() {}, thread_send() {}, thread_end() {} } })).exports;
  giveFonts(ex);
  ex.ztk_init(800, 600, 2, true, false, false);
  return (script) => {
    const b = enc.encode(script);
    const p = ex.ztk_alloc(b.length);
    new Uint8Array(ex.memory.buffer, p, b.length).set(b);
    ex.ztk_eval(p, b.length);
    ex.ztk_free(p, b.length);
    return dec.decode(new Uint8Array(ex.memory.buffer, ex.ztk_result_ptr(), ex.ztk_result_len()).slice());
  };
}

const cases = {
  "a proc that calls itself": "proc rr {} rr; rr",
  "a call in the word of a call": "proc rr {} {list [rr]}; rr",
  "eval": "proc rr {} {eval {eval rr}}; rr",
  "uplevel and catch": "proc rr {} {if {[catch {uplevel 1 rr} m o]} {return -options $o $m}}; rr",
  "expr": "proc rr {} {expr {1 + [rr]}}; rr",
  "try, foreach, and switch": "proc rr {} {try {foreach x 1 {switch 1 {default {rr}}}} finally {set y 1}}; rr",
  "apply": "set ::f {{} {apply $::f}}; apply $::f",
  "a sort with a command": "proc rr {a b} {lsort -command rr {2 1}}; rr 1 2",
  "a trace of a variable": "proc rr {args} {upvar #0 v v; incr ::n; set ::w$::n 1; trace add variable ::w$::n write rr; set ::w$::n 2}; set ::n 0; rr",
  "a method": "oo::class create A {method m {} {[self] m}}; [A new] m",
  "a button": "button .b -command {.b invoke}; .b invoke",
  "an event": "bind . <<Deep>> {event generate . <<Deep>>}; event generate . <<Deep>>; set ::errorInfo",
  "a child interpreter": "interp create k; interp alias k up {} dn; proc dn {} {k eval up}; dn",
  "a high limit": "interp recursionlimit {} 1000000; proc rr {} {list [eval rr]}; rr",
};
let failed = 0;
for (const [name, script] of Object.entries(cases)) {
  let got;
  try {
    const run = await start();
    got = run(script);
    for (let i = 0; i < 3; i++) run(script);
    if (run("expr {6 * 7}") !== "42") got = "no 42 after it, but: " + got;
    else if (/too many nested evaluations/.test(got)) continue;
  } catch (e) { got = String(e); }
  console.log(`FAIL: web-recursion: ${name}: ${got.slice(0, 200)}`);
  failed++;
}
// JavaScript in the loop: each line of output runs a script that prints one.
try {
  const run = await start();
  let levels = 0, end = "";
  onPrint = () => {
    levels++;
    const r = run("puts x");
    if (r && !end) end = r;
  };
  run("puts x");
  onPrint = null;
  if (!/too many nested evaluations/.test(end) || levels < 50 || run("expr {6 * 7}") !== "42") throw new Error(`${levels} levels, then: ${end}`);
} catch (e) {
  console.log(`FAIL: web-recursion: a callback of JavaScript: ${String(e).slice(0, 200)}`);
  failed++;
}
if (failed) process.exit(1);
console.log(`PASS: web-recursion: ${Object.keys(cases).length + 1} kinds of endless recursion give an error, and the module goes on`);
