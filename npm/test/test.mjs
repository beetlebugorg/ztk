// Tests the npm package as a project installs it. npm/test/run.mjs
// copies this file into a new project, installs the package tarball,
// and runs `node test.mjs`. The name of the package comes from the
// dependencies of that project. Node.js has no DOM, so this test runs
// ztk.wasm through its exports with the CPU renderer.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
import fs from "node:fs";

const deps = JSON.parse(fs.readFileSync(new URL("./package.json", import.meta.url), "utf8")).dependencies;
const name = Object.keys(deps).find((d) => d.endsWith("/ztk") || d === "ztk");
const ztk = await import(name);

let failed = 0;
let passed = 0;
const check = (ok, what) => {
  if (ok) passed++;
  else {
    console.error(`FAIL ${what}`);
    failed++;
  }
};

check(typeof ztk.mount === "function" && typeof ztk.start === "function", "mount and start are exports");
check(JSON.stringify(ztk.renderers) === '["webgpu","webgl2","cpu"]', "renderers");
check(ztk.wasmURL().href === import.meta.resolve(`${name}/ztk.wasm`), "wasmURL is the file of the package");
const pkg = JSON.parse(fs.readFileSync(new URL(import.meta.resolve(`${name}/package.json`)), "utf8"));
check(pkg.name === name && /^\d+\.\d+\.\d+/.test(pkg.version), "package.json entry");
for (const f of ["webgpu.js", "ztcl.mjs", "ztcl-web.mjs", "webidl-table.mjs", "ztcl-thread-worker.mjs", "ztcl-async.wasm", "LICENSE", "NOTICE", "licenses/LICENSE-Inter.txt", "licenses/LICENSE-JetBrainsMono.txt", "licenses/ztcl/LICENSE", "fonts/InterVariable.ttf", "fonts/JetBrainsMonoVariable.ttf"]) {
  check(fs.existsSync(new URL(f, import.meta.resolve(`${name}/package.json`))), `${f} is in the package`);
}

// compileModule reads the file in Node.js and compiles it one time.
const module = await ztk.compileModule();
check(module instanceof WebAssembly.Module, "compileModule() with no URL");
check((await ztk.compileModule()) === module, "compileModule caches the module");

// mount needs an element.
let rejected = false;
try {
  await ztk.mount(null, {});
} catch {
  rejected = true;
}
check(rejected, "mount(null) rejects");

// The interpreter and the widgets, with the CPU renderer.
let printed = "";
const dec = new TextDecoder();
const enc = new TextEncoder();
let ex;
// The module imports ztcl_host.dom and ztcl_host.web for the commands dom and web:: of ztcl (ztk#1404),
// and the calls "ztcl" of the threads of ztcl (ztk#2262).
// With no grant, these commands do not exist, so no call comes.
const instance = await WebAssembly.instantiate(module, {
  env: { ztk_font_wait: () => {}, ztk_part_wait: () => 0, ztk_pick: () => 0, ztk_share: () => 1, ztk_js_call: () => 1, ztk_js_drop: () => {}, ztk_text_open: () => -1, ztk_text_metrics: () => {}, ztk_text_glyph: () => 0, ztk_text_advance: () => 0, ztk_text_shape: () => 0, ztk_text_glyphs: () => {}, ztk_text_raster: () => {}, ztk_text_color: () => 0, ztk_text_pixels: () => {}, ztk_webview: () => {}, ztk_now_ms: () => 0, ztk_wait: () => 0, ztk_image_decode: () => 3, ztk_image_pixels: () => {}, ztk_print: (p, n) => (printed += dec.decode(new Uint8Array(ex.memory.buffer, p, n))) },
  ztcl_host: { dom: () => -1, web: () => -1 }, ztcl: { thread_create: () => {}, thread_send: () => {}, thread_end: () => {} },
});
ex = instance.exports;
const evalText = (text) => {
  const b = enc.encode(text);
  const p = ex.ztk_alloc(Math.max(1, b.length));
  new Uint8Array(ex.memory.buffer, p, b.length).set(b);
  const code = ex.ztk_eval(p, b.length);
  ex.ztk_free(p, Math.max(1, b.length));
  return { ok: code === 0, result: dec.decode(new Uint8Array(ex.memory.buffer, ex.ztk_result_ptr(), ex.ztk_result_len())) };
};
// The module has no font of its own: the page gives the three files of
// the package (ztk#845).
for (const [slot, f] of ztk.FONT_FILES.entries()) {
  const b = await ztk.fontBytes(new URL(`fonts/${f}`, import.meta.resolve(`${name}/package.json`)));
  const p = ex.ztk_alloc(b.length);
  new Uint8Array(ex.memory.buffer, p, b.length).set(b);
  check(ex.ztk_font_set(slot, p, b.length), `font ${f}`);
}
check(ex.ztk_init(320, 200, 1, false, false), "ztk_init");
ex.ztk_cpu(true);
check(evalText("expr {6 * 7}").result === "42", "Tcl eval");
check(evalText("button .b -text Hello; label .l -text World; pack .b .l; winfo children .").result === ".b .l", "Tk widgets");
check(!evalText("nosuchcommand").ok, "error result");
const quads = ex.ztk_frame(16);
check(quads > 0, "a frame has quads");
const w = ex.ztk_scene_width();
const h = ex.ztk_scene_height();
const px = new Uint8Array(ex.memory.buffer, ex.ztk_image(), w * h * 4);
const colors = new Set();
for (let i = 0; i < px.length; i += 4) colors.add((px[i] << 16) | (px[i + 1] << 8) | px[i + 2]);
check(w > 0 && h > 0 && colors.size > 10, "the CPU renderer draws the window");
const a11yLen = ex.ztk_a11y();
const a11y = JSON.parse(dec.decode(new Uint8Array(ex.memory.buffer, ex.ztk_a11y_ptr(), a11yLen)));
check(a11y.map((n) => n.kind).join() === "window,button,label", "accessible roles");

// Interp in Node.js: with no grant the command dom does not exist. Node.js
// has no DOM, so the grant dom with no domRoot gives a clear error.
const interp = await ztk.Interp.create(module);
check(interp.eval("expr {1 + 2}").result === "3", "Interp eval");
check(interp.eval("info commands dom").result === "", "no command dom with no grant");
check(!interp.eval("dom query body").ok, "dom with no grant is an error");
interp.close();
let domError = "";
try {
  await ztk.Interp.create(module, { allow: ["dom"] });
} catch (e) {
  domError = String(e.message);
}
check(domError.includes("no domRoot and no document.body"), `the grant dom with no DOM gives a clear error: ${domError}`);

console.log(`${passed} passed, ${failed} failed`);
process.exit(failed ? 1 : 0);
