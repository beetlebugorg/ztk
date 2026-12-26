// Runs the module of tests/wasm-split.sh whole and split, with the same
// calls, and compares each result. The import that loads a part is a
// plain function here: Node.js compiles a small module at once.
// Use: node run.mjs WHOLE SPLIT
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
import fs from "node:fs";
import path from "node:path";

const [whole, split] = process.argv.slice(2);
let failed = 0;
const check = (ok, what) => {
  console.log(`${ok ? "ok" : "FAIL"}: ${what}`);
  if (!ok) failed++;
};
function load(dir) {
  const m = new WebAssembly.Module(fs.readFileSync(path.join(dir, "ztk.wasm")));
  const names = WebAssembly.Module.customSections(m, "ztk.parts").map((b) => new TextDecoder().decode(b).trim().split("\n"))[0] ?? [];
  const app = { names, loads: 0, module: m };
  app.x = new WebAssembly.Instance(m, { env: { load_part: (id) => {
    app.loads++;
    new WebAssembly.Instance(new WebAssembly.Module(fs.readFileSync(path.join(dir, "parts", names[id]))), { c: app.x });
    return 1;
  } } }).exports;
  return app;
}
const calls = (x) => {
  const r = [x.sharedAt(5), x.wordLen(0), x.wordLen(1), x.viaTable(0, 7)];
  for (let i = 0; i < 300; i++) r.push(x.direct(i * 37), x.viaTable(i, i), x.floats(i / 3, i * 1.5, BigInt(i) * 1234567n), x.checked(i), x.sharedAt(i));
  return JSON.stringify(r);
};
const one = load(whole);
const want = calls(one.x);
check(one.names.length === 0 && one.loads === 0, "the spec with no part gives one file");
const two = load(split);
check(two.names.length === 1 && /^far-[0-9a-f]{10}\.wasm$/.test(two.names[0]), `the core names its part: ${two.names}`);
check(two.x.sharedAt(5) === 3 && two.x.viaTable(0, 0) === 6 && two.loads === 0, "calls of the core load nothing");
two.x.allow(false);
check(two.x.checked(2) === -1 && two.loads === 0, "the guard gives its error, with no load");
two.x.allow(true);
// Each kind of entry as the first use.
for (const [what, f] of [["a call", (x) => x.direct(37)], ["a call through the table", (x) => x.viaTable(1, 9)], ["a call with floats and a 64-bit number", (x) => x.floats(1.5, 2.5, 99n)], ["a guarded call", (x) => x.checked(4)], ["a guarded call that fails", (x) => x.checked(5)]]) {
  const a = load(whole), b = load(split);
  check(f(a.x) === f(b.x) && b.loads === 1, `${what} loads the part and gives the same result`);
}
const three = load(split);
check(calls(three.x) === want && three.loads === 1, "1504 results are the same, with one load");
// The host reads and writes exported data before the part loads.
for (const name of ["values", "values_too"]) {
  const got = [whole, split].map((dir) => {
    const { x } = load(dir);
    const v = new Uint32Array(x.memory.buffer, x[name].value, 128);
    const first = v[2];
    v[2] = 77;
    return [first, x.readValue(2), v[2], x.readValue(3)].join(" ");
  });
  check(got[0] === "29 77 77 31" && got[1] === got[0], `the exported data ${name} keeps the write of the host: ${got[1]}`);
}
// The data of the part is in its file, and not in the core.
const has = (file) => {
  const b = fs.readFileSync(file);
  const word = Buffer.alloc(4);
  let n = 0;
  for (let i = 0; i < 2048; i += 64) { word.writeUInt32LE((Math.imul(i, 2654435761 | 0) + 0x51ab77) >>> 0); if (b.includes(word)) n++; }
  return n;
};
check(has(path.join(whole, "ztk.wasm")) === 32 && has(path.join(split, "ztk.wasm")) < 3 && has(path.join(split, "parts", two.names[0])) === 32, "the table of the part is only in its file");
process.exit(failed ? 1 : 0);
