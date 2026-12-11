// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// The language of a page with tab groups (`<!-- tabs -->` in the
// Markdown, and the language switch of the reference: z::tabs and
// z::langs of docs/site/fm/ztk.tcl). A group works with no script: each
// tab is a radio input with its label, and the first one is checked.
//
// With the script, each group is a tab list of ARIA (ztk#2309): a
// `role="tablist"` with the name "Code examples in Tcl, C, ...", a
// button `role="tab"` for each language, and a `role="tabpanel"` for each
// panel. The radios and their labels are hidden; the radio of the
// selected tab stays checked, so the CSS shows its panel. Only the
// selected tab is in the tab order. Left and Right move to the next tab,
// Home and End to the first and the last, and Tab goes into the panel.
//
// The language is the same in the whole page: a tab of a group, or the
// menu Language in the top bar next to the theme button, opens the tab of
// that language in each group. A group with no tab of that language shows
// its first tab. The language stays in localStorage for the next page.
// A new key: the old key "ztk-docs-tab" kept the last tab of any group.
//
// The menu is on each page with code, with the same languages in the same
// order, so a reader finds it in one place. When a group has no tab of the
// language, or the page has code only in Tcl, a note says so: the switch
// never shows Tcl in the place of another language with no word.
const key = "ztk-docs-lang";
const order = ["Tcl", "C", "Zig", "Go", "Rust"];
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

// The tab list of a group: a button for each radio. The id of a radio is
// unique in the page (z::tabs and z::langs), so the ids of the tab and
// the panel follow from it.
function aria(g, pick) {
  const inputs = tabsOf(g);
  const bar = document.createElement("div");
  bar.className = "tablist";
  bar.setAttribute("role", "tablist");
  bar.setAttribute("aria-label", `Code examples in ${list(inputs.map((i) => i.dataset.tab))}`);
  const buttons = inputs.map((input) => {
    const label = input.nextElementSibling;
    const panel = label?.nextElementSibling;
    const b = document.createElement("button");
    b.type = "button";
    b.setAttribute("role", "tab");
    b.id = `${input.id}-tab`;
    b.textContent = input.dataset.tab;
    b.dataset.tab = input.dataset.tab;
    input.hidden = true;
    if (label?.tagName === "LABEL") label.hidden = true;
    if (panel?.classList.contains("tab")) {
      panel.id ||= `${input.id}-panel`;
      panel.setAttribute("role", "tabpanel");
      panel.setAttribute("aria-labelledby", b.id);
      panel.tabIndex = 0;
      b.setAttribute("aria-controls", panel.id);
    }
    b.addEventListener("click", () => pick(b.dataset.tab, b));
    return b;
  });
  bar.addEventListener("keydown", (e) => {
    const at = buttons.indexOf(document.activeElement);
    if (at < 0) return;
    const to = { ArrowLeft: at - 1, ArrowRight: at + 1, Home: 0, End: buttons.length - 1 }[e.key];
    if (to === undefined) return;
    e.preventDefault();
    const b = buttons[(to + buttons.length) % buttons.length];
    b.focus();
    pick(b.dataset.tab, b);
  });
  bar.append(...buttons);
  g.prepend(bar);
}

function choose(name) {
  for (const g of groups) {
    const tabs = tabsOf(g);
    const tab = tabs.find((i) => i.dataset.tab === name);
    (tab ?? tabs[0]).checked = true;
    const on = (tab ?? tabs[0]).dataset.tab;
    for (const b of g.querySelectorAll(":scope > .tablist > [role=tab]")) {
      b.setAttribute("aria-selected", String(b.dataset.tab === on));
      b.tabIndex = b.dataset.tab === on ? 0 : -1;
    }
    note(g, tab ? "" : `No ${name} version of this example yet: it is in ${tabs[0].dataset.tab}.`);
  }
  document.documentElement.dataset.lang = document.body.dataset.lang = name;
  // A page with code and no tab group has its code only in Tcl.
  const main = document.querySelector("article, main");
  if (main && !groups.length) note(main, name === "Tcl" ? "" : `The code of this page is in Tcl only.`);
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

  // A choice of a language from the menu or from a tab. The page keeps
  // its scroll position: a group above the reader can change its height
  // with the language. A choice from a tab keeps that tab in its place.
  const pick = (name, from) => {
    const anchor = from ?? groups.find((g) => g.getBoundingClientRect().bottom > 0) ?? groups[0];
    const top = anchor?.getBoundingClientRect().top ?? 0;
    menu.value = name;
    choose(name);
    if (anchor) window.scrollBy(0, anchor.getBoundingClientRect().top - top);
    try { localStorage.setItem(key, name); } catch { /* A private window has no storage. */ }
  };
  menu.addEventListener("change", () => pick(menu.value));
  for (const g of groups) aria(g, pick);
  // A page shown again from the cache of the browser keeps the language of
  // the other pages.
  window.addEventListener("pageshow", () => {
    let s = null;
    try { s = localStorage.getItem(key); } catch { /* none */ }
    if (s && langs.includes(s) && s !== menu.value) { menu.value = s; choose(s); }
  });
  choose(start);
}
