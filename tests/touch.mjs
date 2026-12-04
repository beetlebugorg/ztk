// SPDX-License-Identifier: BSD-2-Clause
// Checks the games of the site on a phone, in a headless Chromium with
// touch emulation and the touch events of the DevTools protocol
// (Input.dispatchTouchEvent). It opens each game of the Toys page and
// the two games of the landing page (Tin Moon, and Lamplighter in the
// first picture) at 390x844 (ratio 3) and 412x915 (ratio 2.625), in
// portrait and then in landscape. For each game it checks:
// the viewport tag, no horizontal scroll, a tap on the cover starts the
// game, the page shows no touch buttons (each game reads touch on its
// own canvas: toy(direct)), each gesture of the game reaches the state
// that it is for (the table of docs/toys.md), no tap, double tap, long
// press, drag, or tap with two fingers on the game pauses it (with the
// blur of a phone browser at a tap, PHONE_BLUR), a tap goes to the place
// under the finger, a drag on the window does not scroll
// or zoom the page, a long press opens no menu and selects no text, a
// pinch does not zoom the page, the keyboard of the screen stays closed
// in a game, and the backing store of the canvas has the size of the
// canvas times devicePixelRatio. Then the button Full screen shows the
// game on the whole screen, with the Fullscreen API and, for Lamplighter
// and Tin Moon of the landing page, on a page with no Fullscreen API (the fallback
// for Safari on an iPhone). In portrait and in landscape the frame must
// be the largest box of 16 by 9 that fits, with no touch buttons, and
// the game must keep its state. Lamplighter in the first picture of the
// landing page has no button Full screen. Then a pick of each game of the Toys
// page must show the count of lines of that game. Last, the playground
// must give `tk touchscreen` 1 and `ztk::platform form` phone, and the
// sign-in example of the playground gets taps on its entry and a drag in
// portrait and in landscape, and its window and its editor must fit the
// page.
// It prints one line for each check and
// exits with 1 when a check fails. With `--shots DIR` it writes a
// screenshot of each game in each view to DIR.
// Use: node tests/touch.mjs <browser> <profile dir> <url of the site root> [flag ...] [--shots DIR]
import { spawn } from "node:child_process";
import { mkdirSync, writeFileSync } from "node:fs";

const args = process.argv.slice(2);
const at = args.indexOf("--shots");
const shots = at >= 0 ? args.splice(at, 2)[1] : null;
const [browser, profile, root, ...flags] = args;
const base = root.endsWith("/") ? root : root + "/";
const child = spawn(browser, [
  "--headless=new", "--no-sandbox", "--remote-debugging-pipe", `--user-data-dir=${profile}`,
  "--no-first-run", "--no-default-browser-check", ...flags, "about:blank",
], { stdio: ["ignore", "ignore", "ignore", "pipe", "pipe"] });
const toBrowser = child.stdio[3];
let nextId = 1;
const waiting = new Map();
let buf = Buffer.alloc(0);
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
let session;
const send = (method, params = {}) => new Promise((res) => {
  const id = nextId++;
  waiting.set(id, res);
  toBrowser.write(JSON.stringify({ id, method, params, ...(session ? { sessionId: session } : {}) }) + "\0");
});
const value = async (expression) => (await send("Runtime.evaluate", { expression, returnByValue: true, awaitPromise: true })).result?.result?.value;
const wait = (ms) => new Promise((res) => setTimeout(res, ms));
const until = async (expr, ms = 20000) => { for (let t = 0; t < ms; t += 100) { if (await value(expr)) return true; await wait(100); } return false; };
let fail = 0;
const check = (ok, text) => {
  console.log(`${ok ? "ok" : "FAIL"}: ${text}`);
  if (!ok) fail = 1;
};
const timer = setTimeout(() => { console.log("FAIL: the page did not finish in time"); child.kill(); process.exit(1); }, 2300000);
if (shots) mkdirSync(shots, { recursive: true });
const shot = async (name) => {
  if (!shots) return;
  const r = await send("Page.captureScreenshot", { format: "png" });
  writeFileSync(`${shots}/${name}.png`, Buffer.from(r.result.data, "base64"));
};

// The touch input. Each point is [x, y] in CSS pixels of the viewport.
const touch = (type, points) => send("Input.dispatchTouchEvent", {
  type, touchPoints: points.map(([x, y, id], i) => ({ x, y, id: id ?? i + 1, radiusX: 4, radiusY: 4, force: 1 })),
});
const tap = async (x, y, hold = 60) => { await touch("touchStart", [[x, y]]); await wait(hold); await touch("touchEnd", []); await wait(150); };
const drag = async (from, to, steps = 12, ms = 25) => {
  await touch("touchStart", [from]);
  for (let i = 1; i <= steps; i++) {
    await wait(ms);
    await touch("touchMove", [[from[0] + ((to[0] - from[0]) * i) / steps, from[1] + ((to[1] - from[1]) * i) / steps]]);
  }
  await wait(ms);
  await touch("touchEnd", []);
  await wait(200);
};

const GAMES = [
  { name: "lamplighter", url: "toys/?game=lamplighter", widget: ".nb", fallback: true, canvas: ".nb.s0", mid: [236, 120], first: "play" },
  { name: "skatepond", url: "toys/?game=skate-pond", widget: ".side.bag", canvas: ".c", mid: [168, 126], first: "play" },
  { name: "tinmoon", url: "toys/?game=tin-moon", widget: ".side.heat", canvas: ".c", mid: [210, 140], first: "play" },
  { name: "tinmoon-landing", game: "tinmoon", url: "index.html", sel: 'figure.live-demo.toy[data-name="toy-tinmoon"]', widget: ".side.heat", fallback: true, canvas: ".c", mid: [210, 140], first: "play" },
  // The window of the first picture of the home page. It has no bar under
  // the frame, so it has no button Full screen.
  { name: "lamplighter-home", game: "lamplighter", url: "index.html", sel: '.hero-live figure.live-demo.toy[data-name="toy-lamplighter"]', widget: ".nb", canvas: ".nb.s0", mid: [236, 120], first: "play", noFull: true },
];
const DEVICES = [
  { name: "390x844", width: 390, height: 844, ratio: 3 },
  { name: "412x915", width: 412, height: 915, ratio: 2.625 },
];

// The figure of the game: the first game of the page, or the figure of
// `sel` of an entry of GAMES.
const FIRST = 'document.querySelector("figure.live-demo.toy")';
let fig = FIRST;
const rect = (sel) => `(() => { const e = ${sel}; if (!e) return null; const r = e.getBoundingClientRect(); return { x: r.left, y: r.top, w: r.width, h: r.height }; })()`;
const tcl = (script) => `${fig}.ztkDemo.h.eval(${JSON.stringify(script)}).result`;
const tcl0 = (script) => `ztk.eval(${JSON.stringify(script)}).result`;
const state = () => value(tcl("set g(state)"));
// The box of a widget of the game in CSS pixels of the viewport.
const widgetBox = (path) => `(() => {
  const c = ${fig}.querySelector(".ld-frame canvas").getBoundingClientRect();
  const h = ${fig}.ztkDemo.h;
  const n = (s) => Number(h.eval(s).result);
  const k = c.width / n("winfo width .");
  return { x: c.left + (n("winfo rootx ${path}") - n("winfo rootx .")) * k, y: c.top + (n("winfo rooty ${path}") - n("winfo rooty .")) * k,
    w: n("winfo width ${path}") * k, h: n("winfo height ${path}") * k };
})()`;

// Each game gets a new tab: after a navigation in the same tab, Chromium
// can turn the touch events of the protocol into mouse events.
let target = null;
// With `noFullscreen` the page has no Fullscreen API, as Safari on an
// iPhone has none for an element.
const NO_FULLSCREEN = `for (const p of [Element.prototype, HTMLElement.prototype]) for (const k of ["requestFullscreen", "webkitRequestFullscreen"]) Object.defineProperty(p, k, { value: undefined, configurable: true, writable: true });
for (const k of ["fullscreenEnabled", "webkitFullscreenEnabled"]) Object.defineProperty(Document.prototype, k, { get: () => false, configurable: true });`;
// A browser on a phone can move the focus to the body at a tap on an
// element that takes no focus: Safari on an iPhone does this at the
// click of the tap. Chromium keeps the focus, so the pages of the games
// get the same blur here.
const PHONE_BLUR = `addEventListener("click", (e) => { if (e.target instanceof Element && !e.target.closest("button, a, input, textarea, select, summary, [tabindex]")) document.activeElement?.blur(); }, true);`;
const open = async (dev, url, noFullscreen = false, phoneBlur = false) => {
  if (target) { session = undefined; await send("Target.closeTarget", { targetId: target }); }
  target = (await send("Target.createTarget", { url: "about:blank" })).result.targetId;
  session = (await send("Target.attachToTarget", { targetId: target, flatten: true })).result.sessionId;
  await send("Page.enable");
  if (noFullscreen) await send("Page.addScriptToEvaluateOnNewDocument", { source: NO_FULLSCREEN });
  if (phoneBlur) await send("Page.addScriptToEvaluateOnNewDocument", { source: PHONE_BLUR });
  await view(dev, false);
  await send("Page.navigate", { url });
};

const view = async (dev, landscape) => {
  const [w, h] = landscape ? [dev.height, dev.width] : [dev.width, dev.height];
  await send("Emulation.setDeviceMetricsOverride", {
    width: w, height: h, deviceScaleFactor: dev.ratio, mobile: true,
    screenOrientation: landscape ? { type: "landscapePrimary", angle: 90 } : { type: "portraitPrimary", angle: 0 },
  });
  // A new size of the page can turn off the touch emulation.
  await send("Emulation.setTouchEmulationEnabled", { enabled: true, maxTouchPoints: 5 });
  await wait(900);
};

// The box of an element once it is the same in two reads 200 ms apart,
// or after 5 seconds.
const steady = async (sel) => {
  let r = await value(rect(sel));
  for (let t = 0; t < 5000; t += 200) {
    await wait(200);
    const n = await value(rect(sel));
    if (n && r && ["x", "y", "w", "h"].every((k) => Math.abs(n[k] - r[k]) < 0.5)) return n;
    r = n;
  }
  return r;
};

// The checks that hold in each view: the fit, the place of a tap, and
// the backing store.
const viewChecks = async (tag, g) => {
  const vw = await value("innerWidth"), vh = await value("innerHeight");
  check((await value("document.documentElement.scrollWidth")) <= vw, `${tag}: no horizontal scroll (page width ${await value("document.documentElement.scrollWidth")}, viewport ${vw})`);
  // A phone browser makes the layout viewport wider than the screen when
  // the page is wider, so the check above holds then too (ztk#722).
  const sw = await value("screen.width");
  check(vw === sw, `${tag}: the page is no wider than the screen (layout viewport ${vw}, screen ${sw})`);
  await value(`${fig}.querySelector(".ld-view").scrollIntoView({ block: "center", behavior: "instant" })`);
  await wait(400);
  const v = await value(rect(`${fig}.querySelector(".ld-view")`));
  check(v.x >= -0.5 && v.x + v.w <= vw + 0.5 && v.h <= vh, `${tag}: the frame fits the viewport (${Math.round(v.w)}x${Math.round(v.h)} in ${vw}x${vh})`);
  // No touch buttons: the game reads touch on its canvas.
  check(await noPad(), `${tag}: the page shows no touch buttons (${await padState()})`);
  // A tap goes to the place under the finger. After a turn of the phone
  // a loaded host still resizes the frame, and a tap in that time is
  // lost, so the tap waits until the box of the canvas holds still.
  const c = await steady(`${fig}.querySelector(".ld-frame canvas")`);
  await value(tcl("bind . <ButtonPress-1> {+set ::touchtest [list %X %Y]}; set ::touchtest {}"));
  const fx = 0.3, fy = 0.35;
  const W = Number(await value(tcl("winfo width .")));
  const H = Number(await value(tcl("winfo height .")));
  const ox = Number(await value(tcl("winfo rootx .")));
  const oy = Number(await value(tcl("winfo rooty .")));
  await tap(c.x + c.w * fx, c.y + c.h * fy);
  // The page gives the press to the app at its next animation frame,
  // which a loaded host draws late (ztk#785).
  await until(`${tcl("set ::touchtest")} !== ""`, 3000);
  const got = String(await value(tcl("set ::touchtest"))).split(" ").map(Number);
  const ex = W * fx, ey = H * fy;
  check(got.length === 2 && Math.abs(got[0] - ox - ex) <= 2 && Math.abs(got[1] - oy - ey) <= 2,
    `${tag}: a tap goes to the place under the finger (got ${got[0] - ox},${got[1] - oy}, expected ${ex.toFixed(0)},${ey.toFixed(0)})`);
  // The backing store: the CSS size times devicePixelRatio.
  const store = await value(`(() => { const c = ${fig}.querySelector(".ld-frame canvas"); return [c.width, c.height]; })()`);
  const dpr = await value("devicePixelRatio");
  check(Math.abs(store[0] - c.w * dpr) <= Math.max(3, c.w * dpr * 0.02) && Math.abs(store[1] - c.h * dpr) <= Math.max(3, c.h * dpr * 0.02),
    `${tag}: the canvas is sharp (backing store ${store[0]}x${store[1]}, CSS ${c.w.toFixed(1)}x${c.h.toFixed(1)} at ratio ${dpr})`);
  // The widget of the game is free: no touch button covers its middle.
  const wb = await value(widgetBox(g.widget));
  const hit = await value(`document.elementFromPoint(${wb.x + wb.w / 2}, ${wb.y + wb.h / 2})?.tagName`);
  check(hit === "CANVAS", `${tag}: the widget ${g.widget} is free of the touch buttons (the element there is ${hit})`);
};

// Full screen in portrait, in landscape, and in portrait again: the
// frame is the largest box of 16 by 9 that fits, the touch buttons and
// the bar fit, and the game keeps its state (the same interpreter, the
// same level).
const fullTest = async (tag, g, dev, mode) => {
  const t = `${tag} full screen (${mode})`;
  if (!(await value(`Boolean(${fig}.querySelector(".toy-full-b"))`))) { check(false, `${t}: the frame has a button Full screen`); return; }
  await value(tcl("set ::touchmark 42"));
  const level = await value(tcl("set g(level)"));
  // A full screen draws the text at a new scale; no glyph may be left
  // out because the glyph page is full (ztk#779).
  const dropped = `${fig}.ztkDemo.h.exports.ztk_glyphs_dropped?.() ?? 0`;
  await value(`${fig}.querySelector(".toy-full-b").scrollIntoView({ block: "center", behavior: "instant" })`);
  await wait(200);
  const b = await value(rect(`${fig}.querySelector(".toy-full-b")`));
  await tap(b.x + b.w / 2, b.y + b.h / 2);
  await wait(900);
  const on = mode === "API" ? `document.fullscreenElement === ${fig}` : `${fig}.classList.contains("toy-full") && !document.fullscreenElement`;
  check(await value(on), `${t}: the button shows the game on the whole screen (${await value(`[document.fullscreenElement?.tagName ?? "no element", ${fig}.className].join(", ")`)})`);
  check(await value(`${fig}.classList.contains("toy-active") && !${fig}.ztkDemo.paused`), `${t}: the game keeps running`);
  for (const landscape of [false, true, false]) {
    const o = landscape ? "landscape" : "portrait";
    await view(dev, landscape);
    const vw = await value("innerWidth"), vh = await value("innerHeight");
    const v = await value(rect(`${fig}.querySelector(".ld-view")`));
    const bar = await value(rect(`${fig}.querySelector(".toy-controls")`));
    const inside = (r) => r && r.x >= -0.5 && r.y >= -0.5 && r.x + r.w <= vw + 0.5 && r.y + r.h <= vh + 0.5;
    check(inside(v) && inside(bar), `${t} ${o}: the frame and the bar fit the screen (frame ${Math.round(v.w)}x${Math.round(v.h)} at ${Math.round(v.x)},${Math.round(v.y)} in ${vw}x${vh})`);
    check(Math.abs(v.w / v.h - 16 / 9) < 0.02, `${t} ${o}: the frame keeps the aspect ratio 16:9 (${(v.w / v.h).toFixed(3)})`);
    const top = Math.min(v.y, bar.y), bottom = Math.max(v.y + v.h, bar.y + bar.h);
    check(v.w >= vw - 2 || bottom - top >= vh - 4, `${t} ${o}: the frame is the largest that fits, with no room kept for touch buttons (width ${Math.round(v.w)} of ${vw}, height of the parts ${Math.round(bottom - top)} of ${vh})`);
    check(await noPad(), `${t} ${o}: no touch buttons (${await padState()})`);
    check(await value(tcl("set ::touchmark")) === "42" && await value(tcl("set g(level)")) === level, `${t} ${o}: the game keeps its state (level ${level})`);
    check(await value(on), `${t} ${o}: the game stays on the whole screen`);
    await viewChecks(`${t} ${o}`, g);
    await shot(`${g.name}-${dev.name}-full-${mode === "API" ? "api" : "fallback"}-${o}`);
  }
  await value(`${fig}.querySelector(".toy-full-b").scrollIntoView({ block: "nearest", inline: "nearest", behavior: "instant" })`);
  const b2 = await value(rect(`${fig}.querySelector(".toy-full-b")`));
  await tap(b2.x + b2.w / 2, b2.y + b2.h / 2);
  await wait(900);
  check(!(await value(`Boolean(document.fullscreenElement) || ${fig}.classList.contains("toy-full")`)), `${t}: the button ends the full screen`);
  check(await value(dropped) === 0, `${t}: each glyph draws in the full screen and after it (${await value(dropped)} left out)`);
};

// Starts a game: a tap on the cover and a tap on A.
const startGame = async (tag, g) => {
  await until(`Boolean(${fig}) && document.readyState === "complete"`);
  await value(`${fig}.scrollIntoView({ block: "center", behavior: "instant" })`);
  await wait(300);
  const go = await value(rect(`${fig}.querySelector(".toy-go")`));
  await tap(go.x + go.w / 2, go.y + go.h / 2);
  if (!(await until(`Boolean(${fig}.ztkDemo?.h) && ${fig}.classList.contains("toy-active")`, 60000))) return false;
  await wait(1200);
  await tapGame(g.canvas, g.mid[0], g.mid[1]);
  return until(`["play", "run"].includes(${tcl("set g(state)")})`, 5000);
};

// No touch buttons: the box of the buttons is not shown.
const padState = () => value(`(() => { const p = ${fig}.querySelector(".toy-touch"); if (!p) return "none"; const r = p.getBoundingClientRect(); return getComputedStyle(p).display + " " + Math.round(r.width) + "x" + Math.round(r.height); })()`);
const noPad = () => value(`(() => { const p = ${fig}.querySelector(".toy-touch"); return !p || (getComputedStyle(p).display === "none" && p.getBoundingClientRect().height === 0); })()`);
// A point of a canvas of the game, in its own pixels, in CSS pixels of
// the viewport.
const gamePoint = async (canvas, x, y) => {
  const b = await value(widgetBox(canvas));
  const k = b.w / Number(await value(tcl(`winfo width ${canvas}`)));
  return [b.x + x * k, b.y + y * k];
};
const tapGame = async (canvas, x, y, hold = 60) => { const [px, py] = await gamePoint(canvas, x, y); await tap(px, py, hold); };
const dragGame = async (canvas, x0, y0, x1, y1) => drag(await gamePoint(canvas, x0, y0), await gamePoint(canvas, x1, y1));
const tclNum = async (script) => Number(await value(tcl(script)));
// The game runs and has the keys: the page did not pause it.
const GPAUSED = "expr {[info exists g(paused)] ? $g(paused) : 0}";
const runState = () => value(`[${fig}.classList.contains("toy-active") ? "active" : "not active", ${fig}.ztkDemo.paused ? "page paused" : "page runs", "game paused " + ${tcl(GPAUSED)}, "focus " + (document.activeElement?.tagName ?? "none")].join(", ")`);
const running = () => value(`${fig}.classList.contains("toy-active") && !${fig}.ztkDemo.paused && ${tcl(GPAUSED)} === "0"`);
// A double tap, a long press, and a tap with two fingers on the game:
// none of them pauses the game.
const gestureRun = async (tag, canvas, [x, y]) => {
  const [px, py] = await gamePoint(canvas, x, y);
  for (let i = 0; i < 2; i++) { await touch("touchStart", [[px, py]]); await wait(40); await touch("touchEnd", []); await wait(80); }
  await wait(300);
  check(await running(), `${tag}: a double tap does not pause the game (${await runState()})`);
  await tap(px, py, 900);
  check(await running(), `${tag}: a long press does not pause the game (${await runState()})`);
  await touch("touchStart", [[px - 30, py], [px + 30, py]]);
  await wait(60);
  await touch("touchEnd", []);
  await wait(200);
  check(await running(), `${tag}: a tap with two fingers does not pause the game (${await runState()})`);
};

// The gestures of each game (docs/toys.md), with the touch events of
// the protocol on its canvas. The game is on its first level or run.
const gestures = async (tag, g) => {
  if ((g.game ?? g.name) === "lamplighter") {
    // A tap jumps: the hero leaves the ground.
    await until(`${tcl("set h(ground)")} === "1"`, 3000);
    const y0 = await tclNum("set h(y)");
    await tapGame(".nb.s0", 236, 140, 40);
    await until(`${tcl("set h(y)")} < ${y0 - 4}`, 20000);
    check((await tclNum("set h(y)")) < y0 - 4, `${tag}: a tap on the street jumps (y ${y0} to ${await tclNum("set h(y)")})`);
    check(await value(tcl("set g(auto)")) === "1", `${tag}: the hero walks by itself`);
    // The hero walks 1.7 pixels or more in each frame. A loaded host can
    // draw few frames in a second, so the check counts frames.
    const x0 = await tclNum("set h(x)"), f0 = await tclNum("set g(frames)"), t0 = Date.now();
    await until(`${tcl("set g(frames)")} - ${f0} >= 12 || !["run", "play"].includes(${tcl("set g(state)")})`, 30000);
    const x1 = await tclNum("set h(x)"), f1 = await tclNum("set g(frames)"), t1 = Date.now();
    check(f1 > f0 && x1 - x0 >= 1.6 * (f1 - f0), `${tag}: the street goes on with no input (x ${x0.toFixed(0)} to ${x1.toFixed(0)} in ${f1 - f0} frames, ${t1 - t0} ms)`);
    // Each tap of a row is one jump, and no tap pauses the game.
    // A missed jump records the state of the game and of the page at the
    // tap, so a failure on a loaded host names its cause (ztk#785).
    let jumps = 0, still = true;
    const missed = [];
    const why = `[${tcl("set g(state)")}, "ground " + ${tcl("set h(ground)")}, "buffer " + ${tcl("set h(buffer)")}, "paused " + ${tcl("set g(paused)")}, "active " + ${fig}.classList.contains("toy-active"), "focus " + (document.activeElement?.tagName ?? "none")].join(" ")`;
    // A tap counts only when the hero is on the ground just before it. On
    // a loaded host the hero can walk off a ledge between the check and
    // the tap; a tap in the air has a jump only if he lands within the 7
    // steps of the jump buffer, as for a player. Such a tap is tried again.
    let tries = 0;
    for (let i = 0; i < 6 && tries < 12; tries++) {
      await until(`${tcl("set h(ground)")} === "1"`, 5000);
      const j0 = await tclNum("set h(y)");
      const before = await value(why);
      const grounded = / ground 1 /.test(before);
      await tapGame(".nb.s0", 120 + i * 40, 130, 40);
      if (await until(`${tcl("set h(y)")} < ${j0 - 4}`, 5000)) { jumps++; i++; }
      else if (grounded) { missed.push(`tap ${i + 1}: before ${before}; after ${await value(why)}`); i++; }
      if (!(await running())) still = false;
    }
    check(jumps === 6, `${tag}: six taps on the ground give six jumps (${jumps} in ${tries} taps${missed.length ? "; " + missed.join("; ") : ""})`);
    check(still && (await running()), `${tag}: no tap pauses the game (${await runState()})`);
    await gestureRun(tag, ".nb.s0", [236, 130]);
    await tapGame(".nb.s0", 458, 14);
    await wait(150);
    check(await value(tcl("set g(paused)")) === "1", `${tag}: a tap on the mark II pauses`);
    check(await value(`${fig}.classList.contains("toy-active")`), `${tag}: the mark II keeps the keys in the game`);
    await tapGame(".nb.s0", 300, 120);
    await wait(150);
    check(await value(tcl("set g(paused)")) === "0" && (await running()), `${tag}: a tap plays on (${await runState()})`);
  } else if ((g.game ?? g.name) === "skatepond") {
    // First Ice: a tap on the flag skates there in two pushes.
    await tapGame(".c", 9.5 * 28, 7.5 * 28);
    check(await until(`${tcl("set g(state)")} === "clear"`, 60000), `${tag}: a tap on the flag skates to it (state ${await state()}, moves ${await value(tcl("set g(moves)"))})`);
    check(await value(tcl("set g(moves)")) === "2", `${tag}: the way has the fewest pushes (moves ${await value(tcl("set g(moves)"))})`);
    check(await running(), `${tag}: a tap on a square does not pause the game (${await runState()})`);
    await tapGame(".c", 168, 126);
    await until(`${tcl("set g(level)")} === "1"`, 3000);
    check(await value(tcl("list $g(state) $g(level)")) === "play 1", `${tag}: a tap after the flag opens the next pond (${await value(tcl("list $g(state) $g(level)"))})`);
    await wait(1000);
    await dragGame(".c", 80, 120, 150, 124);
    await until(`${tcl("set sk(t)")} === "1"`, 30000);
    check(await value(tcl("list $sk(x) $sk(y)")) === "6 1", `${tag}: a swipe right pushes the skater to the snow (${await value(tcl("list $sk(x) $sk(y)"))})`);
    check(await running(), `${tag}: a swipe does not pause the game (${await runState()})`);
    const undo = await value(widgetBox(".side.act.undo"));
    await tap(undo.x + undo.w / 2, undo.y + undo.h / 2);
    check(await value(tcl("list $sk(x) $sk(y) $g(moves)")) === "1 1 0", `${tag}: a tap on Undo takes the push back (${await value(tcl("list $sk(x) $sk(y) $g(moves)"))})`);
    // A tap on a square of the pond moves the skater.
    const m0 = await value(tcl("list $sk(x) $sk(y)"));
    await tapGame(".c", 6.5 * 28, 1.5 * 28);
    await until(`${tcl("list $sk(x) $sk(y)")} !== "${m0}"`, 20000);
    check(await value(tcl("list $sk(x) $sk(y)")) !== m0 && (await running()), `${tag}: a tap on a square moves the skater and does not pause the game (${m0} to ${await value(tcl("list $sk(x) $sk(y)"))}, ${await runState()})`);
    await gestureRun(tag, ".c", [168, 126]);
  } else {
    const h0 = await tclNum("set heat");
    await dragGame(".c", 200, 190, 200, 120);
    const h1 = await tclNum("set heat");
    check(h1 > h0 + 0.4, `${tag}: a drag up on the sky raises the burner (heat ${h0.toFixed(2)} to ${h1.toFixed(2)})`);
    await dragGame(".c", 200, 100, 200, 140);
    const h2 = await tclNum("set heat");
    check(h2 < h1 - 0.25, `${tag}: a drag down on the sky lowers the burner (heat ${h1.toFixed(2)} to ${h2.toFixed(2)})`);
    check(await running(), `${tag}: a drag does not pause the game (${await runState()})`);
    if (await state() !== "play") await value(tcl("start $g(level)"));
    await gestureRun(tag, ".c", [200, 140]);
    // The pause works in flight: a slow host can land or crash the
    // balloon during the drags, so the flight starts again first.
    if (await state() !== "play") await value(tcl("start $g(level)"));
    await tapGame(".c", 405, 16);
    await wait(150);
    check(await value(tcl("set g(paused)")) === "1", `${tag}: a tap on the mark II pauses`);
    await tapGame(".c", 200, 120);
    await wait(150);
    check(await value(tcl("set g(paused)")) === "0", `${tag}: a tap plays on`);
  }
};

const only = process.env.ZTK_TOUCH_ONLY;
for (const dev of DEVICES) {
  for (const g of GAMES.filter((x) => !only || only.split(",").includes(x.name))) {
    const tag = `${g.name} ${dev.name}`;
    fig = g.sel ? `document.querySelector(${JSON.stringify(g.sel)})` : FIRST;
    await open(dev, base + g.url, false, true);
    await until(`Boolean(${fig}) && document.readyState === "complete"`);
    await value(`window.__menus = []; addEventListener("contextmenu", (e) => __menus.push(e.defaultPrevented));`);
    check((await value(`document.querySelector('meta[name="viewport"]')?.content ?? ""`)).includes("width=device-width"), `${tag}: the viewport tag has width=device-width`);
    check(await value(`matchMedia("(pointer: coarse)").matches`), `${tag}: the page sees a touch screen`);
    await value(`${fig}.scrollIntoView({ block: "center", behavior: "instant" })`);
    await wait(300);
    check(/tap/i.test(await value(`${fig}.querySelector(".toy-go")?.textContent ?? ""`)), `${tag}: the cover says tap on a touch screen`);
    // A tap on the cover starts the game.
    const go = await value(rect(`${fig}.querySelector(".toy-go")`));
    await tap(go.x + go.w / 2, go.y + go.h / 2);
    const live = await until(`Boolean(${fig}.ztkDemo?.h) && ${fig}.classList.contains("toy-active")`, 60000);
    check(live, `${tag}: a tap on the cover starts the game`);
    if (!live) continue;
    await wait(1200);
    check(await state() === "title", `${tag}: the game shows its title screen`);
    await shot(`${g.name}-${dev.name}-title`);
    // No touch buttons, and a tap in the middle of the title starts the
    // game: Continue, the first level of each game.
    check(await noPad(), `${tag}: the page shows no touch buttons (${await padState()})`);
    check(/tap|drag|swipe/i.test(await value(`${fig}.querySelector(".toy-keys")?.textContent ?? ""`)), `${tag}: the cover tells the gestures ("${await value(`${fig}.querySelector(".toy-keys")?.textContent ?? ""`)}")`);
    await tapGame(g.canvas, g.mid[0], g.mid[1], 80);
    await until(`${tcl("set g(state)")} === "${g.first}"`, 5000);
    check(await state() === g.first, `${tag}: a tap in the middle of the title starts the game (state ${await state()})`);
    check(await value(tcl("set g(level)")) === "0", `${tag}: Continue starts the first level (level ${await value(tcl("set g(level)"))})`);
    // The keyboard of the screen stays closed in a game.
    const ta = `${fig}.querySelector(".ld-frame textarea")`;
    // A tap can move the focus to the body for a moment (PHONE_BLUR), and
    // the page gives it back to the game at the next animation frame. A
    // loaded host draws that frame late, so the check waits for it (ztk#785).
    await until(`document.activeElement === ${ta}`, 3000);
    check(await value(`document.activeElement === ${ta}`), `${tag}: the game has the focus (focus ${await value("document.activeElement?.tagName ?? 'none'")})`);
    check(await value(`${ta}.inputMode === "none"`), `${tag}: the keyboard of the screen stays closed (inputmode ${await value(`${ta}.inputMode || "unset"`)})`);
    check(parseFloat(await value(`getComputedStyle(${ta}).fontSize`)) >= 16, `${tag}: the focus of the input does not zoom the page (font size ${await value(`getComputedStyle(${ta}).fontSize`)})`);
    await gestures(tag, g);
    await shot(`${g.name}-${dev.name}-play`);
    // A drag on the window does not scroll the page.
    const c = await value(rect(`${fig}.querySelector(".ld-frame canvas")`));
    const y0 = await value("scrollY");
    await drag([c.x + c.w * 0.4, c.y + c.h * 0.8], [c.x + c.w * 0.4, c.y + c.h * 0.1]);
    check((await value("scrollY")) === y0, `${tag}: a drag on the window does not scroll the page (scrollY ${y0} to ${await value("scrollY")})`);
    // A pinch on the window does not zoom the page.
    const mx = c.x + c.w / 2, my = c.y + c.h / 2;
    await touch("touchStart", [[mx - 20, my], [mx + 20, my]]);
    for (let i = 1; i <= 10; i++) { await wait(25); await touch("touchMove", [[mx - 20 - i * 10, my], [mx + 20 + i * 10, my]]); }
    await touch("touchEnd", []);
    await wait(400);
    check((await value("visualViewport.scale")) === 1, `${tag}: a pinch on the window does not zoom the page (scale ${await value("visualViewport.scale")})`);
    // A long press opens no menu and selects no text.
    for (const [what, sel] of [["the window", `${fig}.querySelector(".ld-frame canvas")`]]) {
      const r = await value(rect(sel));
      if (!r?.w) continue;
      await value("__menus.length = 0; getSelection().removeAllRanges()");
      await tap(r.x + r.w / 2, r.y + r.h / 2, 1100);
      const menus = await value("__menus");
      check(menus.every(Boolean), `${tag}: a long press on ${what} opens no menu (${menus.length} contextmenu, ${menus.filter((x) => !x).length} not prevented)`);
      check((await value("getSelection().toString()")) === "", `${tag}: a long press on ${what} selects no text ("${await value("getSelection().toString()")}")`);
    }
    await viewChecks(`${tag} portrait`, g);
    await shot(`${g.name}-${dev.name}-portrait`);
    // A turn of the phone.
    await view(dev, true);
    await viewChecks(`${tag} landscape`, g);
    await shot(`${g.name}-${dev.name}-landscape`);
    await view(dev, false);
    await viewChecks(`${tag} portrait again`, g);
    if (!g.noFull) await fullTest(tag, g, dev, "API");
    // The fallback where the Fullscreen API is absent.
    if (g.fallback && !g.noFull) {
      await open(dev, base + g.url, true, true);
      const ok = await startGame(tag, g);
      check(ok, `${tag}: the game starts on a page with no Fullscreen API`);
      if (ok) await fullTest(tag, g, dev, "fallback");
    }
  }
}
// The playground with the sign-in example on each phone, in portrait
// and in landscape: no horizontal scroll, the window inside the page, a
// tap on an entry goes to the place under the finger and opens the
// keyboard of the screen, a tap after the focus leaves the entry closes
// it, no focus zooms the page, a drag on the window does not scroll the
// page, and the editor fits the page.
const pg = 'document.querySelector(".stage canvas")';
// The box of a widget of the playground in CSS pixels of the viewport.
const pgBox = (path) => `(() => {
  const c = ${pg}.getBoundingClientRect();
  const n = (s) => Number(ztk.eval(s).result);
  const k = c.width / n("winfo width .");
  return { x: c.left + (n("winfo rootx ${path}") - n("winfo rootx .")) * k, y: c.top + (n("winfo rooty ${path}") - n("winfo rooty .")) * k,
    w: n("winfo width ${path}") * k, h: n("winfo height ${path}") * k };
})()`;
const playChecks = async (tag, dev, landscape) => {
  // On a phone the layout viewport grows to the width of a wide page, so
  // the checks use the width of the screen.
  const vw = landscape ? dev.height : dev.width, vh = landscape ? dev.width : dev.height;
  const sw = await value("document.documentElement.scrollWidth");
  check(sw <= vw && (await value("innerWidth")) === vw, `${tag}: no horizontal scroll (page width ${sw}, layout viewport ${await value("innerWidth")}, screen ${vw})`);
  await value(`${pg}.scrollIntoView({ block: "center", behavior: "instant" })`);
  await wait(300);
  const c = await value(rect(pg));
  check(c.x >= -0.5 && c.x + c.w <= vw + 0.5, `${tag}: the window is inside the page (x ${c.x.toFixed(0)} to ${(c.x + c.w).toFixed(0)}, viewport ${vw})`);
  const st = await value(rect(`document.querySelector(".stage")`));
  check(c.x >= st.x - 0.5 && c.x + c.w <= st.x + st.w + 0.5 && c.y >= st.y - 0.5 && c.y + c.h <= st.y + st.h + 0.5,
    `${tag}: the stage shows the whole window (window ${Math.round(c.w)}x${Math.round(c.h)}, stage ${Math.round(st.w)}x${Math.round(st.h)})`);
  // A window wider than the stage shows smaller, from the same backing
  // store: the store has at least the CSS size times devicePixelRatio,
  // and the same aspect ratio.
  const store = await value(`[${pg}.width, ${pg}.height]`);
  const dpr = await value("devicePixelRatio");
  check(store[0] >= c.w * dpr - 3 && Math.abs(store[0] / store[1] - c.w / c.h) < 0.01,
    `${tag}: the canvas is sharp (backing store ${store[0]}x${store[1]}, CSS ${c.w.toFixed(1)}x${c.h.toFixed(1)} at ratio ${dpr})`);
  // A tap on the email entry: the place, the focus, and the keyboard.
  await value(tcl0("focus .; bind all <ButtonPress-1> {+set ::touchtest [list %W %x %y]}; set ::touchtest {}"));
  const e = await value(pgBox(".card.email"));
  const ew = Number(await value(tcl0("winfo width .card.email"))), eh = Number(await value(tcl0("winfo height .card.email")));
  await tap(e.x + e.w * 0.25, e.y + e.h * 0.5);
  await wait(300);
  const got = String(await value(tcl0("set ::touchtest"))).split(" ");
  check(got[0] === ".card.email" && Math.abs(Number(got[1]) - ew * 0.25) <= 2 && Math.abs(Number(got[2]) - eh * 0.5) <= 2,
    `${tag}: a tap on the entry goes to the place under the finger (got ${got.join(" ") || "no press"}, expected .card.email ${(ew * 0.25).toFixed(0)} ${(eh * 0.5).toFixed(0)})`);
  const ta = `${pg}.parentElement.querySelector("textarea")`;
  check(await value(`document.activeElement === ${ta} && ${ta}.inputMode === "text"`) && (await value(tcl0("focus"))) === ".card.email",
    `${tag}: a tap on the entry opens the keyboard of the screen (focus ${await value(tcl0("focus"))}, inputmode ${await value(`${ta}.inputMode`)})`);
  // The focus leaves the entry: the next tap closes the keyboard.
  await value(tcl0("focus ."));
  const t = await value(pgBox(".card.title"));
  await tap(t.x + t.w / 2, t.y + t.h / 2);
  await wait(300);
  check(await value(`${ta}.inputMode === "none"`), `${tag}: a tap after the focus leaves the entry closes the keyboard (inputmode ${await value(`${ta}.inputMode`)})`);
  // No focus zooms the page: Safari zooms on a field under 16 px.
  for (const [what, sel] of [["the input of the window", ta], ["the editor", `document.getElementById("code")`], ["the example list", `document.getElementById("pick")`]]) {
    const fs = parseFloat(await value(`getComputedStyle(${sel}).fontSize`));
    check(fs >= 16, `${tag}: the focus of ${what} does not zoom the page (font size ${fs}px)`);
  }
  // A drag on the window does not scroll the page.
  await value(`${pg}.scrollIntoView({ block: "center", behavior: "instant" })`);
  await wait(200);
  const c2 = await value(rect(pg));
  const y0 = await value("scrollY");
  await drag([c2.x + c2.w * 0.5, c2.y + c2.h * 0.9], [c2.x + c2.w * 0.5, c2.y + c2.h * 0.1]);
  check((await value("scrollY")) === y0, `${tag}: a drag on the window does not scroll the page (scrollY ${y0} to ${await value("scrollY")})`);
  // The editor fits the width of the page and has room for lines.
  const ed = await value(rect(`document.getElementById("code")`));
  check(ed.x >= -0.5 && ed.x + ed.w <= vw + 0.5 && ed.h >= Math.min(200, vh * 0.5), `${tag}: the editor fits the page (${Math.round(ed.w)}x${Math.round(ed.h)} at x ${Math.round(ed.x)} in ${vw}x${vh})`);
};
// The picker of the Toys page: the count of lines under the frame is
// for the game in the frame.
fig = FIRST;
if (!only || only.split(",").includes("picker")) {
  await open(DEVICES[0], base + "toys/?game=lamplighter");
  await until(`Boolean(document.querySelector(".toy-pick button")) && document.readyState === "complete"`);
  for (const slug of ["skate-pond", "tin-moon", "lamplighter"]) {
    const g = await value(`(() => { const p = [...document.querySelectorAll("pre.toy-game")].find((x) => x.dataset.slug === "${slug}"); return { name: p.dataset.name, lines: p.textContent.split("\\n").length - 1 }; })()`);
    await value(`document.querySelector('.toy-pick button[data-game="${g.name}"]').click()`);
    await wait(300);
    const text = await value(`${fig}.querySelector(".ld-more summary").textContent`);
    check(text === `The code: ${g.lines} lines of Tcl`, `picker ${slug}: the count of lines is for the game in the frame ("${text}", ${g.lines} lines)`);
  }
}
if (!only || only.split(",").includes("playground")) {
  for (const dev of DEVICES) {
    await open(dev, base + "play/?example=signin");
    await until(`window.ztkResult?.ok === true`, 60000);
    await wait(800);
    // The page has touch points, so the app has a touch screen (ztk#897).
    const touchscreen = await value(tcl0("tk touchscreen")), form = await value(tcl0("ztk::platform form"));
    check(touchscreen === "1" && form === "phone", `playground ${dev.name}: tk touchscreen is 1 and ztk::platform form is phone (${touchscreen}, ${form})`);
    const ta = `${pg}.parentElement.querySelector("textarea")`;
    check(await value(`${ta}.inputMode`) === "text", `playground ${dev.name}: the input has inputmode text while an entry has the focus (focus ${await value(tcl0("focus"))})`);
    await playChecks(`playground ${dev.name} portrait`, dev, false);
    await shot(`playground-${dev.name}-portrait`);
    await view(dev, true);
    await playChecks(`playground ${dev.name} landscape`, dev, true);
    await shot(`playground-${dev.name}-landscape`);
    await view(dev, false);
  }
}
clearTimeout(timer);
child.kill();
process.exit(fail);
