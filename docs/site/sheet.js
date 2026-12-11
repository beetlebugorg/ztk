// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// The live cells of the contact sheet of a page of the widget reference
// (z::sheet of docs/site/fm/ztk.tcl). A cell with data-live shows its
// picture, and then runs the sample script of the page (the <script type="text/x-tcl"> of the sheet) in the web build of
// ztk (play/ztk.wasm), on a canvas over the picture, at the same size
// and with the same crop. The picture stays until the first frame, and
// it stays when the start fails. A live canvas takes the pointer and the
// keys, so the reader can use the widget; before that, the picture links
// to its full size.
//
// data-mode of the sheet, or ?sheet= in the URL: "all" (the default of
// the site) starts each live cell when the sheet comes near the view;
// "run" starts a cell at its button Run only; "one" starts the first cell that matches the color scheme
// of the page. window.ztkSheet has the
// numbers for the checks: the time of each live cell in milliseconds
// from the load of this file, and the bytes of the memory of its wasm.

const base = new URL("../play/", import.meta.url);
const load = () => (globalThis.ztkDocsModule ??= import(new URL("ztk.js", base).href)
  .then(async (m) => ({ m, module: await m.compileModule(new URL("ztk.wasm", base)) })));

const stats = (globalThis.ztkSheet = { start: performance.now(), live: [], bytes: [], failed: [] });
// ?sheet=all or ?sheet=one in the URL overrides data-mode, for the checks.
const override = new URLSearchParams(location.search).get("sheet");

async function run(li, script) {
  if (li.dataset.state) return;
  li.dataset.state = "starting";
  const a = li.querySelector("a");
  const [w, h] = li.dataset.size.split("x").map(Number);
  const [x, y, k] = [li.dataset.x, li.dataset.y, li.dataset.k].map(Number);
  const canvas = document.createElement("canvas");
  canvas.setAttribute("aria-hidden", "true");
  canvas.style.cssText = `position:absolute;left:${-x}px;top:${-y}px;width:${w * k}px;height:${h * k}px;pointer-events:none`;
  canvas.tabIndex = -1;
  const button = li.querySelector(".ztk-run");
  if (button) { button.disabled = true; button.textContent = "Starting"; }
  try {
    const { m, module } = await load();
    a.append(canvas);
    // The window keeps the size of the picture: with no fixed geometry the
    // toplevel takes the natural size of its widgets, as in Tk, and the
    // sample does not fill its cell.
    const sized = `wm geometry . ${w}x${h}\n${script}`;
    const app = await m.mount(canvas, { module, size: [w, h], theme: li.dataset.theme || "auto", touch: li.dataset.touch === "1", script: sized });
    li.dataset.state = "live";
    a.classList.add("live");
    // A live cell is the widget, no more a link (the click goes to the
    // widget): it is a group with the name of its picture.
    a.setAttribute("role", "group");
    a.setAttribute("aria-label", a.querySelector("img")?.alt || "Live sample");
    canvas.style.pointerEvents = "auto";
    canvas.removeAttribute("aria-hidden");
    // A cell that starts by itself does not take the focus from the page.
    if (button) canvas.focus({ preventScroll: true });
    if (button) button.textContent = "Live";
    stats.live.push(Math.round(performance.now() - stats.start));
    stats.bytes.push(app.exports?.memory?.buffer?.byteLength ?? 0);
  } catch (e) {
    canvas.remove();
    li.dataset.state = "failed";
    if (button) { button.disabled = false; button.textContent = "Run"; delete li.dataset.state; }
    stats.failed.push(String(e.message ?? e));
  }
}

// A cell with no theme of its own follows the scheme of the page ("auto"
// of mount, which also follows a later change): the
// choice Light or Dark of the site (data-theme on <html>) wins over the
// scheme of the system.
function pageDark() {
  const t = document.documentElement.dataset.theme;
  return t === "dark" ? true : t === "light" ? false : matchMedia("(prefers-color-scheme: dark)").matches;
}

for (const sheet of document.querySelectorAll(".ztk-sheet[data-sample]")) {
  const script = document.getElementById(sheet.dataset.sample)?.textContent;
  if (!script) continue;
  const cells = [...sheet.querySelectorAll("li[data-live]")];
  const dark = pageDark();
  const first = cells.find((li) => li.dataset.theme === "" || (li.dataset.theme === "dark") === dark) ?? cells[0];
  const mode = override ?? sheet.dataset.mode;
  if (mode === "all" || mode === "one") {
    const view = new IntersectionObserver((entries) => {
      if (!entries.some((e) => e.isIntersecting)) return;
      view.disconnect();
      for (const li of mode === "all" ? cells : [first]) run(li, script);
    }, { rootMargin: "200px" });
    view.observe(sheet);
  }
  for (const li of cells) {
    li.querySelector(".ztk-run")?.addEventListener("click", () => run(li, script));
    // A live cell is the widget: a click goes to it, not to the link.
    li.querySelector("a").addEventListener("click", (e) => {
      if (li.dataset.state === "live") e.preventDefault();
    });
  }
}
