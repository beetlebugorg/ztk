// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Checks the zoom of the window of a page in a headless Chromium
// (ztk#2541), on tests/web-fit.html, at the device pixel ratios 1 and
// 2.625:
//
//   game   `ztk::game view . -fit letterbox` in an element that fills a
//          page of the size of a phone: the zoom and the size of the
//          window, the game on the screen from edge to edge, a click
//          at its place in the game, a turn of the phone and the turn
//          back, and a fit that rests
//   zoom   `wm attributes . -zoom` in an element whose sizes are odd,
//          so the window is a part of a pixel larger or smaller than
//          the element: the canvas keeps the size of the element, and
//          the page does not show at its edge
//   fixed  a window of a fixed size with a zoom: the canvas keeps its
//          size, and it stays sharp when the page shows it at half that
//          size
//
// For each case the canvas has one pixel for each pixel of the screen,
// the page does not scroll, and the hidden element of a widget for a
// screen reader is at the place of the widget on the screen.
//
// Use: node tests/web-fit.mjs <browser> <profile dir> <url of web-fit.html> [flag ...]
// The url can name a renderer with ?renderer= (tests/web-fit.sh).
// RATIOS=1 checks only that ratio.
import { spawn } from "node:child_process";

const [browser, profile, url, ...flags] = process.argv.slice(2);
let child, toBrowser, session, nextId = 1, buf = Buffer.alloc(0);
const waiting = new Map();
// A browser for each ratio, with --force-device-scale-factor, as
// tests/web-pixels.mjs does.
const open = async (dpr, n) => {
  child = spawn(browser, [
    "--headless=new", "--no-sandbox", "--remote-debugging-pipe", `--user-data-dir=${profile}-${n}`,
    "--no-first-run", "--no-default-browser-check", "--force-color-profile=srgb",
    `--force-device-scale-factor=${dpr}`, "--window-size=900,900", ...flags, "about:blank",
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

// The page of W by H CSS pixels. The ratio stays the one of the browser.
const page = (w, h) => send("Emulation.setDeviceMetricsOverride", { width: w, height: h, deviceScaleFactor: 0, mobile: false });
const tcl = async (script) => {
  const r = await value(`JSON.stringify(window.app.eval(${JSON.stringify(script)}))`);
  const v = JSON.parse(r || "{}");
  if (!v.ok) throw new Error(`${script}: ${v.result}`);
  return v.result;
};
// What the page and the window say about their sizes.
const STATE = `(() => {
  const c = window.app.canvas, r = c.getBoundingClientRect(), d = document.documentElement;
  const t = (s) => window.app.eval(s).result;
  return { css: [r.left, r.top, r.width, r.height], px: [c.width, c.height], dpr: devicePixelRatio,
    client: [d.clientWidth, d.clientHeight], scroll: [d.scrollWidth, d.scrollHeight],
    zoom: Number(t("wm attributes . -zoom")), top: t("list [winfo width .] [winfo height .]").split(" ").map(Number),
    game: t("list [winfo x .c] [winfo y .c] [winfo width .c] [winfo height .c]").split(" ").map(Number),
    node: (() => { const b = window.app.tree.querySelector('[data-path=".c"]')?.getBoundingClientRect(); return b ? [b.left, b.top, b.width, b.height] : null; })(),
    configures: Number(t("set ::configures")), tf: getComputedStyle(c).transform };
})()`;
// The state when it stays the same for half a second.
const settle = async () => {
  let last = "", same = 0, s;
  for (let i = 0; i < 80 && same < 3; i++) {
    await wait(170);
    s = await value(STATE);
    const now = JSON.stringify(s);
    same = now === last ? same + 1 : 0;
    last = now;
  }
  return { ...s, settled: same >= 3 };
};
const load = async (name) => {
  const u = new URL(url);
  u.searchParams.set("case", name);
  await send("Page.navigate", { url: u.href });
  await wait(300);
  for (let i = 0; i < 300 && !(await value("Boolean(window.ready)")); i++) await wait(200);
  return value("window.ready");
};
// A click at a place of the page, and the place that the canvas .c got.
const click = async (x, y) => {
  await tcl("set ::presses {}");
  await send("Input.dispatchMouseEvent", { type: "mouseMoved", x, y, button: "none", buttons: 0 });
  await send("Input.dispatchMouseEvent", { type: "mousePressed", x, y, button: "left", buttons: 1, clickCount: 1 });
  await send("Input.dispatchMouseEvent", { type: "mouseReleased", x, y, button: "left", buttons: 0, clickCount: 1 });
  await wait(250);
  return (await tcl("set ::presses")).split(" ").map(Number);
};
// The colors of places of the page on the screen, from a screenshot.
const colors = async (points, dpr) => {
  const shot = await send("Page.captureScreenshot", { format: "png" });
  return value(`(async () => {
    const i = new Image();
    await new Promise((res, rej) => { i.onload = res; i.onerror = rej; i.src = "data:image/png;base64,${shot.result.data}"; });
    const c = document.createElement("canvas"); c.width = i.width; c.height = i.height;
    const g = c.getContext("2d"); g.drawImage(i, 0, 0);
    return ${JSON.stringify(points)}.map(([x, y]) => [...g.getImageData(Math.round(x * ${dpr}), Math.round(y * ${dpr}), 1, 1).data.slice(0, 3)]);
  })()`);
};
const GAME = [0x2b, 0x3a, 0x67];
const isGame = (c) => c && c.every((v, i) => Math.abs(v - GAME[i]) <= 3);
const isPage = (c) => c && c[0] > 240 && c[1] < 15 && c[2] > 240;
// The background of a window in the light theme.
const isWindow = (c) => c && c.every((v) => v > 200);
// The canvas shows each pixel of its backing store, and is not larger
// than its element: the page does not scroll. Half a pixel is the
// rounding of the count of pixels.
const sharp = (name, s) => {
  expect(`${name}: the canvas has no CSS transform`, s.tf === "none", s.tf);
  expect(`${name}: the backing store is the size of the canvas in device pixels`,
    Math.abs(s.css[2] * s.dpr - s.px[0]) < 0.51 && Math.abs(s.css[3] * s.dpr - s.px[1]) < 0.51, s);
  expect(`${name}: the page does not scroll`, s.scroll[0] <= s.client[0] && s.scroll[1] <= s.client[1], s);
};
// The hidden element of the canvas .c is at the box [x, y, w, h] of the
// page, within `by` CSS pixels.
const nodeAt = (name, s, box, by) => expect(`${name}: the hidden element of .c is at its place on the screen`,
  Boolean(s.node) && box.every((v, i) => Math.abs(s.node[i] - v) <= by), s);

// The game of 360 by 640 in a page of W by H.
const game = async (name, w, h, dpr) => {
  await page(w, h);
  const s = await settle();
  const z = Math.round(Math.max(0.5, Math.min(4, Math.min(w / 360, h / 640))) * 100) / 100;
  expect(`${name}: the fit rests`, s.settled, s);
  expect(`${name}: the zoom is ${z}`, Math.abs(s.zoom - z) < 0.005, s);
  expect(`${name}: the window has the size of the page divided by the zoom`, s.top[0] === Math.round(w / z) && s.top[1] === Math.round(h / z), s);
  // Half a device pixel is the rounding of the count of pixels.
  expect(`${name}: the canvas has the size of its element`, Math.abs(s.css[2] - w) <= 0.5 / dpr + 0.02 && Math.abs(s.css[3] - h) <= 0.5 / dpr + 0.02, s);
  sharp(name, s);
  // The game in the middle of the page at the zoom. A bar is a whole
  // count of logical pixels, so the game is within one of them of the
  // middle.
  const gw = 360 * z, gh = 640 * z, gx = (w - gw) / 2, gy = (h - gh) / 2;
  nodeAt(name, s, [gx, gy, gw, gh], z + 0.5);
  for (const f of [0.25, 0.5, 0.75]) {
    const got = await click(gx + gw * f, gy + gh * f);
    expect(`${name}: a click at ${f} of the game is at ${360 * f} ${640 * f} in its canvas`, got.length === 2 && Math.abs(got[0] - 360 * f) <= 3 && Math.abs(got[1] - 640 * f) <= 3, got);
  }
  // On the screen: the game from edge to edge on the axis of the fit,
  // and the window and not the page around it.
  const inside = [[gx + gw / 2, gy + gh / 2], [gx + 4, gy + gh / 2], [gx + gw - 5, gy + gh / 2], [gx + gw / 2, gy + 4], [gx + gw / 2, gy + gh - 5]];
  const outside = [[gx - 6, gy + gh / 2], [gx + gw + 5, gy + gh / 2], [gx + gw / 2, gy - 6], [gx + gw / 2, gy + gh + 5]].filter(([x, y]) => x >= 2 && y >= 2 && x <= w - 3 && y <= h - 3);
  const got = await colors([...inside, ...outside], dpr);
  expect(`${name}: the screen shows the game from edge to edge`, got.slice(0, inside.length).every(isGame), got);
  expect(`${name}: the screen shows the window around the game`, got.slice(inside.length).every(isWindow), got);
  return s;
};

let runs = 0;
for (const dpr of (process.env.RATIOS || "1,2.625").split(",").map(Number)) {
  await open(dpr, ++runs);
  // The game on a phone, after a turn, and after the turn back.
  await page(412, 839);
  let r = await load("game");
  if (!r?.ok) { expect(`ratio ${dpr}: the game runs`, false, r); child.kill(); continue; }
  const first = await game(`ratio ${dpr}, game at 412x839`, 412, 839, dpr);
  await game(`ratio ${dpr}, game at 839x412`, 839, 412, dpr);
  const back = await game(`ratio ${dpr}, game at 412x839 again`, 412, 839, dpr);
  expect(`ratio ${dpr}: the turn back gives the first window`, back.zoom === first.zoom && back.top.join() === first.top.join() && back.px.join() === first.px.join(), [first, back]);
  const before = back.configures;
  await wait(700);
  const after = (await value(STATE)).configures;
  expect(`ratio ${dpr}: the size of the window rests`, after === before, [before, after]);

  // A zoom of 2 in a page of 413 by 839: the window is 207 by 420,
  // one CSS pixel more than the page on each axis.
  await page(413, 839);
  r = await load("zoom");
  if (!r?.ok) { expect(`ratio ${dpr}: the zoom case runs`, false, r); child.kill(); continue; }
  let s = await settle();
  let name = `ratio ${dpr}, a zoom of 2 at 413x839`;
  expect(`${name}: the window is 207 by 420`, s.zoom === 2 && s.top.join() === "207,420", s);
  const keeps = (name, s) => expect(`${name}: the canvas keeps the size of its element`, Math.abs(s.css[2] - 413) <= 0.5 / dpr + 0.02 && Math.abs(s.css[3] - 839) <= 0.5 / dpr + 0.02, s);
  keeps(name, s);
  sharp(name, s);
  // The window is half a logical pixel larger than its canvas, and the
  // element ends with the canvas.
  nodeAt(name, s, s.css, 0.1);
  let got = await click(100, 200);
  expect(`${name}: a click at 100 200 of the page is at 50 100 in the window`, got.length === 2 && Math.abs(got[0] - 50) <= 1 && Math.abs(got[1] - 100) <= 1, got);
  // A zoom of 4: the window is 103 by 210, one CSS pixel less than the
  // page in its width and one more in its height. The canvas keeps its
  // size, and its last column shows the background of the window.
  await tcl("wm attributes . -zoom 4");
  s = await settle();
  name = `ratio ${dpr}, a zoom of 4 at 413x839`;
  expect(`${name}: the window is 103 by 210`, s.zoom === 4 && s.top.join() === "103,210", s);
  keeps(name, s);
  sharp(name, s);
  const edge = await colors([[412.2, 400], [200, 400]], dpr);
  expect(`${name}: the last column of the canvas shows the background of the window`, isWindow(edge[0]) && isGame(edge[1]), edge);
  got = await click(100, 200);
  expect(`${name}: a click at 100 200 of the page is at 25 50 in the window`, got.length === 2 && Math.abs(got[0] - 25) <= 1 && Math.abs(got[1] - 50) <= 1, got);

  // A fixed size of 360 by 640 with a zoom of 2: the same canvas with
  // a window of 180 by 320.
  await page(800, 700);
  r = await load("fixed");
  if (!r?.ok) { expect(`ratio ${dpr}: the fixed case runs`, false, r); child.kill(); continue; }
  s = await settle();
  name = `ratio ${dpr}, a fixed size with a zoom of 2`;
  expect(`${name}: the window is 180 by 320`, s.zoom === 2 && s.top.join() === "180,320", s);
  expect(`${name}: the canvas is 360 by 640 CSS pixels`, Math.abs(s.css[2] - 360) < 0.5 && Math.abs(s.css[3] - 640) < 0.5, s);
  sharp(name, s);
  nodeAt(name, s, s.css, 0.6);
  got = await click(s.css[0] + 90, s.css[1] + 160);
  expect(`${name}: a click at 90 160 of the canvas is at 45 80 in the window`, got.length === 2 && Math.abs(got[0] - 45) <= 1 && Math.abs(got[1] - 80) <= 1, got);
  // The page shows the canvas at 180 by 320: the scale follows, so the
  // canvas still has one pixel for each pixel of the screen.
  await value("document.getElementById('app').classList.add('half')");
  s = await settle();
  name = `ratio ${dpr}, the fixed size at half its size on the page`;
  expect(`${name}: the window is 180 by 320`, s.zoom === 2 && s.top.join() === "180,320", s);
  expect(`${name}: the canvas is 180 by 320 CSS pixels`, Math.abs(s.css[2] - 180) < 0.5 && Math.abs(s.css[3] - 320) < 0.5, s);
  sharp(name, s);
  got = await click(s.css[0] + 90, s.css[1] + 160);
  expect(`${name}: a click at 90 160 of the canvas is at 90 160 in the window`, got.length === 2 && Math.abs(got[0] - 90) <= 1 && Math.abs(got[1] - 160) <= 1, got);
  child.kill();
}
clearTimeout(timer);
process.exit(ok ? 0 : 1);
