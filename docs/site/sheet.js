// SPDX-License-Identifier: BSD-2-Clause
// The live cells of the contact sheet of a page of the widget reference
// (z::sheet of docs/site/fm/ztk.tcl). A cell with data-live shows its
// picture first. When the sheet comes near the view, the cell runs the
// sample script of the page (the <script type="text/x-tcl"> of the
// sheet) in the web build of ztk (play/ztk.wasm), on a canvas over the
// picture, at the same size and with the same crop. The picture stays
// until the first frame, and it stays when the start fails. The cell
// keeps its link to the full picture: the canvas takes no input.
//
// data-mode of the sheet, or ?sheet= in the URL: "all" starts each live
// cell; "one" starts the first cell that matches the color scheme of the
// page, and the other cells start on a tap. window.ztkSheet has the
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
  try {
    const { m, module } = await load();
    a.append(canvas);
    const app = await m.mount(canvas, { module, size: [w, h], theme: li.dataset.theme, touch: li.dataset.touch === "1", script });
    li.dataset.state = "live";
    a.classList.add("live");
    stats.live.push(Math.round(performance.now() - stats.start));
    stats.bytes.push(app.exports?.memory?.buffer?.byteLength ?? 0);
  } catch (e) {
    canvas.remove();
    li.dataset.state = "failed";
    stats.failed.push(String(e.message ?? e));
  }
}

for (const sheet of document.querySelectorAll(".ztk-sheet[data-sample]")) {
  const script = document.getElementById(sheet.dataset.sample)?.textContent;
  if (!script) continue;
  const cells = [...sheet.querySelectorAll("li[data-live]")];
  const dark = matchMedia("(prefers-color-scheme: dark)").matches || document.documentElement.dataset.theme === "dark";
  const first = cells.find((li) => (li.dataset.theme === "dark") === dark) ?? cells[0];
  const view = new IntersectionObserver((entries) => {
    if (!entries.some((e) => e.isIntersecting)) return;
    view.disconnect();
    for (const li of (override ?? sheet.dataset.mode) === "all" ? cells : [first]) run(li, script);
  }, { rootMargin: "200px" });
  view.observe(sheet);
  // A tap on a cell that is not live starts it; the next tap opens the
  // full picture.
  for (const li of cells) {
    li.querySelector("a").addEventListener("click", (e) => {
      if (li.dataset.state) return;
      e.preventDefault();
      run(li, script);
    });
  }
}
