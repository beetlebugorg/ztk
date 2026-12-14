// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// The object ztk of a page of ztk::webview (src/webview/widget.zig). The
// engine adds this script before the scripts of each page. Each message
// to Tcl is one JSON text on the message channel of the engine:
//   {"t":"c","i":ID,"n":NAME,"a":[ARGS]}   ztk.call
//   {"t":"e","n":EVENT,"d":DATA}           ztk.emit
//   {"t":"r","i":ID,"ok":BOOL,"v":VALUE}   the answer of eval and call
//   {"t":"m","m":TYPE}                     a media type that does not play
// Tcl runs ztk._r (an answer of a call), ztk._e (an event), ztk._x (an
// eval), and ztk._f (a call of a function) with the run of the engine.
(() => {
  if (window.ztk && window.ztk._x) return;
  const w = window;
  const send = (m) => {
    const s = JSON.stringify(m);
    if (w.webkit && w.webkit.messageHandlers && w.webkit.messageHandlers.ztk) w.webkit.messageHandlers.ztk.postMessage(s);
    else if (w.chrome && w.chrome.webview) w.chrome.webview.postMessage(s);
    else if (w.ztkAndroid) w.ztkAndroid.post(s);
    else if (w.ztkCef) w.ztkCef(s);
    else if (w.parent !== w) w.parent.postMessage({ ztk: s }, '*');
  };
  let seq = 0;
  const waits = new Map();
  const listeners = new Map();
  const answer = (id, ok, v) => {
    try { send({ t: 'r', i: id, ok, v: v === undefined ? null : v }); }
    catch (e) { send({ t: 'r', i: id, ok, v: String(v) }); }
  };
  const fail = (id, e) => answer(id, false, e && e.message !== undefined ? String(e.message) : String(e));
  const run = (id, fn) => {
    let v;
    try { v = fn(); } catch (e) { fail(id, e); return; }
    if (v && typeof v.then === 'function') v.then((x) => answer(id, true, x), (e) => fail(id, e));
    else answer(id, true, v);
  };
  w.ztk = {
    call(name, ...args) {
      return new Promise((resolve, reject) => {
        const id = ++seq;
        waits.set(id, [resolve, reject]);
        send({ t: 'c', i: id, n: String(name), a: args });
      });
    },
    emit(event, data) { send({ t: 'e', n: String(event), d: data === undefined ? null : data }); },
    on(event, fn) {
      const list = listeners.get(event) || [];
      list.push(fn);
      listeners.set(event, list);
    },
    off(event, fn) {
      const list = listeners.get(event) || [];
      const i = list.indexOf(fn);
      if (i >= 0) list.splice(i, 1);
    },
    _r(id, ok, v, code) {
      const p = waits.get(id);
      if (!p) return;
      waits.delete(id);
      if (ok) p[0](v);
      else { const e = new Error(v); e.code = code; p[1](e); }
    },
    _e(event, data) {
      for (const fn of (listeners.get(event) || []).slice()) {
        try { fn(data); } catch (e) { console.error(e); }
      }
    },
    _x(id, src) { run(id, () => (0, eval)(src)); },
    _f(id, path, args) {
      run(id, () => {
        let self = w, f = w;
        for (const part of path.split('.')) { self = f; f = f == null ? undefined : f[part]; }
        if (typeof f !== 'function') throw new TypeError(path + ' is not a function');
        return f.apply(self, args);
      });
    },
  };
  // A media type of H.264, H.265, or AAC that the engine does not play
  // (ztk#1900): an empty answer of canPlayType or isTypeSupported, or a
  // <video> or <audio> whose source does not play. Each type goes to
  // Tcl once for each page.
  const patented = /avc1|avc3|hvc1|hev1|mp4a|^video\/mp4|^audio\/mp4|^audio\/aac|^audio\/x-m4a/i;
  const told = new Set();
  const tell = (type) => {
    type = String(type || '');
    if (!patented.test(type) || told.has(type)) return;
    told.add(type);
    send({ t: 'm', m: type });
  };
  const media = w.HTMLMediaElement && w.HTMLMediaElement.prototype;
  if (media && media.canPlayType) {
    const canPlay = media.canPlayType;
    media.canPlayType = function (type) {
      const r = canPlay.call(this, type);
      if (r === '') tell(type);
      return r;
    };
  }
  if (w.MediaSource && w.MediaSource.isTypeSupported) {
    const supported = w.MediaSource.isTypeSupported.bind(w.MediaSource);
    w.MediaSource.isTypeSupported = (type) => {
      const r = supported(type);
      if (!r) tell(type);
      return r;
    };
  }
  const byName = { mp4: 'video/mp4', m4v: 'video/mp4', m4a: 'audio/mp4', aac: 'audio/aac', mov: 'video/mp4' };
  w.addEventListener('error', (e) => {
    const el = e.target;
    const src = el && el.tagName === 'SOURCE' ? el : null;
    const player = src ? src.parentElement : el;
    if (!media || !(player instanceof w.HTMLMediaElement)) return;
    if (player.error && player.error.code !== 4 && !src) return;
    const url = (src || player).src || player.currentSrc || '';
    const ext = (url.split(/[?#]/)[0].split('.').pop() || '').toLowerCase();
    // A missing file gives the same error: only a type that the engine
    // does not play counts.
    const type = (src && src.type) || byName[ext] || '';
    if (type && media.canPlayType.call(player, type) === '') tell(type);
  }, true);
  // An iframe of the web build (src/webview/web.zig) sets __ztkWeb: the
  // parent sends each script of Tcl with postMessage, and the title of
  // the page goes to the parent at each change.
  if (w.__ztkWeb && w.parent !== w) {
    w.addEventListener('message', (e) => {
      if (e.source === w.parent && e.data && typeof e.data.ztkRun === 'string') (0, eval)(e.data.ztkRun);
    });
    let shown = null;
    const title = () => {
      if (document.title === shown) return;
      shown = document.title;
      w.parent.postMessage({ ztkTitle: shown }, '*');
    };
    new MutationObserver(title).observe(document, { subtree: true, childList: true, characterData: true });
    w.addEventListener('DOMContentLoaded', title);
  }
})();
