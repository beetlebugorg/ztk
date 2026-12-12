// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Checks that the browser shows each device pixel of the ztk canvas as
// it is, at the device pixel ratios 1, 1.25, 1.5, and 2, with a page
// that fits the window and with a page smaller than the window (ztk#2349).
// A CSS transform that shrinks the canvas scales the backing store, and
// the browser blends each line of one device pixel into pale rows, so a
// thin border can fade away. For each case the test opens the vector
// example of the playground, moves the mouse over its buttons, and
// checks: the canvas has no CSS transform, its backing store is its size
// in device pixels, and a screenshot of the canvas equals the backing store.
//
// Use: node tests/web-pixels.mjs <browser> <profile dir> <url of the playground> [flag ...]
// The url names the playground with ?example=vector and a renderer
// (tests/web-pixels.sh). RATIOS=1.5,2 checks only those ratios.
import { spawn } from "node:child_process";

const [browser, profile, url, ...flags] = process.argv.slice(2);
let child, toBrowser, session, nextId = 1, buf = Buffer.alloc(0);
const waiting = new Map();
// A browser for each ratio, with --force-device-scale-factor: a ratio of
// DevTools emulation lays out the page in CSS pixels, and the browser
// then rounds a box to a whole CSS pixel and not to a whole device pixel.
const open = async (dpr, vw, vh, n) => {
  child = spawn(browser, [
    "--headless=new", "--no-sandbox", "--remote-debugging-pipe", `--user-data-dir=${profile}-${n}`,
    "--no-first-run", "--no-default-browser-check", "--force-color-profile=srgb",
    `--force-device-scale-factor=${dpr}`, `--window-size=${vw},${vh}`, ...flags, "about:blank",
  ], { stdio: ["ignore", "ignore", "ignore", "pipe", "pipe"] });
  toBrowser = child.stdio[3];
  session = undefined;
  buf = Buffer.alloc(0);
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
  const { result: { targetId } } = await send("Target.createTarget", { url: "about:blank" });
  session = (await send("Target.attachToTarget", { targetId, flatten: true })).result.sessionId;
};
const send = (method, params = {}) => new Promise((res) => {
  const id = nextId++;
  waiting.set(id, res);
  toBrowser.write(JSON.stringify({ id, method, params, ...(session ? { sessionId: session } : {}) }) + "\0");
});
const value = async (expression) => (await send("Runtime.evaluate", { expression, returnByValue: true, awaitPromise: true })).result?.result?.value;
const wait = (ms) => new Promise((res) => setTimeout(res, ms));
const timer = setTimeout(() => { console.log("FAIL: the test did not end in time"); child?.kill(); process.exit(1); }, 600000);
let ok = true;
const expect = (what, good, got) => {
  console.log(`${good ? "ok" : "FAIL"}: ${what}${good ? "" : `: ${JSON.stringify(got)}`}`);
  ok &&= good;
};

// The page compares two PNG pictures and gives the count of pixels whose
// channels differ by more than 2 (the rounding of a color conversion).
const COMPARE = `async (a, b) => {
  const load = (src) => new Promise((res, rej) => { const i = new Image(); i.onload = () => res(i); i.onerror = rej; i.src = src; });
  const [x, y] = await Promise.all([load(a), load(b)]);
  if (x.width !== y.width || x.height !== y.height) return { size: [x.width, x.height, y.width, y.height] };
  const px = (i) => { const c = document.createElement("canvas"); c.width = i.width; c.height = i.height; const g = c.getContext("2d"); g.drawImage(i, 0, 0); return g.getImageData(0, 0, i.width, i.height).data; };
  const p = px(x), q = px(y);
  // The clip of a screenshot can round to the next device pixel, so
  // the best of the shifts by up to one pixel counts. A blended line
  // matches at no shift.
  const W = x.width, H = x.height;
  let best = null;
  for (let sy = -1; sy <= 1; sy++) {
    for (let sx = -1; sx <= 1; sx++) {
      let bad = 0;
      for (let py = 1; py < H - 1; py++) {
        for (let px0 = 1; px0 < W - 1; px0++) {
          const n = (py * W + px0) * 4, m = ((py + sy) * W + px0 + sx) * 4;
          if (Math.abs(p[n] - q[m]) > 2 || Math.abs(p[n + 1] - q[m + 1]) > 2 || Math.abs(p[n + 2] - q[m + 2]) > 2) bad++;
        }
      }
      if (!best || bad < best.bad) best = { bad, shift: [sx, sy] };
    }
  }
  return { ...best, all: (W - 2) * (H - 2) };
}`;

let runs = 0;
for (const dpr of (process.env.RATIOS || "1,1.25,1.5,2").split(",").map(Number)) {
  for (const [vw, vh] of [[1280, 800], [2560, 1440]]) {
    const name = `ratio ${dpr}, page ${vw}x${vh}`;
    await open(dpr, vw, vh, ++runs);
    await send("Page.navigate", { url });
    await wait(300);
    for (let i = 0; i < 300 && !(await value("Boolean(window.ztk && window.ztkResult)")); i++) await wait(200);
    if (!(await value("window.ztkResult?.ok"))) { expect(`${name}: the example runs`, false, await value("window.ztkResult")); continue; }
    // The playground fits the window into its place at each display frame.
    let last = "";
    for (let i = 0; i < 40; i++) {
      await wait(150);
      const now = await value("(() => { const r = window.ztk.canvas.getBoundingClientRect(); return [r.x, r.y, r.width, r.height, window.ztk.canvas.width].join(); })()");
      if (now === last) break;
      last = now;
    }
    // The mouse over the buttons of the tools, so their hover draws
    // only the damage.
    const buttons = JSON.parse(await value(`window.ztk.eval(${JSON.stringify(`set r {}
      foreach w [ztk::tree .] { lassign $w p c x y wd ht m
        if {$m && [string match *Button $c]} { lappend r "\\[[expr {$x+$wd/2}],[expr {$y+$ht/2}]\\]" } }
      return "\\[[join [lrange $r 0 5] ,]\\]"`)}).result`) || "[]");
    const origin = await value("(() => { const r = window.ztk.canvas.getBoundingClientRect(); return [r.left, r.top, window.ztk.zoom ? window.ztk.zoom() : 1]; })()");
    for (const [x, y] of buttons) {
      await send("Input.dispatchMouseEvent", { type: "mouseMoved", x: origin[0] + x * origin[2], y: origin[1] + y * origin[2], button: "none", buttons: 0 });
      await wait(120);
    }
    await send("Input.dispatchMouseEvent", { type: "mouseMoved", x: 2, y: 2, button: "none", buttons: 0 });
    await wait(400);
    const g = await value(`(() => { const c = window.ztk.canvas, r = c.getBoundingClientRect(), d = devicePixelRatio;
      return { x: r.left, y: r.top, w: r.width, h: r.height, dx: r.left * d, dy: r.top * d, dw: r.width * d, dh: r.height * d, sw: c.width, sh: c.height, tf: getComputedStyle(c).transform }; })()`);
    expect(`${name}: the canvas has no CSS transform`, g.tf === "none", g.tf);
    expect(`${name}: the backing store is the size in device pixels`, Math.abs(g.dw - g.sw) < 0.05 && Math.abs(g.dh - g.sh) < 0.05, g);
    buttons.length || expect(`${name}: the example has buttons`, false, buttons);
    const shot = await send("Page.captureScreenshot", { format: "png", clip: { x: Math.round(g.dx) / dpr, y: Math.round(g.dy) / dpr, width: g.sw / dpr, height: g.sh / dpr, scale: 1 }, captureBeyondViewport: false });
    const cmp = await value(`(${COMPARE})("data:image/png;base64,${shot.result.data}", window.ztk.snapshot())`);
    expect(`${name}: the screen shows each pixel of the backing store`, cmp && cmp.bad === 0, cmp);
    child.kill();
  }
}
clearTimeout(timer);
process.exit(ok ? 0 : 1);
