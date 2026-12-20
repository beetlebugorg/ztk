// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// The frame time of the web build (ztk#845). Runs ztk.wasm in Node.js
// with the imports of web/ztk.js that a frame needs, and measures the
// time of `ztk_frame` in a set of scenes. Each scene builds its window
// with a script, then gives one input before each frame: a move of the
// pointer, a step of the wheel, a key, or a move of canvas items. The
// time of the input and of the script is outside the measure, so the
// number is the work of the module for one frame: the events, the
// layout, and the scene. The page draws the scene with WebGL, which the
// optimize mode of the module does not change.
//
// With --cpu, the module also draws the scene with its CPU renderer, as
// a page with no WebGL does.
//
// Each scene runs 30 frames to warm up, then FRAMES frames (300 by
// default). The table has the median, the 95th percentile, and the mean
// in milliseconds. Give two or more files to compare builds: each file
// gets its columns, and the last columns are the ratio of the medians of
// each file to the first.
//
// Use: node tools/web-bench.mjs [--cpu] [--frames N] [--json] A.wasm [B.wasm ...]
//      (after: zig build wasm)

import fs from "node:fs";
import { performance } from "node:perf_hooks";
import { giveFonts } from "../tests/wasm-fonts.mjs";

const SCENES = {
  // Hover: the pointer moves over a grid of buttons, so each frame
  // changes the hover state of one button or two.
  hover: {
    script: `
      wm geometry . 800x600
      for {set r 0} {$r < 12} {incr r} {
        for {set c 0} {$c < 6} {incr c} {
          ttk::button .b$r-$c -text "Button $r.$c"
          grid .b$r-$c -row $r -column $c -padx 4 -pady 4 -sticky ew
        }
      }
      update
      set out {}
      foreach w [winfo children .] { lappend out [expr {[winfo rootx $w] + [winfo width $w] / 2}] [expr {[winfo rooty $w] + [winfo height $w] / 2}] }
      set out`,
    cells: true,
    input: (ex, i, cells) => {
      // The place of each frame is over another button.
      const r = cells;
      const [x, y] = r[(i * 5) % r.length];
      ex.ztk_pointer(x, y);
    },
  },
  // Scroll: a treeview with 2000 rows, one step of the wheel each frame.
  scroll: {
    script: `
      wm geometry . 800x600
      ttk::treeview .t -columns {a b} -show {tree headings}
      .t heading #0 -text Name
      .t heading a -text Size
      .t heading b -text Kind
      for {set n 0} {$n < 2000} {incr n} { .t insert {} end -text "Row $n" -values [list [expr {$n * 17}] file] }
      pack .t -fill both -expand 1`,
    setup: (ex) => ex.ztk_pointer(400, 300),
    input: (ex, i) => ex.ztk_wheel(0, i % 400 < 200 ? 1 : -1),
    // The wheel moved the rows.
    check: Object.assign((r) => (Number(r) > 0 ? "" : `the wheel did not scroll: ${r}`), { script: "lindex [.t yview] 0" }),
  },
  // Typing: a text widget with 300 lines, one character each frame.
  typing: {
    script: `
      wm geometry . 800x600
      text .t -wrap word
      pack .t -fill both -expand 1
      for {set n 0} {$n < 300} {incr n} { .t insert end "Line $n: the quick brown fox jumps over the lazy dog.\\n" }
      .t mark set insert 150.0
      focus -force .t`,
    input: (ex, i) => key(ex, "abcdefghij klmnop"[i % 17]),
    check: Object.assign((r) => (Number(r) > 100 ? "" : `the keys did not type: ${r}`), { script: "string length [.t get 150.0 150.end]" }),
  },
  // Canvas: 400 items, each moves a little each frame.
  canvas: {
    script: `
      wm geometry . 800x600
      canvas .c -background white
      pack .c -fill both -expand 1
      for {set n 0} {$n < 400} {incr n} {
        set x [expr {($n % 20) * 38 + 10}]
        set y [expr {($n / 20) * 28 + 10}]
        if {$n % 2} {
          .c create oval $x $y [expr {$x + 24}] [expr {$y + 18}] -fill #3b82f6 -outline {}
        } else {
          .c create text $x $y -text T$n -anchor nw
        }
      }`,
    input: (ex, i) => evalTcl(ex, `.c move all ${i % 40 < 20 ? 1 : -1} 0`),
  },
  // Resize: the window of the hover scene changes its width each frame,
  // so each frame lays out the whole window again.
  resize: {
    script: `
      for {set r 0} {$r < 12} {incr r} {
        for {set c 0} {$c < 6} {incr c} {
          ttk::label .l$r-$c -text "Label $r.$c" -anchor w
          grid .l$r-$c -row $r -column $c -sticky ew
          grid columnconfigure . $c -weight 1
        }
      }`,
    input: (ex, i) => ex.ztk_resize(700 + (i % 100), 600, 2),
  },
};

const enc = new TextEncoder();
const dec = new TextDecoder();

function withBytes(ex, text, f) {
  const b = enc.encode(text);
  const p = ex.ztk_alloc(Math.max(1, b.length));
  new Uint8Array(ex.memory.buffer, p, b.length).set(b);
  try {
    return f(p, b.length);
  } finally {
    ex.ztk_free(p, Math.max(1, b.length));
  }
}

function evalTcl(ex, text) {
  const code = withBytes(ex, text, (p, n) => ex.ztk_eval(p, n));
  const msg = dec.decode(new Uint8Array(ex.memory.buffer, ex.ztk_result_ptr(), ex.ztk_result_len()));
  if (code !== 0) throw new Error(`the script failed: ${msg}`);
  return msg;
}

function key(ex, ch) {
  withBytes(ex, ch, (p, n) => ex.ztk_text(p, n));
}

async function load(file) {
  let now = 0;
  const env = {
    ztk_now_ms: () => now,
    ztk_wait: () => 0,
    ztk_print: () => {},
  };
  // A module that imports more functions gets ones that do nothing.
  const mod = await WebAssembly.compile(fs.readFileSync(file));
  for (const imp of WebAssembly.Module.imports(mod)) {
    if (imp.kind === "function" && !(imp.name in env)) env[imp.name] = () => 0;
  }
  const instance = await WebAssembly.instantiate(mod, { env, ztcl_host: { dom: () => -1, web: () => -1 }, ztcl: { thread_create: () => {}, thread_send: () => {}, thread_end: () => {} } });
  return { ex: instance.exports, setNow: (t) => (now = t) };
}

function stats(times) {
  const s = [...times].sort((a, b) => a - b);
  const at = (q) => s[Math.min(s.length - 1, Math.floor(q * s.length))];
  return { median: at(0.5), p95: at(0.95), mean: s.reduce((a, b) => a + b, 0) / s.length };
}

async function bench(file, name, scene, frames, cpu) {
  const { ex, setNow } = await load(file);
  // A module with no fonts of its own gets the three files first (ztk#845).
  giveFonts(ex);
  if (!ex.ztk_init(800, 600, 2, false, true)) throw new Error(`${file}: ztk_init failed`);
  ex.ztk_cpu(cpu);
  const out = evalTcl(ex, scene.script);
  const cells = [];
  // A scene with cells gives the centers of its widgets as its result.
  if (scene.cells) {
    const n = out.split(" ").map(Number);
    for (let k = 0; k + 1 < n.length; k += 2) cells.push([n[k], n[k + 1]]);
  }
  let t = 0;
  const frame = () => {
    t += 1000 / 60;
    setNow(t);
    return ex.ztk_frame(t);
  };
  for (let i = 0; i < 5; i++) frame();
  scene.setup?.(ex);
  const times = [];
  let drawn = 0;
  for (let i = 0; i < 30 + frames; i++) {
    scene.input(ex, i, cells);
    const t0 = performance.now();
    const quads = frame();
    const dt = performance.now() - t0;
    if (i >= 30) {
      times.push(dt);
      if (quads >= 0) drawn++;
    }
  }
  if (scene.check) {
    const msg = scene.check(evalTcl(ex, scene.check.script ?? ""));
    if (msg) throw new Error(`${file}: the scene ${name}: ${msg}`);
  }
  if (drawn < frames / 2) throw new Error(`${file}: the scene ${name} drew ${drawn} of ${frames} frames`);
  return stats(times);
}

const args = process.argv.slice(2);
let cpu = false, json = false, frames = 300;
const files = [];
for (let i = 0; i < args.length; i++) {
  if (args[i] === "--cpu") cpu = true;
  else if (args[i] === "--json") json = true;
  else if (args[i] === "--frames") frames = Number(args[++i]);
  else if (args[i] === "-h" || args[i] === "--help") {
    console.log("usage: node tools/web-bench.mjs [--cpu] [--frames N] [--json] A.wasm [B.wasm ...]");
    process.exit(0);
  } else files.push(args[i]);
}
if (!files.length || !(frames > 0)) {
  console.error("usage: node tools/web-bench.mjs [--cpu] [--frames N] [--json] A.wasm [B.wasm ...]");
  process.exit(2);
}

const results = {};
for (const [name, scene] of Object.entries(SCENES)) {
  results[name] = [];
  for (const file of files) results[name].push(await bench(file, name, scene, frames, cpu));
}

if (json) {
  console.log(JSON.stringify({ cpu, frames, files, results }, null, 2));
} else {
  const f = (x) => x.toFixed(3).padStart(8);
  const head = ["scene".padEnd(8)];
  for (let k = 0; k < files.length; k++) head.push(`${k}:median`.padStart(8), `${k}:p95`.padStart(8), `${k}:mean`.padStart(8));
  for (let k = 1; k < files.length; k++) head.push(`${k}/0`.padStart(6));
  console.log(`ms for each frame, ${frames} frames${cpu ? ", with the CPU renderer" : ""}`);
  files.forEach((file, k) => console.log(`${k}: ${file} (${fs.statSync(file).size} bytes)`));
  console.log(head.join(" "));
  for (const [name, rows] of Object.entries(results)) {
    const line = [name.padEnd(8)];
    for (const r of rows) line.push(f(r.median), f(r.p95), f(r.mean));
    for (let k = 1; k < rows.length; k++) line.push((rows[k].median / rows[0].median).toFixed(2).padStart(6));
    console.log(line.join(" "));
  }
}
