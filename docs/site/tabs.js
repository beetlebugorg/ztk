// SPDX-License-Identifier: BSD-2-Clause
// The language of a page with tab groups (`<!-- tabs -->` in the
// Markdown, and the language switch of the reference: z::tabs and
// z::langs of docs/site/fm/ztk.tcl). A group works with no script: each
// tab is a radio input with its bar of tabs.
//
// With the script, the page has one switch: a menu Language in the top
// bar, next to the theme button. The menu opens the tab of its language
// in each group of the page and hides the bars of tabs, so the whole page
// is in one language. A group with no tab of that language shows its
// first tab. The menu keeps the language in localStorage for the next
// page.
// A new key: the old key "ztk-docs-tab" kept the last tab of any group.
const key = "ztk-docs-lang";
const order = ["Tcl", "C", "Zig", "Go", "Rust", "JavaScript"];
const groups = [...document.querySelectorAll(".tabs")];
const tabsOf = (g) => [...g.querySelectorAll(":scope > input[data-tab]")];

// The languages of the page, in the order of the menu, then the other
// names of tabs in the order of the page.
const names = [...new Set(groups.flatMap((g) => tabsOf(g).map((i) => i.dataset.tab)))];
const langs = [...order.filter((n) => names.includes(n)), ...names.filter((n) => !order.includes(n))];

function choose(name) {
  for (const g of groups) {
    const tabs = tabsOf(g);
    (tabs.find((i) => i.dataset.tab === name) ?? tabs[0]).checked = true;
  }
  document.documentElement.dataset.lang = name;
}

if (langs.length > 1) {
  let saved = null;
  try { saved = localStorage.getItem(key); } catch { /* A private window has no storage. */ }
  const start = langs.includes(saved) ? saved : langs.includes("Tcl") ? "Tcl" : langs[0];

  const label = document.createElement("label");
  label.className = "lang-switch";
  const menu = document.createElement("select");
  menu.setAttribute("aria-label", "Language");
  for (const n of langs) menu.append(new Option(n, n, false, n === start));
  label.append(menu);
  const end = document.querySelector(".bb-end");
  if (end) end.insertBefore(label, end.querySelector(".bb-theme"));
  else (groups[0].closest("article, main") ?? document.body).prepend(label);

  menu.addEventListener("change", () => {
    // The page keeps its scroll position: a group above the reader can
    // change its height with the language.
    const anchor = groups.find((g) => g.getBoundingClientRect().bottom > 0) ?? groups[0];
    const top = anchor.getBoundingClientRect().top;
    choose(menu.value);
    window.scrollBy(0, anchor.getBoundingClientRect().top - top);
    try { localStorage.setItem(key, menu.value); } catch { /* A private window has no storage. */ }
  });
  document.documentElement.classList.add("one-lang");
  choose(start);
}
