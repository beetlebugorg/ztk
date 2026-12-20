// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
//
// Evals one script of 1.5 MB 60 times in the web build (ztk.wasm), as a
// page that gives its app data through eval does, and checks that the
// memory of the module after 60 evals stays within 16 MB of its size
// after 20 (ztk#2379). Usage: node tests/web-memory.mjs zig-out/web/ztk.wasm
import fs from "node:fs";
import { giveFonts } from "./wasm-fonts.mjs";

const enc = new TextEncoder();
const env = { ztk_now_ms: () => 0, ztk_wait: () => 0, ztk_print: () => {} };
const mod = await WebAssembly.compile(fs.readFileSync(process.argv[2]));
for (const i of WebAssembly.Module.imports(mod)) if (i.kind === "function" && !(i.name in env)) env[i.name] = () => 0;
const ex = (await WebAssembly.instantiate(mod, { env, ztcl_host: { dom: () => -1, web: () => -1 }, ztcl: { thread_create() {}, thread_send() {}, thread_end() {} } })).exports;
giveFonts(ex);
ex.ztk_init(800, 600, 2, true, false, false);
const big = enc.encode("set ::x " + "A".repeat(1500000) + "; string length $::x");
const mb = () => ex.memory.buffer.byteLength / 1048576;
let at20 = 0;
for (let i = 1; i <= 60; i++) {
  const p = ex.ztk_alloc(big.length);
  new Uint8Array(ex.memory.buffer, p, big.length).set(big);
  if (ex.ztk_eval(p, big.length) !== 0) { console.log("FAIL: web-memory: the eval failed"); process.exit(1); }
  ex.ztk_free(p, big.length);
  if (i === 20) at20 = mb();
}
const at60 = mb();
if (at60 - at20 > 16) {
  console.log(`FAIL: web-memory: ${at20.toFixed(0)} MB after 20 evals, ${at60.toFixed(0)} MB after 60`);
  process.exit(1);
}
console.log(`PASS: web-memory: ${at20.toFixed(0)} MB after 20 evals, ${at60.toFixed(0)} MB after 60`);
