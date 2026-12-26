// Checks one ztk.wasm with the app inside (`ztk bundle --target wasm`):
// the app of the bundle, mounted at //zipfs:/app and sourced after a
// prefix script, draws the same frame with the CPU renderer as the same
// script through ztk_eval of the plain ztk.wasm. Also checks that the
// prefix script runs first and that the plain module has no app.
// Use: node tests/web-bundle.mjs PLAIN.wasm BUNDLE.wasm SCRIPT.tcl
//      node tests/web-bundle.mjs --app BUNDLE.wasm EXPECTED-OUTPUT
//      node tests/web-bundle.mjs --mount-error BUNDLE.wasm TEXT...
// The second form runs an app of several files (a sourced file and a
// style sheet of the bundle) and checks its output. The third form wants
// an error of the mount with each TEXT in it.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
import { giveFonts, fontImports } from "./wasm-fonts.mjs";
import { tclWord } from "../web/ztk.js";
import fs from "node:fs";

const args = process.argv.slice(2);
const dec = new TextDecoder();
const enc = new TextEncoder();
let failed = 0;
const check = (ok, what) => {
  console.log(`${ok ? "ok" : "FAIL"}: ${what}`);
  if (!ok) failed++;
};

async function open(path) {
  let printed = "";
  let ex;
  const { instance } = await WebAssembly.instantiate(fs.readFileSync(path), {
    ztcl_host: { dom: () => -1, web: () => -1 }, ztcl: { thread_create: () => {}, thread_send: () => {}, thread_end: () => {} },
    env: { ...fontImports, ztk_now_ms: () => 0, ztk_wait: () => 0, ztk_image_decode: () => 3, ztk_image_pixels: () => {}, ztk_print: (p, n) => (printed += dec.decode(new Uint8Array(ex.memory.buffer, p, n))) },
  });
  ex = instance.exports;
  const result = () => dec.decode(new Uint8Array(ex.memory.buffer, ex.ztk_result_ptr(), ex.ztk_result_len()));
  const evalText = (text) => {
    const b = enc.encode(text);
    const p = ex.ztk_alloc(Math.max(1, b.length));
    new Uint8Array(ex.memory.buffer, p, b.length).set(b);
    const code = ex.ztk_eval(p, b.length);
    ex.ztk_free(p, Math.max(1, b.length));
    return { ok: code === 0, result: result() };
  };
  giveFonts(ex);
  if (!ex.ztk_init(320, 200, 1, false, false)) throw new Error("ztk_init");
  ex.ztk_cpu(true);
  const frame = () => {
    ex.ztk_frame(16);
    const w = ex.ztk_scene_width();
    const h = ex.ztk_scene_height();
    return { w, h, px: Buffer.from(new Uint8Array(ex.memory.buffer, ex.ztk_image(), w * h * 4)) };
  };
  return { ex, evalText, result, frame, printed: () => printed };
}

if (args[0] === "--mount-error") {
  const app = await open(args[1]);
  const code = app.ex.ztk_bundle_mount();
  const text = app.result();
  check(code === 1 && args.slice(2).every((w) => text.includes(w)), `the error of a first script: ${text}`);
  process.exit(failed ? 1 : 0);
}
if (args[0] === "--app") {
  const app = await open(args[1]);
  check(app.ex.ztk_bundle_mount() === 0, `ztk_bundle_mount: ${app.result()}`);
  const r = app.evalText(`source ${tclWord(app.result())}`);
  check(r.ok, `the app of several files runs: ${r.result}`);
  check(app.printed() === args[2] + "\n", `its output: ${JSON.stringify(app.printed())}`);
  const f = app.frame();
  check(f.w > 0 && f.h > 0, `a frame of ${f.w}x${f.h}`);
  process.exit(failed ? 1 : 0);
}
const [plainPath, bundlePath, scriptPath] = args;
const script = fs.readFileSync(scriptPath, "utf8");
const plain = await open(plainPath);
check(plain.ex.ztk_bundle_has() === 0, "the plain ztk.wasm has no app");
check(plain.ex.ztk_bundle_mount() === 1 && plain.result() === "the module has no app", "mount of the plain module is an error");
check(plain.evalText(script).ok, "the script runs through ztk_eval");
const a = plain.frame();

const bundle = await open(bundlePath);
check(bundle.ex.ztk_bundle_has() === 1, "the bundle has an app");
check(bundle.ex.ztk_bundle_mount() === 0, `ztk_bundle_mount: ${bundle.result()}`);
const main = bundle.result();
check(main.startsWith("//zipfs:/app/"), `the main script is in the bundle: ${main}`);
// The variables of a script, as wish sets them (#923).
const vars = bundle.evalText("list $::argc [llength $::argv] $::argv0");
check(vars.ok && vars.result === `0 0 ${main}`, `argc, argv, and argv0: ${vars.result}`);
check(bundle.evalText("set ::prefix 1").ok, "a prefix script runs before the app");
const r = bundle.evalText(`source ${main}`);
check(r.ok, `the app runs: ${r.result}`);
check(bundle.evalText("set ::prefix").result === "1", "the variable of the prefix script stays");
check(bundle.printed() === plain.printed() && bundle.printed().length > 0, `the same output: ${JSON.stringify(bundle.printed())}`);
const b = bundle.frame();
check(a.w === b.w && a.h === b.h && a.px.equals(b.px), `the same frame (${a.w}x${a.h})`);
// A live region and ztk::announce (ztk#2466): the node has its role and
// its politeness, and the page gets each text once.
const ex = plain.ex;
const json = (n, ptr) => JSON.parse(dec.decode(new Uint8Array(ex.memory.buffer, ptr(), n)));
check(plain.evalText("label .live -text {}; pack .live; ztk::accessible .live -role status").ok, "a label with the role status");
plain.frame();
json(ex.ztk_announced(), ex.ztk_announced_ptr);
check(plain.evalText("ztk::announce Saved -politeness assertive; .live configure -text {2 items}").ok, "an announcement and a new text");
plain.frame();
const node = json(ex.ztk_a11y(), ex.ztk_a11y_ptr).find((n) => n.path === ".live");
check(node?.role === "status" && node?.live === "polite", `the node of the live region: ${JSON.stringify(node)}`);
const said = json(ex.ztk_announced(), ex.ztk_announced_ptr);
check(JSON.stringify(said) === '[["assertive","Saved"],["polite","2 items"]]', `the texts said: ${JSON.stringify(said)}`);
check(json(ex.ztk_announced(), ex.ztk_announced_ptr).length === 0, "each text once");
process.exit(failed ? 1 : 0);
