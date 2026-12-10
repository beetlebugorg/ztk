// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// The human language of the live examples of the widget pages. Each
// live window there shows the labels, buttons, titles, and text of its
// code in the language of the reader: the code of the example gets the
// strings of the catalog docs/site/i18n/LANG.json (an object from the
// English string to its translation), so the code in the editor and the
// window agree. The examples of the other pages stay in English.
//
// The language is the one the reader chose in the menu "Example
// language" of the toolbar of a live example (kept in localStorage), or
// else the first language of the browser (navigator.languages) with a
// catalog, or else English. A change in the menu puts each example of
// the page back in the new language. ?speech=LANG picks a language for
// a test.
//
// A string of the code is a Tcl word: a quoted word with no command in
// it, a braced word, or a bare word, in any place, a list or the body
// of a command too. A word whose text is a key of the catalog gets its
// translation, at each place, so a value that the code compares or
// looks up stays the same everywhere. A key of the catalog can hold a
// variable ("Hello, $name!"), and its translation keeps it. A comment
// stays in English.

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

// True on a widget page of the site: the pages with the menu.
export const scoped = typeof location === "object" && /\/widgets\//.test(location.pathname);

function choose() {
  if (!scoped) return "en";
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

// The catalog of a language, or null for English or a catalog that does
// not load.
const loaded = new Map();
export function load(code) {
  if (code === "en" || !languages[code]) return Promise.resolve(null);
  if (!loaded.has(code)) {
    loaded.set(code, fetch(new URL(`i18n/${code}.json`, import.meta.url)).then((r) => (r.ok ? r.json() : null)).catch(() => null));
  }
  return loaded.get(code);
}

export let lang = choose();
export const catalog = load(lang);

// A new language from a menu: kept for the next pages, and an event
// "ztk-speech" on window with the code and the catalog, for each example
// and each menu of the page.
export async function chooseLanguage(code) {
  if (!languages[code]) return;
  lang = code;
  try { localStorage.setItem(key, code); } catch { /* A private window has no storage. */ }
  const words = await load(code);
  window.dispatchEvent(new CustomEvent("ztk-speech", { detail: { code, words } }));
}

// The Tcl words of the code, in order: { start, end, text, form }, with
// form "quoted", "braced", or "bare". A braced word with no brace and no
// line break in it comes first, then the words inside it. A comment, a
// quoted word with a command in it, and a word with a variable or a
// command in it are not words of text, and the scan skips them, but the
// variables of a quoted word stay in its text.
export function tokens(code) {
  const out = [];
  const n = code.length;
  let i = 0;
  let line = true;
  while (i < n) {
    const c = code[i];
    if (c === "\n") { line = true; i++; continue; }
    if (c === " " || c === "\t" || c === "\r") { i++; continue; }
    if (c === "#" && line) {
      while (i < n && code[i] !== "\n") i++;
      continue;
    }
    line = c === ";";
    if (c === "\\") { i += 2; continue; }
    if (c === "[" || c === "]" || c === "}" || c === ";") { i++; continue; }
    if (c === '"') {
      let j = i + 1;
      let cmd = false;
      while (j < n && code[j] !== '"') {
        if (code[j] === "\\") j++;
        else if (code[j] === "[") cmd = true;
        j++;
      }
      if (!cmd) out.push({ start: i, end: j + 1, text: code.slice(i + 1, j), form: "quoted" });
      i = j + 1;
      continue;
    }
    if (c === "{") {
      let depth = 0;
      let j = i;
      for (; j < n; j++) {
        if (code[j] === "\\") { j++; continue; }
        if (code[j] === "{") depth++;
        else if (code[j] === "}" && --depth === 0) break;
      }
      const text = code.slice(i + 1, j);
      if (!/[{}\n]/.test(text)) out.push({ start: i, end: j + 1, text, form: "braced" });
      // A braced word can be a list or a script: its words come next.
      i++;
      line = /\n/.test(text);
      continue;
    }
    let j = i;
    while (j < n && !/[\s;\]{}"]/.test(code[j])) {
      if (code[j] === "\\") j++;
      j++;
    }
    const text = code.slice(i, j);
    if (!/[$[]/.test(text)) out.push({ start: i, end: j, text, form: "bare" });
    i = j;
  }
  return out;
}

// A Tcl word for a string in the form of the word it replaces.
const word = (s, form) => {
  if (form === "bare" && /^[^\s"{}[\]$\\;]+$/.test(s)) return s;
  if (form !== "quoted" && /^[^{}\\]*$/.test(s)) return `{${s}}`;
  return `"${s.replace(/["\\[\]]/g, (c) => "\\" + c)}"`;
};

// The code of an example with the strings of the catalog.
export function localize(code, words) {
  if (!words) return code;
  let out = "";
  let at = 0;
  for (const t of tokens(code)) {
    if (t.start < at) continue;
    const s = t.text;
    const v = s[0] !== "_" && Object.hasOwn(words, s) ? words[s] : null;
    if (typeof v !== "string" || !v) continue;
    out += code.slice(at, t.start) + word(v, t.form);
    at = t.end;
  }
  return out + code.slice(at);
}

// True for the text of a word that a reader sees as words of a language:
// two letters in a row once the escapes, the variables, and the
// commands are out, and not an identifier of code (a lowercase name, a
// path, an option, a color, an event, a number with a unit).
export function prose(text) {
  const s = text
    .replace(/\\x1b\\\[[0-9;]*[A-Za-z]/g, "")
    .replace(/\\(?:x[0-9a-fA-F]{1,2}|u[0-9a-fA-F]{4}|.)/g, " ")
    .replace(/\$(?:\w|::)+(\([^)]*\))?/g, " ")
    .replace(/\[[^\]]*\]/g, " ")
    .trim();
  if (!/\p{L}{2}/u.test(s)) return false;
  if (/^[a-z][\w.:-]*$/.test(s)) return false;
  if (/^(?:[-.#%<@*]|::|var\()/.test(s)) return false;
  if (/^\d\S*$/.test(s)) return false;
  return true;
}
