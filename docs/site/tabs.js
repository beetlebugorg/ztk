// SPDX-License-Identifier: BSD-2-Clause
// The tab groups of a page (`<!-- tabs -->` in the Markdown,
// docs/site/fm/ztk.tcl). A group works with no script: each tab is a
// radio input. This file selects the tab of the same name in each other
// group, and keeps the name in localStorage for the next page.
const key = "ztk-docs-tab";
const inputs = [...document.querySelectorAll(".tabs > input[data-tab]")];

function select(name, from) {
  for (const input of inputs) {
    if (input !== from && input.dataset.tab === name) input.checked = true;
  }
}

for (const input of inputs) {
  input.addEventListener("change", () => {
    // The page keeps its scroll position: the height of a group above
    // the reader can change with its tab.
    const top = input.parentElement.getBoundingClientRect().top;
    select(input.dataset.tab, input);
    window.scrollBy(0, input.parentElement.getBoundingClientRect().top - top);
    try { localStorage.setItem(key, input.dataset.tab); } catch { /* A private window has no storage. */ }
  });
}

try {
  const saved = localStorage.getItem(key);
  if (saved) select(saved, null);
} catch { /* A private window has no storage. */ }
