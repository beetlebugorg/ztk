// SPDX-License-Identifier: BSD-2-Clause
// The showcases of a page (`<!-- showcase: WxH; narrow: WxH -->` in the
// Markdown): a ztk app in the page itself, with no example card and no
// toolbar. The app has a fixed logical size, and its canvas fills the
// width of the stage, so ztk.js renders it sharp at that scale. The stage
// is as wide as the window, less a margin, and its height follows its width, so nothing moves while the
// app animates. Below 640 CSS pixels the app gets its narrow size and
// the variable ::ztk_narrow, for a layout that fits a phone. The app
// starts when the stage comes near the view.
//
// A showcase of an app (`<!-- app: NAME; size: WxH -->`) runs the bundle
// apps/NAME/NAME.wasm of the site build (`ztk bundle --target wasm`), and
// gives it the text of apps/NAME/app.css in ::app_css. Its stage shows a
// still picture until the first frame. Below 640 CSS pixels it keeps the
// picture: such an app needs a wide window (#923).

const base = new URL("../play/", import.meta.url);
const load = () => (globalThis.ztkDocsModule ??= import(new URL("ztk.js", base).href)
  .then(async (m) => ({ m, module: await m.compileModule(new URL("ztk.wasm", base)) })));

// The width of a stage: the window less 24 pixels at each side, at most
// 1,600 pixels, centered in the window. It goes over the sidebar while
// it is in view. On a phone it is the width of the text column.
function fit(fig) {
  fig.style.width = "";
  fig.style.marginLeft = "";
  const cw = document.documentElement.clientWidth;
  if (cw < 640) return;
  const col = fig.getBoundingClientRect();
  const width = Math.max(col.width, Math.min(1600, cw - 48));
  fig.style.width = `${width}px`;
  fig.style.marginLeft = `${(cw - width) / 2 - col.left}px`;
}

const narrow = () => matchMedia("(max-width: 639px)").matches;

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

async function startApp(fig) {
  const stage = fig.querySelector(".sc-stage");
  const note = stage.querySelector(".sc-poster");
  const name = fig.dataset.app;
  const [w, h] = fig.dataset.size.split("x").map(Number);
  if (narrow()) {
    note.textContent = "On a phone this page shows a picture of the panel: the live app needs a window 760 pixels wide.";
    return { narrow: true };
  }
  const dir = new URL(`../apps/${name}/`, import.meta.url);
  const canvas = document.createElement("canvas");
  canvas.setAttribute("aria-label", `The app ${name}, running live`);
  canvas.style.cssText = "display:block;width:100%;height:100%;touch-action:none";
  try {
    const m = await import(new URL("ztk.js", base).href);
    const css = await fetch(new URL("app.css", dir)).then((r) => (r.ok ? r.text() : Promise.reject(new Error(`app.css: ${r.status}`))));
    stage.append(canvas);
    // The fonts of the playground, which the reader may have in the cache.
    const app = await m.mount(canvas, { wasm: new URL(`${name}.wasm`, dir), fonts: new URL("fonts/", base), size: [w, h], script: `set ::app_css ${braced(css)}` });
    stage.querySelector(".sc-still")?.remove();
    note.remove();
    fig.classList.add("sc-live");
    return { app, first: performance.now() };
  } catch (e) {
    canvas.remove();
    note.textContent = `The live app did not start: ${e.message ?? e}`;
    return { error: String(e.message ?? e) };
  }
}

// The check of tests/site.sh (?apptest): a click on a view changes the
// main pane, the pause button stops the values, and the page has no
// layout shift. The result is JSON in the element "result".
async function appTest(fig, started) {
  const out = { narrow: !!started.narrow, error: started.error ?? null, still: !!fig.querySelector(".sc-still"), checks: {} };
  const wait = (ms) => new Promise((r) => setTimeout(r, ms));
  if (started.app) {
    const app = started.app;
    out.first_ms = Math.round(started.first);
    const [w] = fig.dataset.size.split("x").map(Number);
    const click = (path) => {
      const [x, y] = app.eval(`list [expr {[winfo rootx ${path}] + [winfo width ${path}] / 2}] [expr {[winfo rooty ${path}] + [winfo height ${path}] / 2}]`).result.split(" ").map(Number);
      const r = app.canvas.getBoundingClientRect();
      const k = r.width / w;
      const o = { clientX: r.left + x * k, clientY: r.top + y * k, button: 0, pointerId: 1, bubbles: true };
      for (const t of ["pointermove", "pointerdown", "pointerup"]) app.canvas.dispatchEvent(new PointerEvent(t, o));
    };
    const time = () => app.eval(".app.tl.h.time cget -text").result;
    await wait(1500);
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
  pre.textContent = JSON.stringify(out);
  document.body.append(pre);
}

async function start(fig) {
  const stage = fig.querySelector(".sc-stage");
  const code = fig.querySelector("pre code").textContent;
  const small = narrow();
  const [w, h] = (small ? fig.dataset.narrow : fig.dataset.size).split("x").map(Number);
  fig.classList.toggle("sc-narrow", small);
  const canvas = document.createElement("canvas");
  canvas.setAttribute("aria-label", "An interactive piece, running live");
  canvas.style.cssText = "display:block;width:100%;height:100%;touch-action:none";
  try {
    const { m, module } = await load();
    // The canvas is in the page before the start, so that ztk.js reads
    // its CSS size for the scale.
    const poster = stage.querySelector(".sc-poster");
    stage.append(canvas);
    poster.hidden = true;
    await m.mount(canvas, { module, size: [w, h], script: `set ::ztk_narrow ${small ? 1 : 0}\n${code}` });
    poster.remove();
    fig.classList.add("sc-live");
  } catch (e) {
    canvas.remove();
    const poster = stage.querySelector(".sc-poster");
    poster.hidden = false;
    poster.textContent = `The piece did not start: ${e.message ?? e}`;
  }
}

// A build stage (assets/stage.js) is a showcase too: it gets the same
// width. site.css gives it a larger handheld from 1,100 pixels.
for (const stage of document.querySelectorAll(".stage")) {
  fit(stage);
  addEventListener("resize", () => fit(stage));
}

for (const fig of document.querySelectorAll("figure.showcase")) {
  fit(fig);
  addEventListener("resize", () => fit(fig));
  const seen = new IntersectionObserver((entries) => {
    if (!entries.some((e) => e.isIntersecting)) return;
    seen.disconnect();
    if (!fig.dataset.app) return start(fig);
    startApp(fig).then((r) => {
      if (new URLSearchParams(location.search).has("apptest")) appTest(fig, r);
    });
  }, { rootMargin: "200px" });
  seen.observe(fig);
}
