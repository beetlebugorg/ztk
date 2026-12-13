// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// The page of an app that fills the window (`APPS` of docs/site/fm/ztk.tcl,
// #965): the bundle apps/NAME/NAME.wasm of the site build, with the text
// of apps/NAME/app.css in ::app_css. The canvas follows the size of the
// window (mount with size "fill"), and the app lays out at each size.
// Below 760 CSS pixels the page keeps its still picture: the app needs a
// wide window.

const page = document.querySelector("main.app-page");
const name = page.dataset.app;
const base = new URL("../play/", import.meta.url);
const dir = new URL(`../apps/${name}/`, import.meta.url);
const stage = page.querySelector(".ap-stage");
const note = page.querySelector(".ap-note");
const wide = () => matchMedia("(min-width: 760px)").matches;

// A Tcl word of a text in braces, for a text with balanced braces and
// no backslash.
function braced(text) {
  let depth = 0;
  for (const ch of text) {
    if (ch === "\\") throw new Error("a backslash in the text of the app");
    depth += ch === "{" ? 1 : ch === "}" ? -1 : 0;
    if (depth < 0) break;
  }
  if (depth !== 0) throw new Error("unbalanced braces in the text of the app");
  return `{${text}}`;
}

// The layout shifts of the page, for the check of tests/site.sh.
let shift = 0;
if (typeof PerformanceObserver !== "undefined" && PerformanceObserver.supportedEntryTypes?.includes("layout-shift")) {
  new PerformanceObserver((list) => { for (const e of list.getEntries()) if (!e.hadRecentInput) shift += e.value; })
    .observe({ type: "layout-shift", buffered: true });
}

// The window of the app keeps the size of the stage. A `wm geometry .`
// of the app, which can come after the first size, changes the canvas,
// and a fallback of the renderer puts a new canvas in place of the old
// one; each time the window gets the size of the stage again. ztk.js of
// a release after 1.0.0-beta.19 does this too (ztk#2367).
function keepFill(app) {
  let watched = null;
  const fit = () => {
    if (watched !== app.canvas) {
      if (watched) size.unobserve(watched);
      watched = app.canvas;
      size.observe(watched);
    }
    const w = stage.clientWidth, h = stage.clientHeight;
    if (!(w > 0 && h > 0)) return;
    const r = watched.getBoundingClientRect();
    if (Math.abs(r.width - w) > 0.5 || Math.abs(r.height - h) > 0.5) app.resize(w, h);
  };
  const size = new ResizeObserver(fit);
  size.observe(stage);
  new MutationObserver(fit).observe(stage, { childList: true });
  fit();
}

async function startApp() {
  if (!wide()) {
    note.textContent = "The panel needs a window 760 pixels wide. This is a picture of it.";
    return { narrow: true };
  }
  try {
    const m = await import(new URL("ztk.js", base).href);
    const css = await fetch(new URL("app.css", dir)).then((r) => (r.ok ? r.text() : Promise.reject(new Error(`app.css: ${r.status}`))));
    const app = await m.mount(stage, { wasm: new URL(`${name}.wasm`, dir), fonts: new URL("fonts/", base), size: "fill", script: `set ::app_css ${braced(css)}` });
    app.canvas.setAttribute("aria-label", `The app ${name}, running live`);
    keepFill(app);
    page.querySelector(".ap-still")?.remove();
    note.remove();
    page.classList.add("ap-live");
    return { app, first: performance.now() };
  } catch (e) {
    note.textContent = `The live app did not start: ${e.message ?? e}`;
    return { error: String(e.message ?? e) };
  }
}

// The check of tests/site.sh (?apptest): the window of the app has the
// size of the page, its values move, a click on a view changes the main
// pane, the pause button stops the values, and the page has no layout
// shift. The result is JSON in the element "result".
async function appTest(started) {
  const out = { narrow: !!started.narrow, error: started.error ?? null, still: !!page.querySelector(".ap-still"), checks: {} };
  const wait = (ms) => new Promise((r) => setTimeout(r, ms));
  if (started.app) {
    const app = started.app;
    out.first_ms = Math.round(started.first);
    await wait(500);
    const [ww, wh] = app.eval("list [winfo width .] [winfo height .]").result.split(" ").map(Number);
    out.window = [ww, wh];
    const r = stage.getBoundingClientRect();
    out.stage = [Math.round(r.width), Math.round(r.height)];
    out.checks.fill = Math.abs(ww - r.width) <= 1 && Math.abs(wh - Math.max(r.height, 560)) <= 1;
    const click = (path) => {
      const [x, y] = app.eval(`list [expr {[winfo rootx ${path}] + [winfo width ${path}] / 2}] [expr {[winfo rooty ${path}] + [winfo height ${path}] / 2}]`).result.split(" ").map(Number);
      const r = app.canvas.getBoundingClientRect();
      const k = r.width / ww;
      const o = { clientX: r.left + x * k, clientY: r.top + y * k, button: 0, pointerId: 1, bubbles: true };
      for (const t of ["pointermove", "pointerdown", "pointerup"]) app.canvas.dispatchEvent(new PointerEvent(t, o));
    };
    const time = () => app.eval(".app.tl.h.time cget -text").result;
    await wait(1000);
    const t0 = time();
    await wait(1500);
    out.checks.live = t0 !== time();
    click(".app.body.nav.events");
    await wait(300);
    out.checks.view = app.eval("lindex $::route 0 1").result === "events";
    click(".app.bar.pause");
    await wait(300);
    const t1 = time();
    await wait(1500);
    out.checks.pause = app.eval("set ::paused").result === "1" && t1 === time();
  }
  out.shift = shift;
  const pre = document.createElement("pre");
  pre.id = "result";
  pre.hidden = true;
  pre.textContent = JSON.stringify(out);
  document.body.append(pre);
}

startApp().then((r) => {
  if (new URLSearchParams(location.search).has("apptest")) appTest(r);
});
