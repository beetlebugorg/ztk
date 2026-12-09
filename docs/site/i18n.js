// SPDX-License-Identifier: BSD-2-Clause
// The human language of the live examples. Each live window shows the
// labels, buttons, and titles of its code in the language of the
// reader: the code of the example gets the strings of the catalog
// docs/site/i18n/LANG.json (an object from the English string to its
// translation), so the code in the editor and the window agree.
//
// The language is the one the reader chose in the menu of the top bar
// (kept in localStorage), or else the first language of the browser
// (navigator.languages) with a catalog, or else English. A change in
// the menu loads the page again, so each example starts in the new
// language. ?speech=LANG picks a language for a test.
//
// The strings of the code are the values of the options -text, -label,
// -title, -message, -detail, -placeholder, and -tooltip, the title of
// `wm title`, and the value of `set`: a word, a braced word, or a
// quoted word with no command in it. A key of the catalog can hold a
// variable ("Hello, $name!"), and its translation keeps it. A string
// with no translation stays in English.

// The catalogs of i18n/, by the code of navigator.language, with the
// name of each language in itself.
export const languages = {
  en: "English",
  ar: "العربية",
  de: "Deutsch",
  es: "Español",
  fa: "فارسی",
  fr: "Français",
  he: "עברית",
  hi: "हिन्दी",
  id: "Bahasa Indonesia",
  it: "Italiano",
  ja: "日本語",
  ko: "한국어",
  pl: "Polski",
  pt: "Português",
  ru: "Русский",
  th: "ไทย",
  tr: "Türkçe",
  uk: "Українська",
  vi: "Tiếng Việt",
  "zh-Hans": "简体中文",
  "zh-Hant": "繁體中文",
};

const key = "ztk-docs-speech";

// The catalog of a code of BCP 47, as navigator.language gives it: the
// code itself, Chinese by its script or region, or the language alone.
export function catalogOf(code) {
  if (!code) return null;
  if (languages[code]) return code;
  const [base, ...rest] = code.split("-");
  if (base.toLowerCase() === "zh") {
    const traditional = rest.some((p) => /^(hant|tw|hk|mo)$/i.test(p));
    return traditional ? "zh-Hant" : "zh-Hans";
  }
  return languages[base.toLowerCase()] ? base.toLowerCase() : null;
}

function choose() {
  if (typeof location !== "object") return "en";
  const asked = new URLSearchParams(location.search).get("speech");
  if (asked && catalogOf(asked)) return catalogOf(asked);
  let saved = null;
  try { saved = localStorage.getItem(key); } catch { /* A private window has no storage. */ }
  if (saved && languages[saved]) return saved;
  for (const code of navigator.languages ?? [navigator.language]) {
    const c = catalogOf(code);
    if (c) return c;
  }
  return "en";
}

export const lang = choose();

// The catalog of the language, or null for English or a catalog that
// does not load.
export const catalog = lang === "en"
  ? Promise.resolve(null)
  : fetch(new URL(`i18n/${lang}.json`, import.meta.url)).then((r) => (r.ok ? r.json() : null)).catch(() => null);

// A Tcl word for a string: a bare word when it can be one, else a braced
// word, else a quoted word.
const word = (s, quoted) => {
  if (!quoted && /^[^\s"{}[\]$\\;]+$/.test(s)) return s;
  if (!quoted && /^[^{}\\]*$/.test(s)) return `{${s}}`;
  return `"${s.replace(/["\\[\]]/g, (c) => "\\" + c)}"`;
};

const strings = /(-(?:text|label|title|message|detail|placeholder|tooltip)\s+|\bwm\s+title\s+\S+\s+|\bset\s+[\w:]+\s+)(?:"([^"\\[]*)"|\{([^{}]*)\}|([^\s"{}[$\\;]+))/g;

// The code of an example with the strings of the catalog.
export function localize(code, words) {
  if (!words) return code;
  return code.replace(strings, (all, head, q, b, w) => {
    const s = q ?? b ?? w;
    const t = Object.hasOwn(words, s) && s[0] !== "_" ? words[s] : null;
    if (typeof t !== "string" || !t) return all;
    return head + word(t, q !== undefined);
  });
}

// The menu of the top bar, next to the theme button.
function menu() {
  const end = document.querySelector(".bb-end");
  if (!end || end.querySelector(".speech-switch")) return;
  const label = document.createElement("label");
  label.className = "lang-switch speech-switch";
  label.title = "The language of the examples";
  const sel = document.createElement("select");
  sel.setAttribute("aria-label", "The language of the examples");
  for (const [code, name] of Object.entries(languages)) sel.append(new Option(name, code, false, code === lang));
  label.append(sel);
  end.insertBefore(label, end.querySelector(".bb-theme"));
  sel.addEventListener("change", () => {
    try { localStorage.setItem(key, sel.value); } catch { /* A private window has no storage. */ }
    const u = new URL(location.href);
    u.searchParams.delete("speech");
    // A change of the hash alone loads no page.
    if (u.href === location.href) location.reload();
    else location.replace(u.href);
  });
}

if (typeof document === "object") {
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", menu);
  else menu();
}
