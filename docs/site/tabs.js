// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// The language of a page with tab groups (`<!-- tabs -->` in the
// Markdown, and the language switch of the reference: z::tabs and
// z::langs of docs/site/fm/ztk.tcl). A group works with no script: each
// tab is a radio input with its label, and the first one is checked.
//
// With the script, the page has one switch of the language: the menu
// "Programming language" in the top bar (ztk#2333). Each group shows only
// the block of that language, and the radios, their labels, and the
// other blocks get `hidden`, so they are not in the accessibility tree.
// A screen reader hears one block for each example, not a tab list.
//
// Each group is a `role="group"` with a name from the heading of its
// example, such as "Example: -font FONT, in Go" (z::langName below).
// The name never is only the name of a language. A block of code that
// scrolls gets `tabindex="0"`, `role="region"`, and the same name, so a
// keyboard reader can scroll it. A block that does not scroll stays out
// of the tab order.
//
const key = "ztk-docs-lang";
const order = ["Tcl", "C (ztk)", "Zig", "Go", "Rust", "Tk C API"];
const groups = [...document.querySelectorAll(".tabs")];
const tabsOf = (g) => [...g.querySelectorAll(":scope > input[data-tab]")];
const hasCode = groups.length > 0 || document.querySelector("pre code[class*='language-']") !== null;
// A page with JavaScript tabs (the web pages) has it at the end.
const extra = [...new Set(groups.flatMap((g) => tabsOf(g).map((i) => i.dataset.tab)))].filter((n) => !order.includes(n));
const langs = [...order, ...extra];

function note(where, text) {
  let n = where.querySelector(":scope > .lang-note");
  if (!text) { n?.remove(); return; }
  if (!n) {
    n = document.createElement("p");
    n.className = "lang-note";
    where.prepend(n);
  }
  n.textContent = text;
}

// "Tcl", "Tcl and C", or "Tcl, C, and Zig".
function list(names) {
  if (names.length < 3) return names.join(" and ");
  return `${names.slice(0, -1).join(", ")}, and ${names[names.length - 1]}`;
}

// The text of the heading of the example of a group: the nearest
// heading before it in the page, as a reader sees it.
function headingOf(g) {
  // The text of a heading without its anchor link ("#").
  const words = (h) => {
    const c = h.cloneNode(true);
    for (const a of c.querySelectorAll("a[href^='#']")) if (a.textContent.trim().length <= 1) a.remove();
    return c.textContent.replace(/\s+/g, " ").trim();
  };
  for (let e = g; e && e !== document.body; e = e.parentElement) {
    for (let s = e.previousElementSibling; s; s = s.previousElementSibling) {
      if (/^H[1-6]$/.test(s.tagName)) return words(s);
      const h = s.querySelectorAll?.("h1, h2, h3, h4, h5, h6");
      if (h?.length) return words(h[h.length - 1]);
    }
  }
  return document.title.split(" · ")[0];
}

// The name of each group without its language: "Example: -font FONT",
// "Example 2: -font FONT", "Set and get: -font FONT", "Synopsis: text",
// or "Table: Options". Two groups of one page never have the same name.
function langNames() {
  const kind = (g) => {
    const before = g.previousElementSibling;
    if (before?.classList.contains("ref-sg")) return "Set and get";
    // The first block (Tcl) tells the kind of the group.
    const first = g.querySelector(":scope > .tab");
    if (first?.querySelector(":scope > table")) return "Table";
    if (first?.querySelector(":scope > pre.ref-syn")) return "Synopsis";
    if (first?.querySelector(":scope > pre.ref-ex-err")) return "Error example";
    if (g.classList.contains("ld-langs")) return "Code of the demo";
    return "Example";
  };
  const base = groups.map((g) => [kind(g), headingOf(g)]);
  const count = {};
  for (const [k, h] of base) count[k + "\t" + h] = (count[k + "\t" + h] ?? 0) + 1;
  const at = {};
  return base.map(([k, h]) => {
    const id = k + "\t" + h;
    at[id] = (at[id] ?? 0) + 1;
    return count[id] > 1 ? `${k} ${at[id]}: ${h}` : `${k}: ${h}`;
  });
}

// A block of code or a table that scrolls is in the tab order with a
// name, so a keyboard reader can scroll it; a block that fits is not.
// The browser can make a scroller focusable on its own, so a block that
// fits gets tabindex -1.
function scrollers() {
  // Two blocks under one heading get "Code: NAME" and "Code 2: NAME".
  const seen = {};
  for (const pre of document.querySelectorAll("main pre, main div.table")) {
    if (pre.closest("[hidden]") || pre.offsetParent === null) continue;
    const scrolls = pre.scrollWidth > pre.clientWidth + 1 || pre.scrollHeight > pre.clientHeight + 1;
    if (scrolls) {
      pre.tabIndex = 0;
      pre.setAttribute("role", "region");
      const g = pre.closest(".tabs[aria-label]");
      let name = g?.getAttribute("aria-label");
      if (!name) {
        const h = headingOf(pre);
        const kind = pre.tagName === "PRE" ? "Code" : "Table";
        seen[kind + h] = (seen[kind + h] ?? 0) + 1;
        name = seen[kind + h] > 1 ? `${kind} ${seen[kind + h]}: ${h}` : `${kind}: ${h}`;
      }
      pre.setAttribute("aria-label", name);
    } else if (pre.getAttribute("role") === "region") {
      pre.tabIndex = -1;
      pre.removeAttribute("role");
      pre.removeAttribute("aria-label");
    } else {
      pre.tabIndex = -1;
    }
  }
}

let names = [];
function choose(name) {
  groups.forEach((g, n) => {
    const tabs = tabsOf(g);
    // A group with no tab yet, as in a pane that the search panel still
    // fills, waits for the next choice. tools/site-check.tcl refuses a
    // built page with a group of no tab.
    if (!tabs.length) return;
    const tab = tabs.find((i) => i.dataset.tab === name);
    const on = tab ?? tabs[0];
    on.checked = true;
    for (const i of tabs) {
      i.hidden = true;
      const label = i.nextElementSibling;
      if (label?.tagName === "LABEL") label.hidden = true;
      const panel = label?.nextElementSibling;
      if (panel?.classList.contains("tab")) panel.hidden = i !== on;
    }
    g.setAttribute("role", "group");
    g.setAttribute("aria-label", `${names[n]}, in ${on.dataset.tab}`);
    note(g, tab ? "" : `No ${name} version of this example yet: it is in ${on.dataset.tab}.`);
  });
  document.documentElement.dataset.lang = document.body.dataset.lang = name;
  // A page with code and no tab group has its code only in Tcl.
  const main = document.querySelector("article, main");
  if (main && !groups.length) note(main, name === "Tcl" ? "" : `The code of this page is in Tcl only.`);
  scrollers();
}

// The search panel reads the language from <body data-lang>, also on a
// page with no code and no menu (docs/site/search-ext.tcl). Its `dom
// query` searches below <html>, so <body> has a copy of <html data-lang>.
{
  let s = null;
  try { s = localStorage.getItem(key); } catch { /* A private window has no storage. */ }
  document.documentElement.dataset.lang = document.body.dataset.lang = langs.includes(s) ? s : "Tcl";
}

if (hasCode) {
  let saved = null;
  try { saved = localStorage.getItem(key); } catch { /* A private window has no storage. */ }
  const start = langs.includes(saved) ? saved : "Tcl";

  const label = document.createElement("label");
  label.className = "lang-switch";
  const menu = document.createElement("select");
  menu.setAttribute("aria-label", "Programming language");
  for (const n of langs) menu.append(new Option(n, n, false, n === start));
  label.append(menu);
  const end = document.querySelector(".bb-end");
  if (end) end.insertBefore(label, end.querySelector(".bb-theme"));
  else (document.querySelector("article, main") ?? document.body).prepend(label);

  // A choice of a language from the menu. The page keeps its scroll
  // position: a group above the reader can change its height with the
  // language.
  const pick = (name) => {
    const anchor = groups.find((g) => g.getBoundingClientRect().bottom > 0) ?? groups[0];
    const top = anchor?.getBoundingClientRect().top ?? 0;
    menu.value = name;
    choose(name);
    if (anchor) window.scrollBy(0, anchor.getBoundingClientRect().top - top);
    try { localStorage.setItem(key, name); } catch { /* A private window has no storage. */ }
  };
  menu.addEventListener("change", () => pick(menu.value));
  names = langNames();
  document.documentElement.classList.add("one-lang");
  // A page shown again from the cache of the browser keeps the language of
  // the other pages.
  window.addEventListener("pageshow", () => {
    let s = null;
    try { s = localStorage.getItem(key); } catch { /* none */ }
    if (s && langs.includes(s) && s !== menu.value) { menu.value = s; choose(s); }
  });
  choose(start);
}
// A page with no tab group and no menu still gets its scrolling blocks in
// the tab order.
if (!hasCode) scrollers();
// A block in a <details> gets its place in the tab order when it opens.
document.addEventListener("toggle", (e) => { if (e.target.open) scrollers(); }, true);
// A block can start or stop to scroll when its own width changes: with the
// window, or when any part of the page around it gets narrow or wide. So the
// observer looks at each block that can scroll, not at the column.
{
  let wait = 0;
  const sizes = new ResizeObserver(() => { clearTimeout(wait); wait = setTimeout(scrollers, 100); });
  for (const e of document.querySelectorAll("main pre, main div.table")) sizes.observe(e);
}
// A web font changes the width of the code, so the check runs again when
// the fonts are in.
document.fonts?.ready.then(scrollers);
