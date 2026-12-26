// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// The live snippets of the docs pages (docs/dev/interactive-docs.md).
// docs/site/fm/ztk.tcl writes a <figure class="live-demo"> for each
// marked `tcl` block: the code in a pre, and the screenshot of the
// widget. This file makes the code an editor at once, with a text area
// over a highlighted copy of the code. It loads the web build
// (play/ztk.js and play/ztk.wasm) only when a snippet comes near the
// viewport, compiles the module one time for the page, and gives each
// snippet its own instance. The screenshot stays until the first frame,
// and it stays when a step fails.
//
// The window runs the code again 300 ms after the last key. The page
// reads the global variables after each run. A variable that has the
// same first value in the old code and in the new code gets the value
// of the old window, so a check button keeps its state. An error shows
// under the code, and the last good window stays.
//
// X-ray draws the box of each widget over the window, in the color of
// its geometry manager, and the cells of each grid. Inspect shows the
// path, the class, and the manager of the widget under the pointer. A
// click keeps it and opens a panel with tabs: the options with the
// source of each value, the bindings, the geometry chain, the scripts
// and procs behind the widget, its trace records (ztk::debug), and the
// probes and breakpoints of its procs (ztcl::probe). A
// change of an option in the table configures the widget and writes the
// option into the line of the code that set it, or else the line that
// makes the widget. X-ray and the boxes of Inspect read the widgets with
// winfo, so they work for each snippet with no hook in ztk. The console
// under the window runs Tcl commands in the window and shows the output
// of puts.
//
// The page draws the frames itself (the option loop: false of start()),
// and only while the snippet is on the screen. It measures the CPU time
// of each frame for the line under the window.

import { catalog, chooseLanguage, lang, languages, localize, scoped } from "./i18n.js";

// The order in which the controls of the bar of a live example go into
// the menu More when the bar is too narrow: the first goes first. A
// control with no name here goes before each of them. The language of
// the example goes last, as a reader of a widget page looks for it.
const DROP = ["console", "inspect", "xray", "renderer", "theme", "wide", "narrow", "reset", "share", "speech"];

const base = new URL("../play/", import.meta.url);
// The strings of the examples in the language of the reader (i18n.js):
// null for English and on a page other than a widget page.
const words = await catalog;
const params = new URLSearchParams(location.search);
const W = 360, H = 240;
// A count that makes the ids of the panels of the inspector unique.
let inspectSeq = 0;
let lib = null;
// The landing page has its own live cards, so the compiled module is
// on globalThis, for one compile on each page.
const load = () => lib ??= (globalThis.ztkDocsModule ??= import(new URL("ztk.js", base).href)
  .then(async (m) => ({ m, module: await m.compileModule(new URL("ztk.wasm", base)) })));

// The highlighter. It marks comments, strings, variables, numbers,
// options, and the first word of each command, with the token classes
// of site.css.
const esc = (s) => s.replace(/[&<>]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;" })[c]);
const span = (cls, s) => `<span class="${cls}">${esc(s)}</span>`;
export function highlight(src) {
  let out = "", i = 0, start = true;
  const n = src.length;
  const wordStart = () => i === 0 || /[\s{[;]/.test(src[i - 1]);
  while (i < n) {
    const ch = src[i];
    if (start && ch === "#") {
      let j = src.indexOf("\n", i);
      if (j < 0) j = n;
      out += span("c", src.slice(i, j)); i = j; continue;
    }
    if (ch === "\n" || ch === ";" || ch === "[" || ch === "{") { out += esc(ch); i++; start = true; continue; }
    if (ch === " " || ch === "\t") { out += ch; i++; continue; }
    if (ch === '"') {
      let j = i + 1;
      while (j < n && src[j] !== '"') j += src[j] === "\\" ? 2 : 1;
      out += span("s", src.slice(i, j + 1)); i = j + 1; start = false; continue;
    }
    if (ch === "$") {
      const m = /^\$(\{[^}]*\}|[\w:]+(\([^)\s]*\))?)/.exec(src.slice(i));
      if (m) { out += span("v", m[0]); i += m[0].length; start = false; continue; }
    }
    if (wordStart()) {
      const m = /^[^\s;{}[\]"$]+/.exec(src.slice(i));
      if (m) {
        const w = m[0];
        const cls = start ? "k" : /^-[a-z]/.test(w) ? "o" : /^-?\d+(\.\d+)?$/.test(w) ? "n" : null;
        out += cls ? span(cls, w) : esc(w);
        i += w.length; start = false; continue;
      }
    }
    if (ch === "\\" && i + 1 < n) { out += esc(src.slice(i, i + 2)); i += 2; continue; }
    out += esc(ch); i++; start = false;
  }
  return out;
}

// A Tcl word for any text: each special character gets a backslash.
const quote = (s) => s === "" ? "{}" : s.replace(/[\\$[\]{}"; \t]/g, (c) => "\\" + c).replace(/\n/g, "\\n");
const SKIP = new Set(["env", "argv", "argc", "argv0", "auto_path", "errorInfo", "errorCode"]);
// The global variables of a window: name -> ["s" or "a", value].
function globals(h) {
  const out = new Map();
  const r = h.eval("info globals");
  if (!r.ok) return out;
  for (const v of r.result.split(/\s+/)) {
    if (!/^[\w:]+$/.test(v) || v.startsWith("tcl") || SKIP.has(v)) continue;
    const a = h.eval(`array exists ::${v}`);
    const kind = a.ok && a.result === "1" ? "a" : "s";
    const g = h.eval(kind === "a" ? `array get ::${v}` : `set ::${v}`);
    if (g.ok) out.set(v, [kind, g.result]);
  }
  return out;
}

// A Tcl list as an array of strings.
export function tclList(s) {
  const out = [];
  const n = s.length;
  const unesc = (c) => (c === "n" ? "\n" : c === "t" ? "\t" : c);
  let i = 0;
  for (;;) {
    while (i < n && /\s/.test(s[i])) i++;
    if (i >= n) return out;
    let w = "";
    if (s[i] === "{") {
      let d = 1, j = i + 1;
      while (j < n && d) {
        if (s[j] === "\\") j++;
        else if (s[j] === "{") d++;
        else if (s[j] === "}") d--;
        j++;
      }
      w = s.slice(i + 1, j - 1);
      i = j;
    } else if (s[i] === '"') {
      i++;
      while (i < n && s[i] !== '"') w += s[i] === "\\" ? unesc(s[++i] ?? "") + (i++, "") : s[i++];
      i++;
    } else {
      while (i < n && !/\s/.test(s[i])) w += s[i] === "\\" ? unesc(s[++i] ?? "") + (i++, "") : s[i++];
    }
    out.push(w);
  }
}

// The widgets of the window, with their boxes in logical pixels from the
// corner of the window, and the cells of each grid.
const WALK = `proc ::ztk_docs_walk {} {
  set x0 [winfo rootx .]; set y0 [winfo rooty .]
  set out {}; set todo [winfo children .]
  while {[llength $todo]} {
    set w [lindex $todo 0]; set todo [lrange $todo 1 end]
    if {[winfo toplevel $w] ne "." || ![winfo ismapped $w]} continue
    set x [expr {[winfo rootx $w] - $x0}]; set y [expr {[winfo rooty $w] - $y0}]
    set m [winfo manager $w]
    lappend out [list w $w [winfo class $w] [expr {$m eq "" ? "-" : $m}] $x $y [winfo width $w] [winfo height $w]]
    if {[llength [grid slaves $w]]} {
      lassign [grid size $w] nc nr
      for {set c 0} {$c < $nc} {incr c} {
        for {set r 0} {$r < $nr} {incr r} {
          lassign [grid bbox $w $c $r] cx cy cw ch
          lappend out [list g $w $c $r [expr {$x + $cx}] [expr {$y + $cy}] $cw $ch]
        }
      }
    }
    set todo [concat [winfo children $w] $todo]
  }
  return $out
}`;
// The themes of ztk for the menu of a live window: the value of
// `ztk::style theme` and the label. docs/site/fm/ztk.tcl has the same list.
const THEMES = [["ember", "Ember"], ["modern", "Modern"], ["classic", "Classic Tk"], ["pixel", "Pixel"], ["mono", "Mono"], ["phosphor", "Phosphor"], ["blueprint", "Blueprint"]];
// The trace of Inspect: each kind except the frames and the dirty
// widgets, so a snippet that animates fills no ring.
const TRACE_ON = "ztk::debug trace start -kinds {event binding command option geometry focus grab} -size 2000";
const COLORS = { pack: "var(--accent)", grid: "var(--tok-str)", place: "var(--tok-var)", panedwindow: "var(--tok-num)" };

// The pairs of a dict as a list of [key, value].
const pairs = (l) => { const out = []; for (let i = 0; i + 1 < l.length; i += 2) out.push([l[i], l[i + 1]]); return out; };
// A block of code in the panel.
const codeBlock = (text) => { const pre = document.createElement("pre"); pre.className = "ld-icode"; pre.textContent = text; return pre; };

// A Tcl word for a value in the code: bare when it is plain, else in braces.
const word = (v) => (/^[\w.#+:%@,-]+$/.test(v) ? v : /^[^{}\\]*$/.test(v) ? `{${v}}` : quote(v));

const b64 = (s) => btoa(String.fromCharCode(...new TextEncoder().encode(s))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
// The least width of the code beside the window of a demo, in CSS pixels.
const CODE_MIN = 320;
const NAMES = { webgpu: "WebGPU", webgl2: "WebGL 2", cpu: "CPU" };

class Demo {
  constructor(fig) {
    // The size of the window in logical pixels: data-size of a wide
    // snippet, or 360 by 240.
    [this.W, this.H] = (fig.dataset.size || `${W}x${H}`).split("x").map(Number);
    // The bounds of the size: data-resize sets them (resizer), and a
    // window with no resize only grows to its content (fit).
    this.rmin = [1, 1];
    this.rmax = [4096, 4096];
    this.fig = fig;
    // The replay player (assets/replay.js) drives the snippet through this.
    fig.ztkDemo = this;
    this.name = fig.dataset.name || fig.id;
    // The code of the page ends with a newline that its <pre> does not
    // show. The editor drops it, so its copy has the same lines and the
    // box keeps its height when the editor replaces the <pre>.
    this.english = fig.querySelector(".ld-code code").textContent.replace(/\n$/, "");
    this.original = localize(this.english, words);
    this.h = null;
    // The probes of the Probe tab by "proc line kind", the breakpoints
    // by probe id, and the record of the breakpoint that stopped the
    // frames.
    this.probes = new Map();
    this.breaks = new Map();
    this.stopped = null;
    this.first = null;
    this.visible = false;
    this.times = [];
    const renderer = params.get("renderer");
    this.renderer = ["auto", "webgpu", "webgl2", "cpu"].includes(renderer) ? renderer : "auto";
    this.editor();
    this.toolbar();
    if (fig.dataset.resize) this.resizer();
  }

  // A window with data-resize="MINxMIN-MAXxMAX" gets a grip in its
  // corner and the buttons Narrow and Wide. A drag of the grip, by mouse,
  // pen, or touch, or an arrow key on the focused grip, gives the canvas
  // and the toplevel of Tk a new logical size between the two sizes. On
  // a narrow page the grip changes only the width.
  resizer() {
    const [lo, hi] = this.fig.dataset.resize.split("-").map((x) => x.split("x").map(Number));
    this.rmin = lo;
    this.rmax = hi;
    const win = this.fig.querySelector(".ld-win");
    if (!win) return;
    this.fig.classList.add("resizable");
    const grip = document.createElement("span");
    grip.className = "ld-grip";
    grip.tabIndex = 0;
    grip.setAttribute("role", "slider");
    grip.setAttribute("aria-label", "The size of the window: drag the grip, or press the arrow keys");
    grip.setAttribute("aria-valuemin", String(lo[0]));
    grip.setAttribute("aria-valuemax", String(hi[0]));
    win.appendChild(grip);
    this.grip = grip;
    const narrowPage = () => matchMedia("(max-width: 640px)").matches;
    let start = null;
    grip.addEventListener("pointerdown", (e) => {
      e.preventDefault();
      try { grip.setPointerCapture(e.pointerId); } catch { /* a synthetic event of a test */ }
      start = { x: e.clientX, y: e.clientY, w: this.W, h: this.H, k: this.scaleK() };
      grip.classList.add("active");
    });
    grip.addEventListener("pointermove", (e) => {
      if (!start) return;
      const w = start.w + (e.clientX - start.x) / start.k;
      const h = narrowPage() ? start.h : start.h + (e.clientY - start.y) / start.k;
      this.sizeTo(w, h);
    });
    const end = () => { start = null; grip.classList.remove("active"); };
    grip.addEventListener("pointerup", end);
    grip.addEventListener("pointercancel", end);
    grip.addEventListener("keydown", (e) => {
      const step = e.shiftKey ? 40 : 10;
      const d = { ArrowLeft: [-step, 0], ArrowRight: [step, 0], ArrowUp: [0, -step], ArrowDown: [0, step] }[e.key];
      if (!d) return;
      e.preventDefault();
      this.sizeTo(this.W + d[0], narrowPage() ? this.H : this.H + d[1]);
    });
    const bar = this.fig.querySelector(".ld-bar");
    const button = (act, text, title, f) => {
      let b = bar.querySelector(`[data-act="${act}"]`);
      if (!b) {
        b = document.createElement("button");
        b.type = "button";
        b.dataset.act = act;
        b.textContent = text;
        b.title = title;
        bar.insertBefore(b, bar.children[1] || null);
      }
      b.addEventListener("click", f);
      return b;
    };
    button("wide", "Wide", `Make the window ${hi[0]} pixels wide`, () => this.sizeTo(hi[0], this.H));
    button("narrow", "Narrow", `Make the window ${lo[0]} pixels wide`, () => this.sizeTo(lo[0], this.H));
    this.showSize();
  }

  // The window grows to the size that its content requests, as a desktop
  // window of ztk does (wm minsize): a script with more widgets than the
  // size of data-size shows them all. A game keeps the size of data-size:
  // its frame has the shape of its poster, with no window (.ld-win) around
  // it to grow.
  fit() {
    if (!this.fig.querySelector(".ld-win")) return;
    const r = this.h.eval("list [winfo reqwidth .] [winfo reqheight .]");
    if (!r.ok) return;
    const [w, h] = r.result.split(" ").map(Number);
    if (!(w > 0 && h > 0)) return;
    this.req = [w, h];
    if (w > this.W || h > this.H) this.sizeTo(Math.min(Math.max(w, this.W), Math.max(this.W, this.room())), Math.max(h, this.H));
  }

  // CSS pixels for one logical pixel of the window.
  scaleK() {
    const r = this.fig.querySelector(".ld-frame").getBoundingClientRect();
    return r.width > 0 ? r.width / this.W : 1;
  }

  // The window, the frame, and the canvas get the size w by h in logical
  // pixels, in the bounds of data-resize and of the page, and the Tk
  // toplevel gets the same size.
  sizeTo(w, h) {
    const room = this.room();
    const maxW = Math.max(this.rmin[0], Math.min(this.rmax[0], room > 0 ? room : this.rmax[0]));
    // The least size is the larger of data-resize and the request of the
    // content (fit), so the resize never cuts the widgets off.
    // The room of the page bounds it too: a text widget asks for 80
    // characters, and a window that wide leaves the code no room.
    const least = [Math.max(this.rmin[0], Math.min(this.req?.[0] ?? 0, room > 0 ? room : Infinity)), Math.max(this.rmin[1], this.req?.[1] ?? 0)];
    w = Math.round(Math.min(Math.max(w, least[0]), Math.max(maxW, least[0])));
    h = Math.round(Math.min(Math.max(h, least[1]), Math.max(this.rmax[1], least[1])));
    if (w === this.W && h === this.H) return;
    this.W = w;
    this.H = h;
    this.showSize();
    if (this.h) {
      // A draw sets the CSS size of the canvas from its old scale, so the
      // size of the frame comes after the draw. The size watch of
      // web/ztk.js then takes the new scale for the next draws.
      this.h.resize(w, h);
      this.h.frame(performance.now());
      const canvas = this.h.canvas;
      const r = this.fig.querySelector(".ld-frame").getBoundingClientRect();
      canvas.style.width = r.width + "px";
      canvas.style.height = (r.width * h) / w + "px";
      this.overlay?.();
    }
  }

  // The menu More of the bar: the controls that do not fit in its one
  // row go into it, so the bar never wraps and no control is cut off.
  // They go in the order of DROP: the tools first, the language of the
  // example last, as a reader looks for it. After that, each control in
  // the menu goes back to the bar if it fits there, the most important
  // first, so no room is left empty. The menu keeps the order of the bar.
  // Each change of the width of the bar fits it again, with each control
  // back in its place first.
  overflow(bar) {
    const items = [...bar.children].filter((e) => !e.classList.contains("ld-tag"));
    const more = document.createElement("button");
    more.type = "button";
    more.className = "ld-more-btn";
    more.textContent = "More";
    more.title = "The controls that do not fit in the bar";
    more.setAttribute("aria-haspopup", "true");
    more.setAttribute("aria-expanded", "false");
    more.hidden = true;
    bar.appendChild(more);
    const menu = document.createElement("div");
    menu.className = "ld-menu";
    menu.hidden = true;
    menu.setAttribute("role", "group");
    menu.setAttribute("aria-label", "More controls");
    bar.after(menu);
    const open = (on) => {
      menu.hidden = !on;
      more.setAttribute("aria-expanded", String(on));
    };
    more.addEventListener("click", () => open(menu.hidden));
    menu.addEventListener("click", (e) => { if (e.target.closest("button")) open(false); });
    menu.addEventListener("keydown", (e) => { if (e.key === "Escape") { open(false); more.focus(); } });
    document.addEventListener("pointerdown", (e) => { if (!menu.hidden && !menu.contains(e.target) && e.target !== more) open(false); });
    const fits = () => bar.scrollWidth <= bar.clientWidth;
    const rank = (el) => DROP.indexOf(el.dataset.act);
    const byDrop = [...items].sort((a, b) => rank(a) - rank(b));
    const fit = () => {
      for (const el of items) bar.insertBefore(el, more);
      more.hidden = true;
      if (fits()) {
        open(false);
        return;
      }
      more.hidden = false;
      const out = new Set();
      for (const el of byDrop) {
        if (fits()) break;
        out.add(el);
        menu.append(el);
      }
      // Put back what fits, the most important first, each in its place.
      for (const el of [...byDrop].reverse()) {
        if (!out.has(el)) continue;
        const next = items.slice(items.indexOf(el) + 1).find((e) => !out.has(e));
        bar.insertBefore(el, next ?? more);
        if (fits()) out.delete(el);
        else menu.append(el);
      }
      menu.replaceChildren(...items.filter((e) => out.has(e)));
      if (out.size === 0) {
        more.hidden = true;
        open(false);
      }
    };
    if (typeof ResizeObserver !== "undefined") new ResizeObserver(() => fit()).observe(bar);
    fit();
  }

  // The width that the window can take in logical pixels. With the code
  // beside the window, the column of the window is as wide as the
  // window (auto), so its width can not bound the window: the code keeps
  // CODE_MIN pixels, and the window gets the rest of the demo. Else the
  // window has the width of the demo (ztk#1883).
  room() {
    const view = this.fig.querySelector(".ld-view");
    const code = this.fig.querySelector(".ld-code, .ld-src");
    const pad = 34;
    if (code && view && code.offsetTop === view.offsetTop && code !== view) {
      return this.fig.clientWidth - CODE_MIN - pad;
    }
    return (view ? view.clientWidth : this.fig.clientWidth) - pad;
  }

  showSize() {
    const win = this.fig.querySelector(".ld-win");
    win.style.width = `${this.W + 2}px`;
    this.fig.querySelector(".ld-frame").style.aspectRatio = `${this.W} / ${this.H}`;
    if (!this.grip) return;
    this.grip.setAttribute("aria-valuenow", String(this.W));
    this.grip.setAttribute("aria-valuetext", `${this.W} by ${this.H} pixels`);
    this.grip.title = `${this.W} × ${this.H}`;
  }

  editor() {
    const box = this.fig.querySelector(".ld-code");
    const hl = document.createElement("pre");
    hl.className = "ld-hl";
    hl.setAttribute("aria-hidden", "true");
    const ta = document.createElement("textarea");
    ta.spellcheck = false;
    ta.autocapitalize = "off";
    ta.setAttribute("autocorrect", "off");
    ta.setAttribute("aria-label", `The Tcl code of the demo ${this.name}. Tab puts in four spaces; press Escape and then Tab to leave.`);
    ta.value = this.original;
    box.replaceChildren(hl, ta);
    this.hl = hl;
    this.ta = ta;
    this.paint();
    let timer = 0, tabOut = false;
    ta.addEventListener("input", () => {
      this.paint();
      clearTimeout(timer);
      timer = setTimeout(() => this.run(), 300);
    });
    ta.addEventListener("keydown", (e) => {
      if (e.key === "Escape") { tabOut = true; return; }
      if (e.key === "Tab" && !tabOut && !e.shiftKey) {
        e.preventDefault();
        document.execCommand("insertText", false, "    ");
      }
      tabOut = false;
    });
  }

  paint() {
    // A pre drops a last empty line, so the copy gets one more space.
    this.hl.innerHTML = highlight(this.ta.value) + " ";
  }

  // The controls of the bar are in the page (docs/site/fm/ztk.tcl, with
  // data-act), so the bar has its final size from the first paint. A page
  // with no such control gets a new one at the end of the bar.
  toolbar() {
    const bar = this.fig.querySelector(".ld-bar");
    const own = (act, make) => {
      let el = bar.querySelector(`[data-act="${act}"]`);
      if (!el) {
        el = make();
        el.dataset.act = act;
        // A new control goes before Copy link, the last of the bar.
        bar.insertBefore(el, bar.querySelector('[data-act="share"]'));
      }
      return el;
    };
    const button = (act, text, title, f) => {
      const b = own(act, () => {
        const n = document.createElement("button");
        n.type = "button";
        n.textContent = text;
        n.title = title;
        return n;
      });
      b.addEventListener("click", f);
      return b;
    };
    button("reset", "Reset", "Put back the code of the page", () => {
      this.ta.value = this.original;
      this.paint();
      this.first = null;
      this.run();
    });
    // Copy link is an icon (z::demobar): its name says what happened.
    const share = button("share", "Copy link", "Copy a link to this code in the playground", async () => {
      let said = "Copied";
      try {
        await navigator.clipboard.writeText(this.link());
      } catch {
        said = "No clipboard";
      }
      share.setAttribute("aria-label", said);
      share.title = said;
      share.setAttribute("aria-pressed", "true");
      setTimeout(() => {
        share.setAttribute("aria-label", share.dataset.named || "Copy link");
        share.title = "Copy a link to this code in the playground";
        share.removeAttribute("aria-pressed");
      }, 1500);
    });
    // The language of the example, on a widget page (i18n.js). A new
    // language puts each example of the page back, as Reset does, in it.
    if (scoped) {
      const box = own("speech", () => {
        const l = document.createElement("label");
        l.className = "ld-speech";
        l.title = "The language of the example: its title, labels, and text.";
        const p = document.createElement("select");
        for (const [v, name] of Object.entries(languages)) p.add(new Option(name, v));
        l.append("Language", p);
        return l;
      });
      const speech = box.querySelector("select");
      speech.value = lang;
      speech.addEventListener("change", () => chooseLanguage(speech.value));
      window.addEventListener("ztk-speech", (e) => {
        speech.value = e.detail.code;
        this.original = localize(this.english, e.detail.words);
        this.ta.value = this.original;
        this.paint();
        this.first = null;
        this.run();
      });
    }
    const pick = own("renderer", () => {
      const p = document.createElement("select");
      p.title = "The renderer of the window";
      p.setAttribute("aria-label", "Renderer");
      for (const v of ["auto", "webgpu", "webgl2", "cpu"]) p.add(new Option(v === "auto" ? "Auto" : NAMES[v], v));
      return p;
    });
    pick.value = this.renderer;
    pick.addEventListener("change", () => { this.renderer = pick.value; this.run(true); });
    // The theme: each theme of ztk (`ztk::style themes`). Ember is the
    // default, and the others run `ztk::style theme NAME` first.
    const look = own("theme", () => {
      const l = document.createElement("select");
      l.title = "The theme of the window";
      l.setAttribute("aria-label", "Theme");
      for (const [v, text] of THEMES) l.add(new Option(text, v));
      return l;
    });
    const asked = params.get("theme");
    this.theme = THEMES.some(([v]) => v === asked) ? asked : "ember";
    look.value = this.theme;
    look.addEventListener("change", () => { this.theme = look.value; this.run(); });
    const toggle = (act, text, title, key) => {
      const b = button(act, text, title, () => {
        this[key] = !this[key];
        b.setAttribute("aria-pressed", String(this[key]));
        if (key === "inspecting" && !this.inspecting) this.pick(null);
        if (key === "inspecting" && this.h) this.h.eval(this.inspecting ? TRACE_ON : "ztk::debug trace stop");
        this.overlay();
      });
      // ?xray or ?inspect in the URL turns the mode on for each snippet.
      this[key] = params.has(key === "xray" ? "xray" : "inspect");
      b.setAttribute("aria-pressed", String(this[key]));
    };
    toggle("xray", "X-ray", "Show the box of each widget and the cells of each grid", "xray");
    toggle("inspect", "Inspect", "Point at a widget to see its options; click it to edit them", "inspecting");
    // The console: Tcl commands in the running window, for ztk::debug.
    const con = button("console", "Console", "Type Tcl commands, such as ztk::debug explain, into the running window", () => {
      this.consoleBox.hidden = !this.consoleBox.hidden;
      con.setAttribute("aria-pressed", String(!this.consoleBox.hidden));
      if (!this.consoleBox.hidden) this.consoleInput.focus();
    });
    // The renderer and the frame time, under the window (ztk#1856).
    this.hud = document.createElement("span");
    this.hud.className = "ld-hud";
    this.hud.setAttribute("aria-live", "off");
    this.fig.querySelector(".ld-view").appendChild(this.hud);
    this.overflow(bar);
    this.err = this.fig.querySelector(".ld-err");
    this.consoleBox = document.createElement("div");
    this.consoleBox.className = "ld-console";
    this.consoleBox.hidden = !params.has("console");
    con.setAttribute("aria-pressed", String(!this.consoleBox.hidden));
    this.consoleOut = document.createElement("pre");
    this.consoleOut.setAttribute("role", "log");
    this.consoleOut.setAttribute("aria-label", "The output of the console");
    this.consoleInput = document.createElement("input");
    this.consoleInput.setAttribute("aria-label", "A Tcl command for the running window");
    this.consoleInput.placeholder = "ztk::debug explain .path -option";
    this.consoleInput.spellcheck = false;
    this.consoleInput.autocapitalize = "off";
    const history = [];
    let back = 0;
    this.consoleInput.addEventListener("keydown", (e) => {
      if (e.key === "ArrowUp" || e.key === "ArrowDown") {
        if (!history.length) return;
        e.preventDefault();
        back = Math.max(0, Math.min(history.length, back + (e.key === "ArrowUp" ? 1 : -1)));
        this.consoleInput.value = back ? history[history.length - back] : "";
        return;
      }
      if (e.key !== "Enter" || !this.h) return;
      const cmd = this.consoleInput.value;
      if (!cmd.trim()) return;
      history.push(cmd);
      back = 0;
      this.consoleInput.value = "";
      this.say(`% ${cmd}`);
      const r = this.h.eval(cmd);
      if (r.result !== "" || !r.ok) this.say(r.ok ? r.result : `error: ${r.result}`);
      this.h.frame(performance.now());
      this.overlay();
      if (this.picked) this.pick(this.picked);
    });
    this.consoleBox.append(this.consoleOut, this.consoleInput);
    this.err.after(this.consoleBox);
    this.panel = document.createElement("div");
    this.panel.className = "ld-inspect";
    this.panel.hidden = true;
    this.panel.setAttribute("role", "dialog");
    // A click on a text of the panel gives it the keyboard, so Escape
    // works from each part of the panel.
    this.panel.tabIndex = -1;
    this.panel.addEventListener("keydown", (e) => {
      if (e.key !== "Escape" || e.isComposing) return;
      e.preventDefault();
      e.stopPropagation();
      this.pick(null);
    });
    this.fig.appendChild(this.panel);
    const again = () => this.place();
    addEventListener("scroll", again, { passive: true });
    addEventListener("resize", again, { passive: true });
  }

  // The title bar shows the `wm title` of the code, or else the title
  // of the page build.
  retitle(h) {
    const bar = this.fig.querySelector(".ld-wtitle");
    if (!bar) return;
    bar.dataset.page ??= bar.textContent;
    const t = /^\s*wm\s+title\s+\.\s/m.test(this.ta.value) ? h.eval("wm title .") : null;
    bar.textContent = t && t.ok && t.result ? t.result : bar.dataset.page;
  }

  // Adds text to the output of the console. It keeps the last 400 lines.
  say(text) {
    const out = this.consoleOut;
    if (!out) return;
    const lines = (out.textContent ? out.textContent + "\n" : "") + text.replace(/\n$/, "");
    const all = lines.split("\n");
    out.textContent = all.slice(-400).join("\n");
    out.scrollTop = out.scrollHeight;
  }

  // The playground shows this code and waits for Run.
  link() {
    return new URL(`index.html#code=${b64(this.ta.value)}`, base).href;
  }

  // Runs the code in a new instance. The new window replaces the old one
  // only when the code ran with no error. `fresh` drops the state.
  async run(fresh = false) {
    const seq = (this.seq = (this.seq || 0) + 1);
    this.fig.dataset.live = this.fig.dataset.live === "1" ? "1" : "loading";
    let m, module;
    try {
      ({ m, module } = await load());
    } catch (e) {
      return this.fail(`The web build did not load: ${e.message}`);
    }
    // The frame of the canvas is in the window of the example (.ld-win),
    // or in the view of a game.
    const view = this.fig.querySelector(".ld-frame").parentElement;
    const frame = document.createElement("div");
    frame.className = "ld-frame";
    const canvas = document.createElement("canvas");
    canvas.setAttribute("aria-label", `The demo ${this.name}, running live`);
    const shown = view.querySelector(".ld-frame").getBoundingClientRect().width || this.W;
    canvas.style.width = shown + "px";
    canvas.style.height = (shown * this.H) / this.W + "px";
    frame.appendChild(canvas);
    frame.style.cssText = "position:absolute;visibility:hidden";
    view.appendChild(frame);
    let h;
    try {
      // The output of puts goes to the console of the snippet.
      const opts = { module, width: this.W, height: this.H, loop: false, renderer: this.renderer, log: (t) => this.say(t), onwake: () => this.tick() };
      if (params.get("livescale")) opts.scale = Number(params.get("livescale"));
      h = await m.start(canvas, opts);
    } catch (e) {
      frame.remove();
      return this.fail(e.message);
    }
    if (seq !== this.seq) { h.destroy(); frame.remove(); return; }
    // The record of the option sources is on, for the Options tab of Inspect.
    const pre = h.eval(`wm geometry . ${this.W}x${this.H}\nztk::debug sources on\n` + (this.inspecting ? TRACE_ON + "\n" : "") + (this.theme !== "ember" ? `ztk::style theme ${this.theme}\n` : ""));
    if (!pre.ok) {
      h.destroy();
      frame.remove();
      return this.fail(pre.result);
    }
    const r = h.eval(this.ta.value, true);
    if (!r.ok) {
      const info = h.eval("set ::errorInfo");
      h.destroy();
      frame.remove();
      return this.fail(info.ok && info.result ? info.result : r.result);
    }
    const first = globals(h);
    if (this.h && !fresh && this.first) {
      const now = globals(this.h);
      for (const [v, [kind, value]] of now) {
        const a = this.first.get(v), b = first.get(v);
        if (!a || !b || a[0] !== kind || a[1] !== b[1] || a[1] === value) continue;
        h.eval(kind === "a" ? `array set ::${v} ${quote(value)}` : `set ::${v} ${quote(value)}`);
      }
    }
    this.first = first;
    h.frame(performance.now());
    this.h?.destroy();
    view.querySelector(".ld-frame").remove();
    frame.style.cssText = "";
    this.retitle(h);
    this.h = h;
    this.fit();
    // The probes were in the old instance.
    this.probes = new Map();
    this.breaks = new Map();
    this.stopped = null;
    this.times = [];
    this.err.hidden = true;
    this.err.textContent = "";
    this.fig.dataset.live = "1";
    this.fig.dataset.renderer = h.renderer;
    this.tick();
    h.eval(WALK);
    this.layer = document.createElement("div");
    this.layer.className = "ld-layer";
    frame.appendChild(this.layer);
    this.layer.addEventListener("pointermove", (e) => this.hover(e));
    this.layer.addEventListener("pointerleave", () => { this.hot = null; this.overlay(); });
    this.layer.addEventListener("click", (e) => { this.hover(e); this.pick(this.hot, true); });
    if (this.picked && !h.eval(`winfo exists ${this.picked}`).result.startsWith("1")) this.picked = null;
    this.pick(this.picked);
  }

  // The boxes of the widgets, for X-ray and Inspect.
  boxes() {
    const r = this.h.eval("::ztk_docs_walk");
    if (!r.ok) return [];
    return tclList(r.result).map((x) => {
      const f = tclList(x);
      return f[0] === "w"
        ? { kind: "w", path: f[1], cls: f[2], mgr: f[3], x: +f[4], y: +f[5], w: +f[6], h: +f[7] }
        : { kind: "g", path: f[1], c: +f[2], r: +f[3], x: +f[4], y: +f[5], w: +f[6], h: +f[7] };
    });
  }

  overlay() {
    if (!this.layer) return;
    const on = this.xray || this.inspecting;
    this.layer.classList.toggle("on", on);
    this.layer.classList.toggle("pick", Boolean(this.inspecting));
    this.layer.replaceChildren();
    if (!on) return;
    const k = this.h.canvas.getBoundingClientRect().width / this.W;
    const add = (b, cls, color) => {
      const d = document.createElement("div");
      d.className = cls;
      d.style.cssText = `left:${b.x * k}px;top:${b.y * k}px;width:${b.w * k}px;height:${b.h * k}px;${color ? `border-color:${color}` : ""}`;
      this.layer.appendChild(d);
      return d;
    };
    const all = this.boxes();
    if (this.xray) {
      for (const b of all) {
        if (b.kind === "g") add(b, "ld-cell");
        else add(b, "ld-box", COLORS[b.mgr] || "var(--text-3)").title = `${b.path} (${b.cls}, ${b.mgr})`;
      }
    }
    for (const path of [this.hot, this.picked]) {
      const b = path && all.find((x) => x.kind === "w" && x.path === path);
      if (b) add(b, path === this.picked ? "ld-hot ld-picked" : "ld-hot").dataset.label = `${b.path} · ${b.cls}`;
    }
  }

  // The smallest widget under the pointer.
  hover(e) {
    if (!this.inspecting) return;
    const r = this.layer.getBoundingClientRect();
    const k = r.width / this.W;
    const x = (e.clientX - r.left) / k, y = (e.clientY - r.top) / k;
    let best = null;
    for (const b of this.boxes()) {
      if (b.kind !== "w" || x < b.x || y < b.y || x >= b.x + b.w || y >= b.y + b.h) continue;
      if (!best || b.w * b.h <= best.w * best.h) best = b;
    }
    const hot = best ? best.path : null;
    if (hot !== this.hot) { this.hot = hot; this.overlay(); }
  }

  // The panel of the picked widget. Its tabs show the options with the
  // source of each value (ztk::debug why), the bindings of each tag, the
  // geometry chain (ztk::debug geometry), the scripts and procs behind
  // the widget, and the trace records of the widget. The panel has one
  // fixed height, so a change of tab moves no other part of the page.
  // `focus` is true for a pick of the user: the selected tab gets the
  // keyboard. A new panel for the same widget, after a run or a command
  // of the console, keeps the focus where it is. When the panel closes
  // while it has the focus, the focus goes back to where it was.
  pick(path, focus = false) {
    const active = document.activeElement;
    const inside = !this.panel.hidden && this.panel.contains(active);
    this.picked = path;
    this.overlay();
    if (!path || !this.h) {
      this.panel.hidden = true;
      if (inside) this.leave();
      return;
    }
    if (focus && !inside) this.back = active;
    const ev = (s) => this.h.eval(s);
    const cls = ev(`winfo class ${path}`).result;
    const mgr = ev(`winfo manager ${path}`).result || "none";
    const head = document.createElement("div");
    head.className = "ld-ihead";
    head.innerHTML = `<b></b> <span></span>`;
    head.firstChild.textContent = path;
    head.lastChild.textContent = `${cls} · ${mgr}`;
    const close = document.createElement("button");
    close.type = "button";
    close.className = "ld-iclose";
    close.textContent = "Close";
    close.addEventListener("click", () => this.pick(null));
    head.appendChild(close);
    this.panel.setAttribute("aria-label", `Inspect ${path}`);
    this.note = document.createElement("p");
    this.note.className = "ld-note";
    const scroll = document.createElement("div");
    scroll.className = "ld-iscroll";
    const tabs = document.createElement("div");
    tabs.className = "ld-itabs";
    tabs.setAttribute("role", "tablist");
    const views = {
      Options: () => this.optionsView(path),
      Bindings: () => this.bindingsView(path),
      Layout: () => this.layoutView(path),
      Code: () => this.codeView(path),
      Trace: () => this.traceView(path),
      Probe: () => this.probeView(path),
    };
    this.tab = views[this.tab] ? this.tab : "Options";
    tabs.setAttribute("aria-label", `Views of ${path}`);
    scroll.setAttribute("role", "tabpanel");
    scroll.id = `ld-iscroll-${++inspectSeq}`;
    const show = (name) => {
      this.tab = name;
      for (const t of tabs.children) {
        const on = t.textContent === name;
        t.setAttribute("aria-selected", String(on));
        // Only the selected tab is in the tab order; the arrows move
        // between the tabs.
        t.tabIndex = on ? 0 : -1;
        if (on) scroll.setAttribute("aria-labelledby", t.id);
      }
      this.note.textContent = "";
      scroll.replaceChildren(views[name]());
      scroll.scrollTop = 0;
    };
    for (const name of Object.keys(views)) {
      const t = document.createElement("button");
      t.type = "button";
      t.setAttribute("role", "tab");
      t.id = `${scroll.id}-${name.toLowerCase()}`;
      t.setAttribute("aria-controls", scroll.id);
      t.textContent = name;
      t.addEventListener("click", () => show(name));
      tabs.appendChild(t);
    }
    tabs.addEventListener("keydown", (e) => {
      const all = [...tabs.children];
      const at = all.indexOf(document.activeElement);
      if (at < 0) return;
      const to = { ArrowLeft: at - 1, ArrowRight: at + 1, Home: 0, End: all.length - 1 }[e.key];
      if (to === undefined) return;
      e.preventDefault();
      const t = all[(to + all.length) % all.length];
      t.focus();
      show(t.textContent);
    });
    this.panel.replaceChildren(head, tabs, this.note, scroll);
    show(this.tab);
    this.panel.hidden = false;
    this.place(true);
    if (!focus && !inside) return;
    // The new panel has the same field when the widget is the same.
    const label = !focus && active.tagName === "INPUT" && active.getAttribute("aria-label");
    const field = label && [...scroll.querySelectorAll("input")].find((x) => x.getAttribute("aria-label") === label);
    (field || tabs.querySelector('[aria-selected="true"]')).focus({ preventScroll: true });
  }

  // The focus after the panel closed: the element that had it before the
  // panel opened, else the button Inspect, else the button of the menu
  // that holds it.
  leave() {
    const shown = (el) => el && el !== document.body && el.isConnected && el.getClientRects().length > 0;
    const to = [this.back, this.fig.querySelector('[data-act="inspect"]'), this.fig.querySelector(".ld-more-btn")].find(shown);
    this.back = null;
    to?.focus({ preventScroll: true });
  }

  // A short text for the source of an option: "default", "theme line 71",
  // "line 3 in lock", and the full answer in the title.
  static source(d) {
    const s = d.source;
    // fileline is the line in the code, also inside a proc.
    if (s === "configure" || s === "create") return `${s} line ${Number(d.fileline) || d.line}${d.proc ? ` in ${d.proc}` : ""}`;
    if (s === "variable") return `-textvariable ${d.variable}`;
    if (d.style) {
      const st = Object.fromEntries(pairs(tclList(d.style)));
      return `${st.sheet} line ${st.line}${st.inherited ? ` (inherited from ${st.inherited})` : ""}`;
    }
    return s;
  }

  optionsView(path) {
    const ev = (s) => this.h.eval(s);
    const table = document.createElement("table");
    table.className = "ld-iopts";
    const why = new Map();
    const w = ev(`ztk::debug why ${path} -all`);
    for (const x of w.ok ? tclList(w.result) : []) {
      const d = Object.fromEntries(pairs(tclList(x)));
      why.set(d.option, d);
    }
    const conf = ev(`${path} configure`);
    for (const row of conf.ok ? tclList(conf.result) : []) {
      const f = tclList(row);
      if (f.length < 5) continue;
      const [opt, , , def, value] = f;
      const tr = table.insertRow();
      tr.insertCell().textContent = opt;
      const td = tr.insertCell();
      const input = document.createElement("input");
      input.value = value;
      input.setAttribute("aria-label", `${path} ${opt}`);
      if (value !== def) tr.className = "set";
      // The source of the value goes on a line under the value.
      const src = document.createElement("div");
      src.className = "ld-isrc";
      const d = why.get(opt);
      if (d) {
        src.textContent = Demo.source(d);
        src.title = d.code ? `${d.code}\n${d.call}` : d.style ? tclList(d.style).join(" ") : d.source;
      }
      // The line of the code that set the value, before the change of the panel replaces the record.
      const line = d && (d.source === "create" || d.source === "configure") ? Number(d.fileline) || (d.proc ? 0 : Number(d.line)) : 0;
      const apply = () => {
        // A field that loses the focus because the panel closed sends a
        // change event too. Its value was not entered, so it is not set.
        if (this.picked !== path) return;
        const r = ev(`${path} configure ${opt} ${quote(input.value)}`);
        input.classList.toggle("bad", !r.ok);
        input.title = r.ok ? "" : r.result;
        if (!r.ok) return;
        this.write(path, opt, input.value, line);
        this.h.frame(performance.now());
        this.overlay();
      };
      input.addEventListener("change", apply);
      if (/^-?\d+(\.\d+)?$/.test(value)) {
        input.type = "number";
        input.addEventListener("input", apply);
      }
      td.appendChild(input);
      if (/^#[0-9a-f]{6}$/i.test(value)) {
        const c = document.createElement("input");
        c.type = "color";
        c.value = value;
        c.setAttribute("aria-label", `${path} ${opt} color`);
        c.addEventListener("input", () => { input.value = c.value; apply(); });
        td.prepend(c);
      }
      if (src.textContent) td.appendChild(src);
    }
    return table;
  }

  bindingsView(path) {
    const ev = (s) => this.h.eval(s);
    const box = document.createElement("div");
    const tags = ev(`bindtags ${path}`);
    for (const tag of tags.ok ? tclList(tags.result) : []) {
      const seqs = ev(`bind ${quote(tag)}`);
      const list = seqs.ok ? tclList(seqs.result) : [];
      const h = document.createElement("h4");
      h.textContent = list.length ? tag : `${tag} (no bindings)`;
      box.appendChild(h);
      for (const seq of list) {
        const script = ev(`bind ${quote(tag)} ${quote(seq)}`).result;
        box.appendChild(codeBlock(`${seq}  ${script}`));
      }
    }
    return box;
  }

  layoutView(path) {
    const g = this.h.eval(`ztk::debug geometry ${path}`);
    const box = document.createElement("div");
    for (const x of g.ok ? tclList(g.result) : []) {
      const d = Object.fromEntries(pairs(tclList(x)));
      const h = document.createElement("h4");
      h.textContent = `${d.widget} · ${d.class}`;
      box.appendChild(h);
      const lines = [`requested ${tclList(d.req).join(" × ")}, box ${tclList(d.box).join(" ")}${d.mapped === "1" ? "" : ", not mapped"}`];
      if (d.size) lines.push(`size ${d.size}`);
      if (d.manager !== undefined) lines.push(d.manager ? `${d.manager} ${d.info ?? ""}` : "no geometry manager");
      if (d.propagate !== undefined) lines.push(`propagate ${d.propagate}`);
      for (const n of d.notes ? tclList(d.notes) : []) lines.push(n);
      box.appendChild(codeBlock(lines.join("\n")));
    }
    return box;
  }

  // The script options of the widget (-command and the others) as pairs
  // of the option and the script, and the procs that the scripts and
  // the bindings of the widget name, and the procs that set its options.
  scriptsOf(path) {
    const ev = (s) => this.h.eval(s);
    const scripts = [], procs = new Set();
    const names = (text) => {
      for (const w of text.split(/[\s;[\]{}]+/)) {
        if (w && ev(`info procs ${quote(w.startsWith("::") ? w : "::" + w)}`).result) procs.add(w);
      }
    };
    const conf = ev(`${path} configure`);
    for (const row of conf.ok ? tclList(conf.result) : []) {
      const f = tclList(row);
      if (f.length < 5 || !/command$|cmd$/.test(f[0]) || !f[4]) continue;
      scripts.push([f[0], f[4]]);
      names(f[4]);
    }
    // The procs that set an option of the widget, from the record of
    // the option sources.
    const why = ev(`ztk::debug why ${path} -all`);
    for (const x of why.ok ? tclList(why.result) : []) {
      const d = Object.fromEntries(pairs(tclList(x)));
      for (const f of d.stack ? tclList(d.stack) : []) names(tclList(f)[0] ?? "");
    }
    const tags = ev(`bind ${quote(path)}`);
    for (const seq of tags.ok ? tclList(tags.result) : []) names(ev(`bind ${quote(path)} ${quote(seq)}`).result);
    return { scripts, procs };
  }

  // The scripts of the widget (-command and the other script options),
  // and the body of each proc that a script names.
  codeView(path) {
    const ev = (s) => this.h.eval(s);
    const box = document.createElement("div");
    const { scripts, procs } = this.scriptsOf(path);
    for (const [opt, script] of scripts) {
      const h = document.createElement("h4");
      h.textContent = opt;
      box.appendChild(h);
      box.appendChild(codeBlock(script));
    }
    for (const p of procs) {
      const h = document.createElement("h4");
      h.textContent = `proc ${p}`;
      box.appendChild(h);
      box.appendChild(codeBlock(`proc ${p} {${ev(`info args ${quote(p)}`).result}} {${ev(`info body ${quote(p)}`).result}}`));
    }
    if (!box.children.length) this.note.textContent = `${path} has no script options.`;
    return box;
  }

  // The trace records of the widget, newest first. The trace runs while
  // Inspect is on.
  traceView(path) {
    const r = this.h.eval(`ztk::debug trace records -widget ${quote(path)} -last 40`);
    const box = document.createElement("div");
    const list = r.ok ? tclList(r.result).reverse() : [];
    if (!list.length) this.note.textContent = `No records for ${path} yet. Click or type in the window, then open this tab again.`;
    const lines = list.map((x) => {
      const d = tclList(x);
      const kv = pairs(d.slice(10)).filter(([k, v]) => v !== "" && k !== "by").map(([k, v]) => `${k} ${v}`);
      return `${d[1].padStart(4)} ${d[3].padEnd(8)} ${kv.join("  ")}`;
    });
    if (lines.length) box.appendChild(codeBlock(lines.join("\n")));
    return box;
  }

  // The Probe tab: the lines of each proc behind the widget, each with
  // a probe and a breakpoint (ztcl::probe), and the records of the
  // probes. A probe records the local variables at its line and the
  // program goes on. A breakpoint records the stack with its locals and
  // stops the frames of the snippet, so no event or timer runs until
  // Continue. The command that hit the breakpoint runs to its end first,
  // because the page has one thread.
  probeView(path) {
    const ev = (s) => this.h.eval(s);
    const box = document.createElement("div");
    if (!ev("package require ztcl::probe").ok) {
      this.note.textContent = "This build has no ztcl::probe.";
      return box;
    }
    if (this.stopped) box.appendChild(this.stopView());
    const { procs } = this.scriptsOf(path);
    for (const p of procs) {
      const h = document.createElement("h4");
      h.textContent = `proc ${p}`;
      box.appendChild(h);
      const lines = ev(`info body ${quote(p)}`).result.split("\n");
      const table = document.createElement("table");
      table.className = "ld-iprobe";
      lines.forEach((text, i) => {
        const n = i + 1;
        if (!text.trim() || /^\s*#/.test(text)) return;
        const tr = table.insertRow();
        tr.insertCell().textContent = String(n);
        for (const kind of ["probe", "break"]) {
          const td = tr.insertCell();
          const b = document.createElement("button");
          b.type = "button";
          b.textContent = kind === "probe" ? "Probe" : "Break";
          b.setAttribute("aria-label", `${kind === "probe" ? "Probe" : "Breakpoint"} at line ${n} of ${p}`);
          const key = `${p} ${n} ${kind}`;
          b.setAttribute("aria-pressed", String(this.probes.has(key)));
          b.addEventListener("click", () => {
            this.setProbe(key, p, n, kind);
            b.setAttribute("aria-pressed", String(this.probes.has(key)));
          });
          td.appendChild(b);
        }
        const code = tr.insertCell();
        code.className = "ld-icode";
        code.textContent = text;
      });
      box.appendChild(table);
    }
    if (!procs.size) this.note.textContent = `No proc of ${path} has a probe place: the widget names no proc in its scripts or bindings.`;
    // The records of the probes, newest first.
    const ids = [...this.probes.values()];
    const list = [];
    for (const id of ids) {
      const r = ev(`ztcl::probe records -probe ${id} -last 20`);
      if (r.ok) list.push(...tclList(r.result).map((x) => Object.fromEntries(pairs(tclList(x)))));
    }
    list.sort((a, b) => Number(b.seq) - Number(a.seq));
    if (list.length) {
      const h = document.createElement("h4");
      h.textContent = "Records";
      box.appendChild(h);
      box.appendChild(codeBlock(list.slice(0, 20).map((d) => `${d.seq.padStart(4)} line ${d.line} of ${tclList(d.proc)[0] ?? ""}  ${Demo.locals(d)}`).join("\n")));
    } else if (ids.length) {
      const h = document.createElement("h4");
      h.textContent = "Records";
      box.appendChild(h);
      box.appendChild(codeBlock("No hits yet. Click or type in the window, then open this tab again."));
    }
    return box;
  }

  // Adds or removes the probe or the breakpoint `key`.
  setProbe(key, proc, line, kind) {
    const id = this.probes.get(key);
    if (id) {
      this.h.eval(`ztcl::probe remove ${id}`);
      this.probes.delete(key);
      this.breaks.delete(id);
      return;
    }
    const r = this.h.eval(`ztcl::probe add -proc ${quote(proc)} -line ${line} -locals`);
    if (!r.ok) { this.note.textContent = r.result; return; }
    this.probes.set(key, r.result);
    // The seq of the last record that stopped the snippet.
    if (kind === "break") this.breaks.set(r.result, 0);
  }

  // The local variables of the innermost frame of a record.
  static locals(d) {
    const st = d.stack ? tclList(d.stack) : [];
    if (!st.length) return "";
    const f = tclList(st[0]);
    return f.length > 1 ? pairs(tclList(f[1])).map(([k, v]) => `${k}=${v}`).join(" ") : "";
  }

  // The stop of a breakpoint: the line, the stack with the locals of
  // each frame, and Continue.
  stopView() {
    const d = this.stopped;
    const box = document.createElement("div");
    box.className = "ld-istop";
    const h = document.createElement("h4");
    h.textContent = `Breakpoint at line ${d.line} of ${tclList(d.proc)[0] ?? ""}: the snippet is stopped`;
    box.appendChild(h);
    const frames = (d.stack ? tclList(d.stack) : []).map((x) => {
      const f = tclList(x);
      const vars = f.length > 1 ? pairs(tclList(f[1])).map(([k, v]) => `  ${k} = ${v}`) : [];
      return [f[0], ...vars].join("\n");
    });
    box.appendChild(codeBlock(frames.join("\n")));
    const go = document.createElement("button");
    go.type = "button";
    go.textContent = "Continue";
    go.addEventListener("click", () => {
      this.stopped = null;
      if (this.picked && this.tab === "Probe") this.pick(this.picked);
      this.tick();
    });
    box.appendChild(go);
    return box;
  }

  // After a frame: true when a breakpoint has a new record. The record
  // goes in `stopped`, and the panel shows it.
  hitBreak() {
    for (const [id, seen] of this.breaks) {
      const r = this.h.eval(`ztcl::probe records -probe ${id} -last 1`);
      const list = r.ok ? tclList(r.result) : [];
      if (!list.length) continue;
      const d = Object.fromEntries(pairs(tclList(list[0])));
      if (Number(d.seq) <= seen) continue;
      this.breaks.set(id, Number(d.seq));
      this.stopped = d;
      if (this.picked) { this.tab = "Probe"; this.pick(this.picked); }
      return true;
    }
    return false;
  }

  // The panel of Inspect opens beside the picked widget: on its right,
  // else on its left, else under it or over it, on the side with more
  // room, and always inside the viewport. Its height follows its content up to the height of the
  // viewport, and only the option table scrolls. On a screen under 640
  // CSS pixels wide, it is a sheet at the bottom of the viewport.
  // `opening` is true for the first place of a pick.
  place(opening = false) {
    const p = this.panel;
    if (!p || p.hidden || !this.picked || !this.layer) return;
    const lr = this.layer.getBoundingClientRect();
    const k = lr.width / this.W;
    const b = this.boxes().find((x) => x.kind === "w" && x.path === this.picked);
    const w = b ? { left: lr.left + b.x * k, top: lr.top + b.y * k, right: lr.left + (b.x + b.w) * k, bottom: lr.top + (b.y + b.h) * k } : lr;
    const vw = document.documentElement.clientWidth, vh = innerHeight, m = 8;
    p.classList.toggle("sheet", vw < 640);
    if (vw < 640) {
      p.style.cssText = "";
      // When the panel opens, the page scrolls the widget above the sheet.
      const top = vh - p.offsetHeight;
      if (opening && w.bottom > top - m) scrollBy({ top: w.bottom - top + m, behavior: "instant" });
      return;
    }
    const pw = Math.min(380, vw - 2 * m);
    p.style.cssText = `width:${pw}px;max-height:${vh - 2 * m}px;left:0;top:0`;
    const ph = p.offsetHeight;
    let x = null, y;
    if (w.right + m + pw <= vw - m) x = w.right + m;
    else if (w.left - m - pw >= m) x = w.left - m - pw;
    if (x !== null) {
      y = Math.min(Math.max(m, w.top), vh - m - ph);
    } else {
      x = Math.min(Math.max(m, w.left), vw - m - pw);
      // The side with more room. The panel gets shorter to fit there,
      // and its table scrolls.
      const below = vh - w.bottom - 2 * m, above = w.top - 2 * m;
      if (ph > below && ph > above) {
        p.style.maxHeight = `${Math.max(160, Math.max(below, above))}px`;
      }
      const h = p.offsetHeight;
      if (below >= above) y = Math.min(w.bottom + m, vh - m - h);
      else y = Math.max(m, w.top - m - h);
    }
    p.style.left = `${Math.round(x)}px`;
    p.style.top = `${Math.round(y)}px`;
  }

  // Writes "-opt value" into the line of the code that set the option
  // (`line`, from ztk::debug why), else into the line that makes the widget.
  write(path, opt, value, setAt = 0) {
    const lines = this.ta.value.split("\n");
    const esc = path.replace(/[.$]/g, "\\$&");
    const made = (l) => new RegExp(`^\\s*[\\w:]+\\s+${esc}(\\s|$)`).test(l);
    const named = setAt > 0 && setAt <= lines.length && lines[setAt - 1].includes(path) && lines[setAt - 1].includes(opt);
    const at = named ? setAt - 1 : lines.findIndex(made);
    if (at < 0) {
      this.note.textContent = `No line of the code makes ${path} with this path, so the change is only in the window.`;
      return;
    }
    const line = lines[at];
    const m = new RegExp(`(\\s${opt.replace(/-/g, "\\-")}\\s+)(\\{[^}]*\\}|"[^"]*"|[^\\s;]+)`).exec(line);
    lines[at] = m ? line.slice(0, m.index) + m[1] + word(value) + line.slice(m.index + m[0].length) : `${line} ${opt} ${word(value)}`;
    this.ta.value = lines.join("\n");
    this.paint();
    this.note.textContent = `Line ${at + 1} of the code has the change.`;
    // The code has the new value, so a later run keeps it.
    this.first = globals(this.h);
  }

  fail(text) {
    this.err.textContent = text;
    this.err.hidden = false;
    if (this.fig.dataset.live !== "1") this.fig.dataset.live = "failed";
  }

  // The frames: one call of frame() for each animation frame while the
  // snippet is on the screen.
  tick() {
    if (this.raf || !this.visible || !this.h || this.paused || this.stopped) return;
    clearTimeout(this.rest);
    this.rest = 0;
    const loop = async (t) => {
      this.raf = 0;
      // A toy sets paused (assets/toys.js).
      if (!this.visible || !this.h || this.paused) return;
      const t0 = performance.now();
      // frameAsync can suspend for a dialog of the snippet. Until it ends,
      // raf is -1, so tick() starts no second loop.
      let n;
      if (this.h.frameAsync) {
        const h = this.h;
        this.raf = -1;
        n = await h.frameAsync(t);
        this.raf = 0;
        if (h !== this.h || !this.visible || this.paused) return;
      } else n = this.h.frame(t);
      if (this.breaks.size && this.hitBreak()) return;
      if (n >= 0) {
        this.times.push(performance.now() - t0);
        if (this.times.length > 120) this.times.shift();
      }
      if (!this.shown || t - this.shown > 500) {
        this.shown = t;
        this.show();
        if (this.xray || this.inspecting) this.overlay();
      }
      // The next frame: at the next display frame when one is due, after
      // the time of the next timer, or none: the loop rests until a call
      // into the module wakes it (onwake). An idle widget costs nothing.
      const ms = this.h.exports.ztk_next_ms ? this.h.exports.ztk_next_ms() : 0;
      // A ztk.js with no wakes (an older release) calls no onwake: draw each frame.
      if (!this.h.wakes || ms === 0 || this.h.waiting || this.xray || this.inspecting) this.raf = requestAnimationFrame(loop);
      else if (ms > 0) this.rest = setTimeout(() => { this.rest = 0; this.tick(); }, Math.max(1, ms - 8));
    };
    this.raf = requestAnimationFrame(loop);
  }

  show() {
    const name = NAMES[this.h.renderer] || this.h.renderer;
    const ts = [...this.times].sort((a, b) => a - b);
    if (!ts.length) { this.hud.textContent = name; return; }
    const mean = ts.reduce((a, b) => a + b, 0) / ts.length;
    const p99 = ts[Math.min(ts.length - 1, Math.floor(ts.length * 0.99))];
    this.hud.textContent = `${name} · frame ${mean.toFixed(2)} ms, p99 ${p99.toFixed(2)} ms`;
    this.hud.title = `The CPU time of the last ${ts.length} frames that drew`;
  }
}

const demos = [...document.querySelectorAll("figure.live-demo")].map((f) => new Demo(f));
// A page with more than one demo: each control of a bar says the name of
// its demo after its own text, such as "Reset, demo flex-page", so a
// screen reader tells the controls of two demos apart.
if (demos.length > 1) {
  for (const d of demos) {
    for (const el of d.fig.querySelectorAll(".ld-bar [data-act]")) {
      const base = el.getAttribute("aria-label") || el.textContent.trim();
      if (!base) continue;
      el.dataset.named = `${base}, demo ${d.name}`;
      el.setAttribute("aria-label", el.dataset.named);
    }
  }
}
const touch = matchMedia("(pointer: coarse)").matches;
// With reduced motion, a snippet inside an element of data-calm="poster"
// keeps its poster until a click, as on a touch screen.
const calm = matchMedia("(prefers-reduced-motion: reduce)").matches;
// A game (a .toy) runs a timer at each frame, also on its title screen,
// so it waits for a click: the page stays idle while the reader scrolls.
const waits = (d) => touch || d.fig.classList.contains("toy") || (calm && Boolean(d.fig.closest('[data-calm="poster"]')));
if (params.has("snippettest")) {
  // The test of tests/site.sh: each demo goes live, then the first demo
  // gets an edit and a run with the state of its old window.
  window.ztkLiveDocs = (async () => {
    for (const d of demos) { d.visible = true; await d.run(); }
    const out = { live: demos.map((d) => `${d.name}:${d.fig.dataset.live}`), png: {}, checks: {} };
    // The transitions of the first frames end before the snapshots.
    await new Promise((r) => setTimeout(r, 1500));
    for (const d of demos) if (d.h) {
      out.png[d.name] = d.h.snapshot();
    }
    // A drag of the grip of each window that the reader can resize: the
    // canvas and the layout must change. `rows` counts the lines of the
    // children of .cards, a container that wraps.
    const shape = (d) => {
      const geo = d.h.eval("set o {}; set q [winfo children .]; while {[llength $q]} { set q [lassign $q w]; lappend o [winfo geometry $w]; lappend q {*}[winfo children $w] }; set o").result;
      const rows = d.h.eval("if {![winfo exists .cards]} { return 0 }; set ys {}; foreach w [winfo children .cards] { if {[winfo ismapped $w]} { lappend ys [winfo y $w] } }; llength [lsort -unique $ys]").result;
      return { css: Math.round(d.h.canvas.getBoundingClientRect().width), tk: d.h.eval("winfo width .").result, geo, rows };
    };
    for (const d of demos) if (d.h && d.grip) {
      const a = shape(d);
      const r = d.grip.getBoundingClientRect();
      const x = r.left + r.width / 2, y = r.top + r.height / 2;
      const k = d.scaleK();
      const pe = (type, px, py) => d.grip.dispatchEvent(new PointerEvent(type, { clientX: px, clientY: py, pointerId: 1, bubbles: true, isPrimary: true, pointerType: "mouse" }));
      pe("pointerdown", x, y);
      pe("pointermove", x - (d.W - d.rmin[0]) * k, y);
      pe("pointerup", x - (d.W - d.rmin[0]) * k, y);
      for (let i = 0; i < 3; i++) d.h.frame(performance.now() + i * 16);
      const b = shape(d);
      out.checks[`resize:${d.name}`] = `${a.css}->${b.css} ${a.tk}->${b.tk} ${a.rows}->${b.rows} ${a.geo === b.geo ? "same" : "moved"}`;
    }
    const d = demos[0];
    if (d?.h) {
      d.ta.value += "\nset ld_probe 1\n";
      await d.run();
      d.h.eval("set ::ld_probe 2");
      d.ta.value += "set ld_new 5\n";
      await d.run();
      out.checks.kept = d.h.eval("set ::ld_probe").result;
      out.checks.added = d.h.eval("set ::ld_new").result;
      d.ta.value = d.ta.value.replace("set ld_probe 1", "set ld_probe 3");
      await d.run();
      out.checks.changed = d.h.eval("set ::ld_probe").result;
      d.ta.value += "no_such_command\n";
      await d.run();
      out.checks.error = d.err.hidden ? "" : d.err.textContent.split("\n")[0];
      out.checks.stayed = d.h.eval("set ::ld_new").result;
      d.ta.value = d.ta.value.replace("no_such_command\n", "");
      // X-ray and Inspect: the boxes, and an option from the table.
      d.xray = true;
      d.overlay();
      out.checks.boxes = d.layer.querySelectorAll(".ld-box").length > 0 ? "yes" : "no";
      const first = d.boxes().find((b) => b.kind === "w");
      d.inspecting = true;
      d.pick(first.path);
      const input = d.panel.querySelector(`input[aria-label="${first.path} -cursor"]`);
      input.value = "hand2";
      input.dispatchEvent(new Event("change"));
      out.checks.cursor = d.h.eval(`${first.path} cget -cursor`).result;
      d.theme = "classic";
      await d.run();
      out.checks.classic = d.err.hidden ? d.h.eval("ztk::style theme").result : d.err.textContent;
      d.theme = "pixel";
      await d.run();
      out.checks.pixel = d.err.hidden ? d.h.eval("ztk::style theme").result : d.err.textContent;
      d.theme = "ember";
      out.checks.written = d.ta.value.includes("-cursor hand2") || d.note.textContent.startsWith("No line") ? "yes" : "no";
    }
    const pre = document.createElement("pre");
    pre.id = "result";
    pre.textContent = JSON.stringify(out);
    document.body.appendChild(pre);
  })();
} else if (!params.has("livetest") && typeof WebAssembly === "object" && "IntersectionObserver" in window) {
  // ?livetest is the test of the cards of the landing page (tests/site.sh),
  // so the snippets stay still there.
  const io = new IntersectionObserver((es) => {
    for (const e of es) {
      const d = demos.find((x) => x.fig === e.target);
      d.visible = e.isIntersecting;
      if (!d.visible) continue;
      if (d.h) d.tick();
      else if (!waits(d) && !d.fig.dataset.live) d.run();
    }
  }, { rootMargin: "200px" });
  for (const d of demos) {
    io.observe(d.fig);
    // On a touch screen a snippet starts at the first tap or edit, to save power.
    d.fig.querySelector(".ld-view").addEventListener("click", () => { if (!d.fig.dataset.live) d.run(); });
  }
}
