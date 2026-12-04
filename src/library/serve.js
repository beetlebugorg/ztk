// The script of a page of `ztk serve` (src/serve/server.zig). The page
// is the HTML of the widget tree; this script makes it live. It opens a
// WebSocket to /ws on the same host, sends the events of the user with
// the path of the widget (the id of its element), and applies the ops
// that the server sends back: the inner HTML of an element, the value of
// an input, a flag (checked, disabled, readonly), the style attribute,
// the title, or the HTML of the whole tree. The server escapes each text
// that it puts in HTML. The page holds no Tcl and no data of the app.
//
// The root element gets data-ztk="open" when the socket opens and
// "closed" when it closes, and data-ztk-ops counts the ops applied, so a
// test can wait for them.
//
// SPDX-License-Identifier: BSD-2-Clause

(() => {
  "use strict";
  const root = document.documentElement;
  let applied = 0;
  const ws = new WebSocket(`${location.protocol === "https:" ? "wss" : "ws"}://${location.host}/ws`);

  const send = (e, w, v) => {
    if (ws.readyState !== WebSocket.OPEN) return;
    ws.send(JSON.stringify(v === undefined ? { e, w, v: "" } : { e, w, v }));
  };
  // The path of the widget of an element: its id up to the first colon.
  const pathOf = (el) => (el && el.id && el.id[0] === "." ? el.id.split(":")[0] : null);

  document.addEventListener("click", (ev) => {
    const el = ev.target.closest ? ev.target.closest("button[id], input[type=checkbox][id], input[type=radio][id]") : null;
    const w = pathOf(el);
    if (w) send("click", w);
  });
  document.addEventListener("input", (ev) => {
    const el = ev.target;
    if (el.tagName === "INPUT" && (el.type === "text" || el.type === "password")) {
      const w = pathOf(el);
      if (w) send("input", w, el.value);
    }
  });

  const apply = (op) => {
    if (op.op === "title") {
      document.title = op.v;
      return;
    }
    if (op.op === "html") {
      const el = document.getElementById(op.id);
      if (el) el.outerHTML = op.v;
      return;
    }
    const el = document.getElementById(op.id);
    if (!el) return;
    switch (op.op) {
      case "inner":
        el.innerHTML = op.v;
        break;
      case "value":
        // The text that the user types stays while the input has the focus.
        if (el.value !== op.v && document.activeElement !== el) el.value = op.v;
        break;
      case "flag":
        el[op.name === "readonly" ? "readOnly" : op.name] = op.v;
        break;
      case "attr":
        el.setAttribute(op.name, op.v);
        break;
    }
  };

  ws.addEventListener("open", () => { root.dataset.ztk = "open"; });
  ws.addEventListener("close", () => { root.dataset.ztk = "closed"; });
  ws.addEventListener("message", (ev) => {
    let ops;
    try { ops = JSON.parse(ev.data); } catch { return; }
    if (!Array.isArray(ops)) return;
    for (const op of ops) apply(op);
    applied += ops.length;
    root.dataset.ztkOps = String(applied);
  });
})();
