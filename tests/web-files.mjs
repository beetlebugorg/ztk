// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// Checks the files in memory of the web build (ztk#902) in a headless
// Chromium, through the DevTools protocol on a pipe. On a page of
// zig-out/web it mounts apps with ztk.js:
//
// 1. With no `allow`, a script has no open, file, or glob.
// 2. With `allow: ["file"]`, `tk appdata` is /appdata, and a file that
//    the script writes there is saved in IndexedDB.
// 3. After a load of the page again, a new app reads the saved file, and
//    a delete removes it from IndexedDB.
// 4. tk_getOpenFile opens the picker of the browser with the patterns of
//    -filetypes, and gives the path in /picked of the file of the reader.
// 5. tk_getSaveFile gives a path in /downloads. In a page with no
//    showSaveFilePicker, the close of the file downloads it.
// 6. tk_chooseDirectory opens a picker of a folder, and gives the path
//    of the folder in /picked, with each file of the folder.
// 7. With a showSaveFilePicker of the test, tk_getSaveFile gives the
//    name to the dialog, and the close writes the file of the dialog.
//    A cancel of the dialog gives an empty string.
//
// Use: node tests/web-files.mjs <browser> <profile dir> <url of a page of zig-out/web> <file to pick> <download dir> [flag ...]
// The folder of 6 is the folder `folder` beside the file to pick, with
// the files a.txt and sub/b.txt.
import { spawn } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";

const [browser, profile, url, pickFile, downloads, ...flags] = process.argv.slice(2);
const child = spawn(browser, [
  "--headless=new", "--no-sandbox", "--remote-debugging-pipe", `--user-data-dir=${profile}`,
  "--no-first-run", "--no-default-browser-check", ...flags, "about:blank",
], { stdio: ["ignore", "ignore", "ignore", "pipe", "pipe"] });
const toBrowser = child.stdio[3];
let nextId = 1;
const waiting = new Map();
const events = [];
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
    } else if (msg.method) events.push(msg);
  }
});
let session;
const send = (method, params = {}, own = false) => new Promise((res) => {
  const id = nextId++;
  waiting.set(id, res);
  toBrowser.write(JSON.stringify({ id, method, params, ...(session && !own ? { sessionId: session } : {}) }) + "\0");
});
const value = async (expression) => {
  const r = await send("Runtime.evaluate", { expression, returnByValue: true, awaitPromise: true, userGesture: true });
  if (r.result?.exceptionDetails) return { error: r.result.exceptionDetails.exception?.description ?? r.result.exceptionDetails.text };
  return r.result?.result?.value;
};
const wait = (ms) => new Promise((res) => setTimeout(res, ms));
const timer = setTimeout(() => { console.log("FAIL: the test did not end in time"); child.kill(); process.exit(1); }, 120000);
let ok = true;
const expect = (what, good, got) => {
  console.log(`${good ? "ok" : "FAIL"}: ${what}${good ? "" : `: ${JSON.stringify(got)}`}`);
  ok &&= good;
};

const { result: { targetId } } = await send("Target.createTarget", { url: "about:blank" });
session = (await send("Target.attachToTarget", { targetId, flatten: true })).result.sessionId;
await send("Page.enable");
await send("Page.setInterceptFileChooserDialog", { enabled: true });
await send("Browser.setDownloadBehavior", { behavior: "allow", downloadPath: downloads, eventsEnabled: true }, true);
const load = async () => {
  await send("Page.navigate", { url });
  for (let i = 0; i < 100 && (await value("document.readyState")) !== "complete"; i++) await wait(100);
};
// Mounts an app on a new element and keeps it as window.app.
const mount = (options) => value(`import("./ztk.js").then(async (z) => {
  const el = document.createElement("div");
  document.body.appendChild(el);
  window.app = await z.mount(el, ${JSON.stringify({ size: [300, 200], storage: "web-files-test", ...options })});
  return "ok";
}).catch((e) => "error: " + e.message)`);
const tcl = (script) => value(`window.app.evalAsync(${JSON.stringify(script)}).then((r) => (r.ok ? "" : "error: ") + r.result)`);
const saved = () => value(`window.app.saved.then(() => new Promise((res) => {
  const req = indexedDB.open("ztk-files", 1);
  req.onsuccess = () => {
    const keys = req.result.transaction("files").objectStore("files").getAllKeys();
    keys.onsuccess = () => res(keys.result.filter((k) => k[0] === "web-files-test").map((k) => k[1]).sort().join(" "));
  };
}))`);

await load();
// 1.
expect("an app mounts", (await mount({})) === "ok", await mount({}));
expect("with no allow, no open, file, or glob", (await tcl("list [info commands open] [info commands file] [info commands glob]")) === "{} {} {}", await tcl("list [info commands open] [info commands file] [info commands glob]"));

// 2.
expect("an app with allow file mounts", (await mount({ allow: ["file"] })) === "ok");
expect("tk appdata is /appdata", (await tcl("tk appdata")) === "/appdata", await tcl("tk appdata"));
const w = await tcl("file mkdir [tk appdata]/notes; set f [open [tk appdata]/notes/a.txt w]; puts -nonewline $f {saved text}; close $f; file exists /appdata/notes/a.txt");
expect("a script writes a file of appdata", w === "1", w);
const keys = await saved();
expect("IndexedDB has the file", keys === "appdata/notes appdata/notes/a.txt", keys);

// 3.
await load();
expect("an app mounts after the load", (await mount({ allow: ["file"] })) === "ok");
const r = await tcl("set f [open /appdata/notes/a.txt]; set d [read $f]; close $f; set d");
expect("the app reads the saved file", r === "saved text", r);
await tcl("file delete -force /appdata/notes");
const k2 = await saved();
expect("a delete removes the files from IndexedDB", k2 === "", k2);

// 4.
events.length = 0;
const picked = value(`window.app.evalAsync("set p [tk_getOpenFile -filetypes {{Text .txt} {Notes .md}}]; set f [open $p]; set d [read $f]; close $f; list $p $d").then((r) => r.result)`);
let chooser = null;
for (let i = 0; i < 100 && !(chooser = events.find((e) => e.method === "Page.fileChooserOpened")); i++) await wait(100);
expect("tk_getOpenFile opens the picker of the browser", chooser != null, events.map((e) => e.method));
if (chooser) {
  await send("DOM.setFileInputFiles", { files: [pickFile], backendNodeId: chooser.params.backendNodeId });
  const got = await picked;
  expect("the path is in /picked, and the script reads the file", got === `/picked/notes.txt {${readFileSync(pickFile, "utf8")}}`, got);
}

// 5.
await value("window.showSaveFilePicker = undefined; 1");
const s = await tcl("set p [tk_getSaveFile -initialfile report -defaultextension .txt]; set f [open $p w]; puts -nonewline $f {the report}; close $f; set p");
expect("tk_getSaveFile gives a path in /downloads", s === "/downloads/report.txt", s);
let file = null;
for (let i = 0; i < 100; i++) {
  const done = events.find((e) => e.method === "Browser.downloadProgress" && e.params.state === "completed");
  if (done) { file = join(downloads, events.find((e) => e.method === "Browser.downloadWillBegin")?.params.suggestedFilename ?? ""); break; }
  await wait(100);
}
expect("the close downloads the file", file != null && existsSync(file) && readFileSync(file, "utf8") === "the report", file);

// 6.
events.length = 0;
const dir = value(`window.app.evalAsync("set d [tk_chooseDirectory]; list $d [lsort [glob -directory $d -tails *]] [file isdirectory $d/sub]").then((r) => r.result)`);
chooser = null;
for (let i = 0; i < 100 && !(chooser = events.find((e) => e.method === "Page.fileChooserOpened")); i++) await wait(100);
expect("tk_chooseDirectory opens a picker", chooser != null, events.map((e) => e.method));
if (chooser) {
  await send("DOM.setFileInputFiles", { files: [join(dirname(pickFile), "folder")], backendNodeId: chooser.params.backendNodeId });
  const got = await dir;
  expect("the folder is in /picked, with its files", got === "/picked/folder {a.txt sub} 1", got);
}

// 7.
await value(`window.showSaveFilePicker = async ({ suggestedName }) => ({
  createWritable: async () => {
    const parts = [];
    return { write: async (d) => parts.push(new TextDecoder().decode(d)), close: async () => { window.savedFile = [suggestedName, parts.join("")]; } };
  },
}); 1`);
const s2 = await tcl("set p [tk_getSaveFile -initialfile notes.txt]; set f [open $p w]; puts -nonewline $f {saved by the dialog}; close $f; set p");
expect("tk_getSaveFile with the dialog gives a path in /downloads", s2 === "/downloads/notes.txt", s2);
let sf = null;
for (let i = 0; i < 50; i++) {
  sf = await value("JSON.stringify(window.savedFile ?? null)");
  if (sf !== "null") break;
  await wait(100);
}
expect("the close writes the file of the dialog", sf === JSON.stringify(["notes.txt", "saved by the dialog"]), sf);
await value(`window.showSaveFilePicker = async () => { throw new DOMException("cancel", "AbortError"); }; 1`);
const s3 = await tcl("tk_getSaveFile -initialfile other.txt");
expect("a cancel of the save dialog gives an empty string", s3 === "", s3);

clearTimeout(timer);
child.kill();
process.exit(ok ? 0 : 1);
