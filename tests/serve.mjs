// SPDX-License-Identifier: BSD-2-Clause
// Checks `ztk serve` (src/serve/server.zig) in a headless Chromium: it
// starts `ztk serve --listen 127.0.0.1:0 tests/serve/form.tcl`, opens the
// page, and checks:
//
// 1. The page is HTML elements: a <button>, an <input>, a check box, two
//    radio buttons, the grid of the frame, the title, and the letter of
//    -underline, before any script runs.
// 2. The WebSocket opens, and a timer of the script patches a label.
// 3. Typed text reaches the -textvariable of the entry (the script
//    prints each change), a click on the button runs -command, and the
//    label of its -textvariable shows the new text.
// 4. A click on the check box and on a radio button sets their
//    variables, and a click on a disabled button runs nothing.
// 5. The server refuses a request with another Host (421) and a
//    WebSocket with another Origin (403).
//
// Use: node tests/serve.mjs <browser> <ztk> <profile dir>
import { spawn } from "node:child_process";
import net from "node:net";
import path from "node:path";

const [browser, ztk, profile] = process.argv.slice(2);
const root = path.resolve(path.dirname(new URL(import.meta.url).pathname), "..");
let ok = true;
const expect = (what, good, got) => {
  console.log(`${good ? "ok" : "FAIL"}: ${what}${good ? "" : `: ${JSON.stringify(got)}`}`);
  ok &&= good;
};
const wait = (ms) => new Promise((res) => setTimeout(res, ms));

// The server and the lines of its script.
const server = spawn(ztk, ["serve", "--listen", "127.0.0.1:0", path.join(root, "tests/serve/form.tcl")], { stdio: ["ignore", "pipe", "pipe"] });
const vars = {};
let out = "";
let port = 0;
server.stdout.on("data", (d) => {
  out += d.toString();
  let nl;
  while ((nl = out.indexOf("\n")) >= 0) {
    const line = out.slice(0, nl);
    out = out.slice(nl + 1);
    const m = /^var (\w+)=(.*)$/.exec(line);
    if (m) vars[m[1]] = m[2];
  }
});
server.stderr.on("data", (d) => {
  const m = /ztk serve: http:\/\/127\.0\.0\.1:(\d+)\//.exec(d.toString());
  if (m) port = Number(m[1]);
  else process.stderr.write(d);
});
for (let i = 0; i < 100 && !port; i++) await wait(100);
if (!port) {
  console.log("FAIL: ztk serve printed no address");
  server.kill();
  process.exit(1);
}

const child = spawn(browser, [
  "--headless=new", "--no-sandbox", "--remote-debugging-pipe", `--user-data-dir=${profile}`,
  "--no-first-run", "--no-default-browser-check", "--no-proxy-server", "about:blank",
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
  toBrowser.write(JSON.stringify({ id, method, params, ...(session ? { sessionId: session } : {}) }) + "\0");
});
const value = async (expression) => {
  const r = (await send("Runtime.evaluate", { expression, returnByValue: true, awaitPromise: true })).result;
  if (r?.exceptionDetails) console.log(`error: ${r.exceptionDetails.exception?.description ?? r.exceptionDetails.text}`.split("\n")[0]);
  return r?.result?.value;
};
const until = async (expression, ms = 5000) => {
  let v;
  for (let t = 0; t < ms && !(v = await value(expression)); t += 50) await wait(50);
  return v;
};
const varIs = async (name, want, ms = 5000) => {
  for (let t = 0; t < ms && vars[name] !== want; t += 50) await wait(50);
  return vars[name];
};
const click = async (selector) => {
  const box = await value(`(() => { const r = document.querySelector(${JSON.stringify(selector)}).getBoundingClientRect(); return [r.left + r.width / 2, r.top + r.height / 2]; })()`);
  for (const type of ["mousePressed", "mouseReleased"]) {
    await send("Input.dispatchMouseEvent", { type, x: box[0], y: box[1], button: "left", clickCount: 1 });
  }
};
const timer = setTimeout(() => { console.log("FAIL: the test did not end in time"); child.kill(); server.kill(); process.exit(1); }, 60000);

const { result: { targetId } } = await send("Target.createTarget", { url: "about:blank" });
session = (await send("Target.attachToTarget", { targetId, flatten: true })).result.sessionId;
await send("Emulation.setDeviceMetricsOverride", { width: 600, height: 400, deviceScaleFactor: 1, mobile: false });

// 1. The HTML of the page, with no script.
await send("Emulation.setScriptExecutionDisabled", { value: true });
await send("Page.navigate", { url: `http://127.0.0.1:${port}/` });
await until("document.readyState === 'complete'");
const shape = await value(`({
  title: document.title,
  button: document.getElementById(".f.b")?.tagName,
  entry: document.getElementById(".f.e")?.type,
  check: document.getElementById(".f.c:in")?.checked,
  radio: [document.getElementById(".f.r1:in")?.checked, document.getElementById(".f.r2:in")?.checked],
  off: document.getElementById(".f.off")?.disabled,
  grid: getComputedStyle(document.getElementById(".f")).display,
  columns: getComputedStyle(document.getElementById(".f")).gridTemplateColumns.split(" ").length,
  underline: document.getElementById(".f.l")?.innerHTML,
  label: document.getElementById(".f.m")?.textContent,
  open: document.documentElement.dataset.ztk ?? null,
})`);
expect("the page has the title of the app", shape.title === "Sign in", shape.title);
expect("a ttk::button is a <button>, and a disabled one is disabled", shape.button === "BUTTON" && shape.off === true, shape);
expect("a ttk::entry is a text input", shape.entry === "text", shape.entry);
expect("the check box and the radio buttons show their variables", shape.check === true && shape.radio[0] === true && shape.radio[1] === false, shape);
expect("the grid of the frame is a CSS grid of two columns", shape.grid === "grid" && shape.columns === 2, shape);
expect("the -underline letter is in <u>", shape.underline === "<u>N</u>ame:", shape.underline);
expect("with no script, no socket opens", shape.open === null, shape.open);

// 2. With the script.
await send("Emulation.setScriptExecutionDisabled", { value: false });
await send("Page.navigate", { url: `http://127.0.0.1:${port}/` });
expect("the WebSocket opens", await until("document.documentElement.dataset.ztk === 'open'"), null);
expect("a timer of the script patches the label", await until("document.getElementById('.f.m').textContent === 'Ready'"), await value("document.getElementById('.f.m').textContent"));

// 3. Typing and a click.
await click("#\\.f\\.e");
await send("Input.insertText", { text: "Ada" });
expect("typed text sets the -textvariable", (await varIs("name", "Ada")) === "Ada", vars.name);
await click("#\\.f\\.b");
expect("a click runs -command", (await varIs("clicks", "1")) === "1", vars.clicks);
const shown = await until("document.getElementById('.f.m').textContent === 'Hello, Ada (basic)' && 'yes'");
expect("the label of -textvariable shows the new text", shown === "yes", await value("document.getElementById('.f.m').textContent"));

// 4. The check box, a radio button, and a disabled button.
await click("#\\.f\\.c\\:in");
expect("a click on the check box sets its variable", (await varIs("remember", "0")) === "0", vars.remember);
await click("#\\.f\\.r2\\:in");
expect("a click on a radio button sets its variable", (await varIs("plan", "pro")) === "pro", vars.plan);
const radio = await until("document.getElementById('.f.r2:in').checked && !document.getElementById('.f.r1:in').checked && 'yes'");
expect("the radio buttons show the new value", radio === "yes", radio);
await value(`document.getElementById(".f.off").disabled = false`);
await click("#\\.f\\.off");
await click("#\\.f\\.b");
expect("a disabled button runs nothing", (await varIs("clicks", "2")) === "2", vars.clicks);

// 5. Host and Origin.
const raw = (head) => new Promise((res) => {
  const s = net.connect(port, "127.0.0.1", () => s.write(head));
  let got = "";
  s.on("data", (d) => { got += d.toString(); });
  s.on("close", () => res(got.split("\r\n")[0]));
  s.on("error", () => res(""));
  setTimeout(() => { s.destroy(); res(got.split("\r\n")[0]); }, 2000);
});
const host = await raw("GET / HTTP/1.1\r\nHost: example.com\r\n\r\n");
expect("a request with another Host gets 421", host.includes(" 421 "), host);
const origin = await raw(`GET /ws HTTP/1.1\r\nHost: 127.0.0.1:${port}\r\nOrigin: http://example.com\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n`);
expect("a WebSocket from another Origin gets 403", origin.includes(" 403 "), origin);

clearTimeout(timer);
// The browser ends before the profile folder goes.
const gone = new Promise((res) => child.on("exit", res));
child.kill();
await Promise.race([gone, wait(5000)]);
server.kill();
console.log(ok ? "serve: all checks pass" : "serve: FAIL");
process.exit(ok ? 0 : 1);
