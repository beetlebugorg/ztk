// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Checks the tree of the page for a screen reader (ztk#1224) in a headless
// Chromium with tests/web-aria.html. The roles, the names, the states, and
// the focus come from the accessibility tree of the browser (the domain
// Accessibility of CDP), which is what a screen reader gets.
//
// 1. Each widget has its role, its name, and its states and values.
// 2. An element stays while its widget lives, at each change.
// 3. The focus of the page follows the focus of ztk, inside the app only.
// 4. A text field has the text, the caret, and the selection. Typed text,
//    an input method, and a change of the browser change the widget.
// 5. A click of a screen reader does the action of the widget.
// 6. destroy() leaves no element.
// 7. Tab goes through the page and its apps, and no app keeps it (WCAG
//    2.1.2). Changes of a script in a composition, a refused change, a
//    long line, and a grab lose no text and give no action.
//
// Use: node tests/web-aria.mjs <browser> <profile dir> <url of web-aria.html> [flag ...]
import { spawn } from "node:child_process";

const [browser, profile, url, ...flags] = process.argv.slice(2);
const child = spawn(browser, [
  "--headless=new", "--no-sandbox", "--remote-debugging-pipe", `--user-data-dir=${profile}`,
  "--no-first-run", "--no-default-browser-check", ...flags, "about:blank",
], { stdio: ["ignore", "ignore", "ignore", "pipe", "pipe"] });
const toBrowser = child.stdio[3];
let nextId = 1;
const waiting = new Map();
let buf = Buffer.alloc(0);
child.stdio[4].on("data", (chunk) => {
  buf = Buffer.concat([buf, chunk]);
  let end;
  while ((end = buf.indexOf(0)) >= 0) {
    const msg = JSON.parse(buf.subarray(0, end).toString("utf8"));
    buf = buf.subarray(end + 1);
    if (msg.id && waiting.has(msg.id)) {
      waiting.get(msg.id)(msg);
      waiting.delete(msg.id);
    }
  }
});
let session;
const send = (method, params = {}) => new Promise((res) => {
  const id = nextId++;
  waiting.set(id, res);
  toBrowser.write(JSON.stringify({ id, method, params, ...(session && !method.startsWith("Browser.") ? { sessionId: session } : {}) }) + "\0");
});
const value = async (expression) => {
  const r = (await send("Runtime.evaluate", { expression, returnByValue: true, awaitPromise: true })).result;
  if (r?.exceptionDetails) console.log(`error: ${r.exceptionDetails.exception?.description ?? r.exceptionDetails.text}`.split("\n")[0]);
  return r?.result?.value;
};
const wait = (ms) => new Promise((res) => setTimeout(res, ms));
const timer = setTimeout(() => { console.log("FAIL: the test did not end in time"); child.kill(); process.exit(1); }, 500000);
let ok = true;
const expect = (what, good, got) => {
  console.log(`${good ? "ok" : "FAIL"}: ${what}${good ? "" : `: ${JSON.stringify(got)}`}`);
  ok &&= good;
};

const tcl = (s) => value(`window.tcl(${JSON.stringify(s)})`);
const same = (what, got, want) => expect(what, JSON.stringify(got) === JSON.stringify(want), { got, want });
// Until the page drew its next frames, also on a busy host.
const settle = async () => {
  await value("new Promise((r) => { const f = (n) => (n ? requestAnimationFrame(() => f(n - 1)) : setTimeout(r, 40)); f(3); })");
};

// The nodes of the accessibility tree inside the tree of the app, by the
// path of the widget (and the key of the item).
const axTree = async () => {
  const { nodes } = (await send("Accessibility.getFullAXTree")).result;
  const { root } = (await send("DOM.getDocument", { depth: -1 })).result;
  const names = new Map();
  const walk = (n, path) => {
    const a = {};
    for (let i = 0; i < (n.attributes ?? []).length; i += 2) a[n.attributes[i]] = n.attributes[i + 1];
    const own = a["data-path"] !== undefined ? a["data-path"] : a["data-key"] !== undefined ? `${path}#${a["data-key"]}` : null;
    if (own !== null) names.set(n.backendNodeId, own);
    for (const c of n.children ?? []) walk(c, a["data-path"] ?? path);
  };
  walk(root, "");
  const out = {};
  for (const n of nodes) {
    const path = names.get(n.backendDOMNodeId);
    if (path === undefined || n.ignored) continue;
    const p = Object.fromEntries((n.properties ?? []).map((x) => [x.name, x.value.value]));
    // The first node of an element is the element itself.
    out[path] ??= { role: n.role?.value, name: n.name?.value, value: n.value?.value, description: n.description?.value, ...p };
  }
  return out;
};
const pick = (n, ...keys) => (n ? keys.map((k) => n[k] ?? null) : null);
const active = () => value(`document.activeElement.dataset.path ?? document.activeElement.id ?? document.activeElement.tagName`);
const key = async (name, code, extra = {}) => {
  await send("Input.dispatchKeyEvent", { type: extra.text ? "keyDown" : "rawKeyDown", key: name, code: name, windowsVirtualKeyCode: code, ...extra });
  await send("Input.dispatchKeyEvent", { type: "keyUp", key: name, code: name, windowsVirtualKeyCode: code });
  await settle();
};

const { result: { targetId } } = await send("Target.createTarget", { url: "about:blank" });
session = (await send("Target.attachToTarget", { targetId, flatten: true })).result.sessionId;
await send("Emulation.setDeviceMetricsOverride", { width: 900, height: 1000, deviceScaleFactor: 1, mobile: false });
await send("Runtime.enable");
await send("DOM.enable");
await send("Accessibility.enable");
await send("Page.navigate", { url });
let ready = null;
for (let i = 0; i < 300 && !ready; i++) { await wait(100); ready = await value("window.ready || null"); }
expect("the page starts", ready?.ok === true, ready);
if (ready?.ok) {
  await settle();
  // 1. The roles, the names, the states, and the values.
  let ax = await axTree();
  const roles = {
    ".": ["group", "Test window"], ".ok": ["button", "OK"], ".ck": ["checkbox", "Bold"], ".r1": ["radio", "Left"], ".sw": ["switch", "Radio"],
    ".e": ["textbox", "Name"], ".p": ["textbox", "Password"], ".c": ["combobox", "Color"], ".sp": ["spinbutton", "Count"], ".vol": ["slider", "Volume"],
    ".bar": ["progressbar", "Copying"], ".l": ["listbox", "Fruit"], ".t": ["tree", "Files"], ".nb": ["tablist", "Settings"],
    ".nb.a": ["tabpanel", "General"], ".nb.a.in": ["button", "Inside"], ".x": ["textbox", "Notes"], ".cv": ["image", "Chart"],
    ".l#1": ["option", "banana"], ".t#plan": ["treeitem", "plan.md"], ".nb#.nb.b": ["tab", "Fonts"],
  };
  for (const [p, want] of Object.entries(roles)) {
    const got = pick(ax[p], "role", "name");
    // Chromium changed the name of the role of an image from img to image.
    if (got && got[0] === "img") got[0] = "image";
    same(`${p} is a ${want[0]} with the name ${want[1]}`, got, want);
  }
  expect(".ls is a scroll bar", ax[".ls"]?.role === "scrollbar", ax[".ls"]);
  expect(".ln is text", /StaticText|generic|LabelText/.test(ax[".ln"]?.role ?? "generic"), ax[".ln"]);
  same(".ok has its description", ax[".ok"].description, "Saves the file");
  same("the check box and the radio buttons have their values", [ax[".ck"].checked, ax[".r1"].checked, ax[".r2"].checked, ax[".sw"].checked], ["true", "false", "true", "false"]);
  same("the slider has its value and its range", pick(ax[".vol"], "value", "valuemin", "valuemax", "orientation"), [30, 0, 100, "horizontal"]);
  same("the progress bar has its value", Number(ax[".bar"].value), 40);
  same("the spin button has its range", pick(ax[".sp"], "valuemin", "valuemax"), [0, 9]);
  same("the combobox is closed", pick(ax[".c"], "value", "expanded", "hasPopup"), ["green", false, "listbox"]);
  same("a row of the tree is open", pick(ax[".t#docs"], "expanded", "level"), [true, 1]);
  same("the current tab is selected", [ax[".nb#.nb.a"].selected, ax[".nb#.nb.b"].selected], [true, false]);
  const bar = Object.entries(ax).find(([, n]) => n.role === "menubar")?.[0];
  same("the menu bar has its entries", [ax[`${bar}#0`]?.role, ax[`${bar}#0`]?.name, ax[`${bar}#1`]?.name], ["menuitem", "File", "Edit"]);
  expect("the text of a password is in no element", !(await value("app.tree.outerHTML + [...app.tree.querySelectorAll('input')].map((e) => e.value)")).includes("secret"));

  // An element is over its widget, also in a canvas with a CSS transform.
  const over = async () => value(`(() => {
    const r = at(".ok").getBoundingClientRect(), c = app.canvas.getBoundingClientRect();
    const q = c.width / Number(tcl("winfo width ."));
    const n = (k) => Number(tcl("winfo " + k + " .ok"));
    return [r.left - c.left - n("rootx") * q, r.top - c.top - n("rooty") * q, r.width - n("width") * q].map(Math.abs).every((v) => v < 1.5);
  })()`);
  expect("an element is at the place of its widget", await over());
  await value(`document.getElementById("app").style.cssText += "transform:scale(.5);transform-origin:0 0"; tcl(".st configure -text Small")`);
  await settle();
  expect("an element is at the place of its widget in a scaled page", await over());
  await value(`document.getElementById("app").style.transform = ""; tcl(".st configure -text Ready")`);
  await settle();

  // 2. The elements stay.
  await value(`window.keep = [".ok", ".vol", ".l", ".nb.a.in", ".e"].map(at); window.row = at(".l").children[1]`);
  await tcl(`.ok configure -text Save; set vol 55; .l insert 0 acorn; .l delete 0; label .new -text New; place .new -x 0 -y 0; lower .new`);
  await settle();
  ax = await axTree();
  same("a change shows in the tree", [ax[".ok"].name, ax[".vol"].value], ["Save", 55]);
  expect("the elements stay at a change", await value(`[".ok", ".vol", ".l", ".nb.a.in", ".e"].every((p, i) => at(p) === keep[i] && keep[i].isConnected) && at(".l").children[1] === row`));
  await tcl("destroy .new .ck");
  await settle();
  expect("the element of a destroyed widget goes away", await value(`at(".ck") === null && at(".new") === null && at(".ok") === keep[0]`));

  // 3. The focus.
  await value(`document.getElementById("before").focus()`);
  await tcl("focus -force .r1");
  await settle();
  same("a change of the ztk focus leaves the focus of the page outside the app", await active(), "before");
  await key("Tab", 9);
  same("Tab of the page goes to the first widget", [await active(), await tcl("focus")], [".ok", ".ok"]);
  ax = await axTree();
  same("the accessibility tree has the focus on it", ax[".ok"].focused, true);
  await tcl("focus .r1");
  await settle();
  await tcl("focus .ok");
  await settle();
  same("the focus of the page follows ztk", await active(), ".ok");
  await key(" ", 32, { text: " " });
  same("Space presses the button", await tcl("set ::n"), "1");
  await key("Tab", 9);
  same("Tab of ztk moves the focus of the page", await active(), await tcl("focus"));
  await value(`at(".l").focus()`);
  await settle();
  same("the focus of a screen reader moves the ztk focus", await tcl("focus"), ".l");
  await key("ArrowDown", 40);
  ax = await axTree();
  const row = await value(`document.getElementById(at(".l").getAttribute("aria-activedescendant"))?.textContent`);
  same("the active row is the active descendant", row, await tcl(".l get active"));
  same("the row is selected", ax[`.l#${await tcl(".l index active")}`]?.selected, true);
  await tcl("bind .cv <Key> {append ::keys %A}; set ::keys {}; focus .cv");
  await settle();
  same("a canvas leaves the focus on the text area", await value("document.activeElement === document.querySelector('textarea')"), true);
  await key("q", 81, { text: "q" });
  same("a canvas gets the keys", await tcl("set ::keys"), "q");

  // 4. The text fields.
  await tcl("focus .e; .e selection clear; .e icursor end");
  await settle();
  same("the field has the focus, the text, and the caret", await value(`[document.activeElement === at(".e"), at(".e").value, at(".e").selectionStart]`), [true, "ab", 2]);
  await key("c", 67, { text: "c" });
  same("a typed character goes to the widget and to the field", [await tcl(".e get"), await value(`at(".e").value`)], ["abc", "abc"]);
  await tcl(".e selection range 1 3; .e icursor 3");
  await settle();
  same("the field has the selection", await value(`[at(".e").selectionStart, at(".e").selectionEnd]`), [1, 3]);
  await key("Backspace", 8);
  same("Backspace deletes the selection", [await tcl(".e get"), await value(`at(".e").value`)], ["a", "a"]);
  await send("Input.imeSetComposition", { text: "にほん", selectionStart: 3, selectionEnd: 3 });
  await settle();
  same("a composition is not in the widget", await tcl(".e get"), "a");
  const place = await value(`(() => {
    const f = at(".e").getBoundingClientRect(), c = app.canvas.getBoundingClientRect();
    const [bx, by] = tcl(".e bbox insert").split(" ").map(Number);
    return [f.left - c.left - Number(tcl("winfo rootx .e")) - bx, f.top - c.top - Number(tcl("winfo rooty .e")) - by].map(Math.abs);
  })()`);
  expect("the field is at the insert cursor, for the candidates", place[1] <= 2 && place[0] <= 80, place);
  await send("Input.insertText", { text: "日本" });
  await settle();
  same("the commit goes to the widget", [await tcl(".e get"), await value(`at(".e").value`)], ["a日本", "a日本"]);
  // An input method that takes the word before the caret back.
  await tcl(".e delete 0 end; .e insert 0 {say helo}; .e icursor end");
  await settle();
  await send("Input.imeSetComposition", { text: "hello", selectionStart: 5, selectionEnd: 5, replacementStart: 4, replacementEnd: 8 });
  await settle();
  await send("Input.insertText", { text: "hello" });
  await settle();
  same("a composition over a word replaces it", [await tcl(".e get"), await value(`at(".e").value`)], ["say hello", "say hello"]);
  // A change of the browser with no key, as dictation makes it.
  await value(`(() => { const f = at(".e"); f.value = "say \u{1f600} hello"; f.dispatchEvent(new InputEvent("input", { bubbles: true, inputType: "insertReplacementText" })); })()`);
  await settle();
  same("a change of the browser changes the widget", await tcl(".e get"), "say \u{1f600} hello");
  await tcl(".e icursor 5");
  await settle();
  same("the caret counts characters", await value(`at(".e").selectionStart`), 6);
  await tcl(".e configure -state disabled");
  await settle();
  ax = await axTree();
  same("a disabled field is disabled", ax[".e"].disabled, true);
  await tcl("focus .x; .x mark set insert 2.0");
  await settle();
  same("the text has its lines and its caret", await value(`[document.activeElement.tagName, at(".x").value, at(".x").selectionStart]`), ["TEXTAREA", "one\ntwo", 4]);
  await key("Enter", 13, { text: "\r" });
  same("Return makes one new line", await tcl(".x get 1.0 end-1c"), "one\n\ntwo");
  await tcl("focus .p");
  await settle();
  await key("x", 88, { text: "x" });
  same("a password field has dots", [await tcl(".p get"), await value(`[at(".p").type, at(".p").value]`)], ["secretx", ["password", "•".repeat(7)]]);

  // 5. The actions.
  await value(`at(".ok").click()`);
  await settle();
  same("a click on the element presses the button", await tcl("set ::n"), "2");
  await value(`at(".l").children[2].click()`);
  await settle();
  same("a click on a row selects it", await tcl(".l curselection"), "2");
  await value(`at(".nb").children[1].click()`);
  await settle();
  same("a click on a tab selects it", await tcl(".nb select"), ".nb.b");
  await value(`at(".c").click()`);
  await settle();
  await key("ArrowDown", 40);
  ax = await axTree();
  same("the list of the combobox opens", [ax[".c"].expanded, ax[".c list"]?.role, ax[".c list#1"]?.name], [true, "listbox", "green"]);
  await value(`at(".c list").children[2].click()`);
  await settle();
  same("a click on its row selects it", [await tcl(".c get"), (await axTree())[".c"].expanded], ["blue", false]);
  await tcl("focus .ok");
  await value(`at(${JSON.stringify(bar)}).children[1].click()`);
  await settle();
  same("a click on an entry of the menu bar opens its menu", Object.values(await axTree()).filter((n) => n.role === "menuitem").map((n) => n.name).includes("Copy"), true);
  await key("Escape", 27);
  await key("F10", 121);
  ax = await axTree();
  const file = Object.entries(ax).find(([, n]) => n.role === "menu")?.[0];
  same("F10 opens a menu with the focus", [await active(), ax[`${file}#0`]?.name, ax[`${file}#1`]?.role, ax[`${file}#1`]?.checked], [file, "Open", "menuitemcheckbox", "true"]);
  await value(`at(${JSON.stringify(file)}).children[0].click()`);
  await settle();
  same("a click on a menu entry runs it", await tcl("set ::did"), "open");
  same("the focus goes back to the widget", await active(), ".ok");
  // A command that waits for a dialog.
  await tcl(`.ok configure -command {set ::did [tk_messageBox -message "Sure?" -type yesno -title Question]}`);
  await value(`at(".ok").click()`);
  await wait(600);
  ax = await axTree();
  const dialog = Object.entries(ax).find(([, n]) => n.role === "dialog");
  same("a dialog has its title", dialog?.[1].name, "Question");
  const yes = Object.entries(ax).find(([p, n]) => n.role === "button" && p.startsWith(dialog?.[0] ?? "?") && /yes/i.test(n.name));
  await value(`at(${JSON.stringify(yes?.[0] ?? "")})?.click()`);
  await wait(600);
  same("its button ends the wait", await tcl("set ::did"), "yes");

  // 6. The end.
  await value("app.destroy()");
  await wait(100);
  same("destroy() leaves no element", await value(`[document.querySelectorAll("[data-ztk-aria], [data-path], [data-ztk-live], textarea").length, document.querySelectorAll("*").length - window.children0]`), [0, 0]);

  // 7. Two apps with a link between them.
  await value(`(async () => {
    document.getElementById("app").outerHTML = '<div id="one" style="width:500px;height:500px"></div><a id="link" href="#x">Link</a><div id="two" style="width:300px;height:120px"></div>';
    const mount = (id, script) => ztk.mount(document.getElementById(id), { size: "fill", renderer: "cpu", script });
    window.app = await mount("one", "button .x -text X -command {incr ::n}; set n 0; entry .y; button .z -text Z; pack .x .y .z");
    window.two = await mount("two", "entry .p; button .q -text Q; pack .p .q");
    window.ready = 2;
  })()`);
  const tab = async (shift) => {
    const k = { key: "Tab", code: "Tab", windowsVirtualKeyCode: 9, modifiers: shift ? 8 : 0 };
    await send("Input.dispatchKeyEvent", { type: "rawKeyDown", ...k });
    await send("Input.dispatchKeyEvent", { type: "keyUp", ...k });
    await wait(150);
    return active();
  };
  const walk = async (n, shift) => { const out = []; for (let i = 0; i < n; i++) out.push(await tab(shift)); return out; };
  const start = async (script, focus) => { await tcl(`foreach w [winfo children .] {destroy $w}; ${script}; update; focus -force ${focus}`); await settle(); await value(`at(${JSON.stringify(focus)})?.focus()`); await settle(); };
  const edit = (path, text) => value(`(() => { const f = at("${path}"); f.focus(); f.value = ${JSON.stringify(text)}; f.dispatchEvent(new InputEvent("input", { bubbles: true, inputType: "insertReplacementText" })); })()`);
  await settle();
  await value(`document.getElementById("before").focus()`);
  same("Tab goes through both apps and the link, and out", await walk(7), [".x", ".y", ".z", "link", ".p", ".q", "after"]);
  await value(`document.getElementById("after").focus()`);
  same("Shift-Tab goes the same way back", await walk(7, true), [".q", ".p", "link", ".z", ".y", ".x", "before"]);

  // A grab.
  await start("button .x -text X -command {incr ::n}; entry .y; pack .x .y; toplevel .d; entry .d.e; button .d.k -text K; pack .d.e .d.k; set ::n 0; grab .d", ".d.e");
  same("Tab stays in a dialog with a grab", await walk(3), [".d.k", ".d.e", ".d.k"]);
  await value(`at(".x").click()`);
  await settle();
  await value(`at(".y").focus()`);
  await settle();
  same("a grab keeps a click and the focus of a screen reader away", [await tcl("set ::n"), await tcl("focus"), await active()], ["0", ".d.k", ".d.k"]);

  // An app that takes the key itself keeps it, and a disabled text does not.
  await start("text .t -width 20 -height 2; text .u -width 20 -height 2 -state disabled; button .z -text Z; pack .t .u .z", ".t");
  await tab();
  same("Tab types a tab in a text", [await tcl(".t get 1.0 end-1c"), await active()], ["\t", ".t"]);
  same("Shift-Tab leaves a text", await tab(true), "before");
  await tcl("focus -force .u");
  await value(`at(".u").focus()`);
  await settle();
  same("Tab in a disabled text goes on", await tab(), ".z");

  // A composition whose widget goes away, or loses the focus.
  await start("entry .v; entry .y; pack .v .y", ".y");
  await send("Input.imeSetComposition", { text: "ni", selectionStart: 2, selectionEnd: 2 });
  await settle();
  await tcl("destroy .y; focus .v");
  await settle();
  for (const c of "abc") await key(c, c.toUpperCase().charCodeAt(0), { text: c });
  same("typing goes on after an entry is destroyed in a composition", [await tcl(".v get"), await value(`at(".v").value`)], ["abc", "abc"]);
  await start("entry .y; entry .w; pack .y .w", ".y");
  await send("Input.imeSetComposition", { text: "ni", selectionStart: 2, selectionEnd: 2 });
  await settle();
  await tcl("focus .w");
  await settle();
  await key("c", 67, { text: "c" });
  same("a composition stays in its entry when a script moves the focus", [await tcl(".y get"), await tcl(".w get")], ["ni", "c"]);

  // A composition whose element moves, or whose field changes its type.
  for (const [what, script] of [["the entry goes down", "lower .y"], ["the entry goes up", "raise .y"], ["a sibling goes up", "raise .x"], ["its frame moves", "raise .f; lower .v"], ["a sibling is new", "button .n -text N; place .n; lower .n"], ["-show goes on", ".y configure -show *"], ["-show goes off", ".y configure -show {}"]]) {
    const y = what.includes("frame") ? ".f.y" : ".y";
    await start(`button .x -text X; entry .y; entry .v; frame .f; entry .f.y; ${what.includes("off") ? ".y configure -show *;" : ""} pack .x .y .v .f .f.y`, y);
    await send("Input.imeSetComposition", { text: "ni", selectionStart: 2, selectionEnd: 2 });
    await settle();
    await tcl(script);
    await settle();
    const kept = what.startsWith("-show") ? null : await value(`document.activeElement === at("${y}")`);
    await send("Input.insertText", { text: "NI" });
    await settle();
    const got = await tcl(`${y} get`);
    await tcl("focus .v");
    await settle();
    for (const c of "abc") await key(c, c.toUpperCase().charCodeAt(0), { text: c });
    same(`typing goes on when ${what} in a composition`, [kept, got, await tcl(".v get"), await value(`[...at(".v").parentNode.children].filter((e) => e.dataset.path).map((e) => e.dataset.path).join()`)],
      [kept === null ? null : true, "NI", "abc", await tcl(`join [lmap w [winfo children .] {if {[winfo ismapped $w]} {set w} else continue}] ,`)]);
  }

  // The line breaks that a field does not show stay.
  await start('entry .e; .e insert 0 "a\\nhello world"; .e icursor 7; text .t -width 20 -height 4; .t insert end "l1\\r\\nl2\\r\\nhello world\\r\\nend"; .t mark set insert 3.5; pack .e .t', ".e");
  await value(`document.execCommand("delete")`);
  await settle();
  same("a delete in an entry with a line break", await tcl(".e get"), "a\nhell world");
  await tcl("focus .t");
  await settle();
  await value(`document.execCommand("delete")`);
  await settle();
  same("a delete in a text with CR LF", await tcl(".t get 1.0 end-1c"), "l1\r\nl2\r\nhell world\r\nend");
  // Random texts and edits: the widget has the text that the browser made.
  const parts = ["\r", "\n", "\r\n", "\t", " ", "word", "x", "\u{1f600}", "e\u0301", "\u65e5"];
  let seed = 7;
  const rnd = (n) => { seed = (seed * 1103515245 + 12345) & 0x7fffffff; return (seed >> 8) % n; };
  const wrong = [];
  for (let i = 0; i < 60; i++) {
    const w = i % 2 ? ".t" : ".e";
    const text = Array.from({ length: 1 + rnd(12) }, () => parts[rnd(parts.length)]).join("");
    const at = rnd([...text].length + 1);
    const hex = [...text].map((c) => `\\U${c.codePointAt(0).toString(16).padStart(8, "0")}`).join("");
    await tcl(w === ".e" ? `focus .e; .e delete 0 end; .e insert 0 "${hex}"; .e icursor ${at}` : `focus .t; .t delete 1.0 end; .t insert end "${hex}"; .t mark set insert "1.0 + ${at} chars"`);
    await settle();
    const act = ["delete", "forwardDelete", "insert"][rnd(3)];
    const want = await value(`(() => {
      const f = document.activeElement; let made = f.value;
      if (${JSON.stringify(act)} === "insert") { const s = f.selectionStart; f.value = made = f.value.slice(0, s) + "Q" + f.value.slice(s); f.dispatchEvent(new InputEvent("input", { bubbles: true, inputType: "insertReplacementText" })); return made; }
      const see = () => { made = f.value; };
      document.addEventListener("input", see, { capture: true, once: true });
      document.execCommand(${JSON.stringify(act)});
      document.removeEventListener("input", see, true);
      return made;
    })()`);
    await settle();
    const got = await tcl(w === ".e" ? ".e get" : ".t get 1.0 end-1c");
    const shown = w === ".t" ? got.replace(/\r\n?/g, "\n") : got.replace(/[\r\n]/g, "");
    const lost = (text.match(/[\r\n]/g) ?? []).length - (got.match(/[\r\n]/g) ?? []).length;
    if (shown !== want || lost > (w === ".e" ? 0 : 2) || (await value("document.activeElement.value")) !== want) wrong.push({ w, act, text, at, want, got });
  }
  same("60 random edits of a field with line breaks, emoji, and marks", wrong, []);

  // The common binding for a text without tabs leaves the app too.
  await start("entry .e; text .t -width 20 -height 2; bind .t <Tab> {focus [tk_focusNext %W]; break}; bind .t <Shift-Tab> {focus [tk_focusPrev %W]; break}; pack .e .t", ".e");
  same("Tab leaves a last text with tk_focusNext", [await tab(), await tab(), await tab(true), await tab(true)], [".t", "link", ".t", ".e"]);
  await start("entry .a; entry .z; bind .z <Tab> {if {[%W get] eq {}} {incr ::ran; break}; focus [tk_focusNext %W]; break}; pack .a .z; set ran 0", ".z");
  same("Tab runs a script that does more than a move", [await tab(), await tcl("set ran")], [".z", "1"]);

  // A replacement is one change.
  await start("entry .v -validate key -validatecommand {expr {![string match *hello* %P]}}; .v insert 0 {say helo}; text .t -width 20 -height 3 -undo 1; .t insert end {one two}; .t edit reset; pack .v .t", ".v");
  await edit(".v", "say hello");
  await settle();
  same("a refused replacement changes nothing", [await tcl(".v get"), await value(`at(".v").value`)], ["say helo", "say helo"]);
  await edit(".v", "say help");
  await settle();
  same("a good replacement is one step of undo", [await tcl(".v get"), await tcl("event generate .v <<Undo>>; .v get")], ["say help", "say helo"]);
  await tcl("focus .t");
  await settle();
  await edit(".t", "one TWO");
  await settle();
  same("one undo takes a replacement in a text back", [await tcl(".t get 1.0 end-1c"), await tcl(".t edit undo; .t get 1.0 end-1c")], ["one TWO", "one two"]);
  same("an old text of the page changes nothing", await value(`(() => {
    const e = new TextEncoder(), x = app.exports, put = (s) => { const b = e.encode(s), p = x.ztk_alloc(b.length); new Uint8Array(x.memory.buffer, p, b.length).set(b); return [p, b.length]; };
    return [Number(x.ztk_a11y_replace(...put(".t"), 0, 3, ...put("two"), ...put("X"))), tcl(".t get 1.0 end-1c")];
  })()`), [0, "one two"]);

  // A line longer than the part of the page, with the cursor far in it.
  await tcl(`.t delete 1.0 end; .t insert end [string repeat abcdefghij 20000]; .t mark set insert 1.150005; .t see insert`);
  await settle();
  same("the field has the part around the cursor", await value(`(() => { const f = at(".t"); return [f.value.length <= 32768, f.value.slice(f.selectionStart - 5, f.selectionStart + 5)]; })()`), [true, "abcdefghij"]);
  await value(`document.execCommand("delete")`);
  await settle();
  same("a delete of the browser takes the character before the cursor", [await tcl(".t get 1.150000 1.150008"), await tcl(".t index insert"), await tcl(".t count -chars 1.0 end-1c")], ["abcdfghi", "1.150004", "199999"]);

  // The rest.
  await start("ttk::treeview .t -height 3 -selectmode none; .t insert {} end -id q -text q; label .l -text L; ztk::accessible .l -role constructor; entry .s -show *; entry .e; pack .t .l .s .e", ".e");
  await value(`at(".t").children[0].click()`);
  await settle();
  same("a click selects no row with -selectmode none", [await tcl(".t selection"), await tcl(".t focus")], ["", "q"]);
  same("an unknown role gives no role", await value(`at(".l").getAttribute("role")`), null);
  same("no password manager fills a field with -show", await value(`[at(".s").autocomplete, at(".e").autocomplete]`), ["new-password", "off"]);
  await value("app.destroy(); two.destroy()");
}
clearTimeout(timer);
// The browser ends all its processes.
await Promise.race([send("Browser.close"), wait(2000)]);
child.kill();
process.exit(ok ? 0 : 1);
