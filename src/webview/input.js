// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// The input of a page of ztk::webview on iOS (src/webview/wk.zig). iOS
// has no API that makes a touch or a key of the system, so the engine
// gives each pointer, wheel, and key event of the widget to this script,
// which makes the DOM events of a browser and does their default action:
// the focus of a field at a press, a click at a release, the scroll of
// the wheel, and the edit of a key in a field. A drag of the left button
// that the page does not cancel pans the page, as a finger does on a
// phone, and gives no click. Coordinates are CSS
// pixels of the viewport. The modifiers are the bits of `Mods` of the
// engine: 1 shift, 4 control, 8 alt, 16 super.
(() => {
  if (window.__ztkIn) return;
  let over = null;
  let down = null;
  let buttons = 0;
  // The pan of a drag: the last point, and whether it moved past the
  // slop, or null when no drag can pan.
  let pan = null;
  const mods = (m) => ({ shiftKey: !!(m & 1), ctrlKey: !!(m & 4), altKey: !!(m & 8), metaKey: !!(m & 16) });
  const at = (x, y) => document.elementFromPoint(x, y) || document.documentElement;
  const fire = (el, Kind, type, init) => el.dispatchEvent(new Kind(type, init));
  const editable = (t) => t && (t.isContentEditable || t.tagName === 'TEXTAREA' ||
    (t.tagName === 'INPUT' && !/^(button|checkbox|radio|submit|reset|file|image|range|color|hidden)$/.test(t.type)));
  const focusable = 'input,textarea,select,button,a[href],[tabindex],[contenteditable=""],[contenteditable=true]';
  const hover = (el, base) => {
    if (el === over) return;
    if (over) {
      fire(over, PointerEvent, 'pointerout', base);
      fire(over, MouseEvent, 'mouseout', base);
    }
    over = el;
    if (el) {
      fire(el, PointerEvent, 'pointerover', base);
      fire(el, MouseEvent, 'mouseover', base);
    }
  };
  // The caret of a field: left, right, the start, or the end.
  const caret = (t, key, shift) => {
    if (typeof t.setSelectionRange === 'function' && t.selectionStart !== null) {
      const len = t.value.length;
      let a = t.selectionStart;
      let b = t.selectionEnd;
      let p;
      if (key === 'ArrowLeft') p = a !== b && !shift ? a : Math.max(0, (shift ? b : a) - 1);
      else if (key === 'ArrowRight') p = a !== b && !shift ? b : Math.min(len, b + 1);
      else if (key === 'Home' || key === 'ArrowUp') p = 0;
      else p = len;
      if (shift) t.setSelectionRange(Math.min(a, p), Math.max(a, p));
      else t.setSelectionRange(p, p);
      return;
    }
    const sel = window.getSelection();
    const dir = key === 'ArrowLeft' || key === 'ArrowUp' || key === 'Home' ? 'backward' : 'forward';
    const unit = key === 'ArrowUp' || key === 'ArrowDown' ? 'line' : key === 'Home' || key === 'End' ? 'lineboundary' : 'character';
    sel.modify(shift ? 'extend' : 'move', dir, unit);
  };
  // Scrolls the nearest box above el that scrolls on that axis, else
  // the page.
  const scrollFrom = (el, dx, dy) => {
    for (let s = el; s && s !== document.body && s !== document.documentElement; s = s.parentElement) {
      const cs = getComputedStyle(s);
      const sy = dy && /(auto|scroll)/.test(cs.overflowY) && s.scrollHeight > s.clientHeight;
      const sx = dx && /(auto|scroll)/.test(cs.overflowX) && s.scrollWidth > s.clientWidth;
      if (sx || sy) {
        s.scrollBy(dx, dy);
        return;
      }
    }
    window.scrollBy(dx, dy);
  };
  // The soft keyboard of ztk shows while a field of the page has the
  // focus: the engine hears of each change (the handler ztkInput).
  let editing = false;
  const tell = () => {
    const on = editable(document.activeElement);
    if (on === editing) return;
    editing = on;
    window.webkit.messageHandlers.ztkInput.postMessage(on ? '1' : '0');
  };
  document.addEventListener('focusin', tell, true);
  document.addEventListener('focusout', () => setTimeout(tell, 0), true);
  window.__ztkIn = {
    // kind: 0 motion, 1 press, 2 release, 3 enter, 4 leave. b: the
    // button of Tk, 1 left, 2 middle, 3 right. n: the count of clicks.
    p(kind, x, y, b, n, m) {
      const btn = b === 2 ? 1 : b === 3 ? 2 : 0;
      const base = Object.assign({ bubbles: true, cancelable: true, composed: true, clientX: x, clientY: y, view: window, button: btn, detail: n, pointerId: 1, pointerType: 'mouse', isPrimary: true }, mods(m));
      if (kind === 4) {
        hover(null, base);
        return;
      }
      const el = at(x, y);
      hover(el, base);
      if (kind === 0 || kind === 3) {
        if (pan && (buttons & 1)) {
          const dx = pan.x - x;
          const dy = pan.y - y;
          if (!pan.moved && Math.hypot(x - pan.x0, y - pan.y0) < 8) return;
          pan.moved = true;
          pan.x = x;
          pan.y = y;
          scrollFrom(pan.el, dx, dy);
          return;
        }
        base.buttons = buttons;
        fire(el, PointerEvent, 'pointermove', base);
        fire(el, MouseEvent, 'mousemove', base);
        return;
      }
      if (kind === 1) {
        buttons |= btn === 0 ? 1 : btn === 2 ? 2 : 4;
        base.buttons = buttons;
        down = el;
        const a = fire(el, PointerEvent, 'pointerdown', base);
        const b2 = fire(el, MouseEvent, 'mousedown', base);
        pan = a && b2 && btn === 0 && !editable(el) ? { el, x, y, x0: x, y0: y, moved: false } : null;
        if (a && b2 && btn === 0) {
          const f = el.closest(focusable);
          if (f) f.focus();
          else if (document.activeElement && document.activeElement !== document.body) document.activeElement.blur();
        }
        return;
      }
      const panned = btn === 0 && pan && pan.moved;
      if (btn === 0) pan = null;
      buttons &= ~(btn === 0 ? 1 : btn === 2 ? 2 : 4);
      base.buttons = buttons;
      fire(el, PointerEvent, 'pointerup', base);
      fire(el, MouseEvent, 'mouseup', base);
      const same = down && (down === el || down.contains(el) || el.contains(down));
      down = null;
      if (!same || panned) return;
      if (btn === 0) {
        fire(el, MouseEvent, 'click', base);
        if (n === 2) fire(el, MouseEvent, 'dblclick', base);
      } else if (btn === 2) {
        fire(el, MouseEvent, 'contextmenu', base);
      }
    },
    // A wheel: dx and dy in CSS pixels, down and right positive. The
    // nearest box that scrolls on that axis scrolls, else the page.
    w(x, y, dx, dy, m) {
      const el = at(x, y);
      const init = Object.assign({ bubbles: true, cancelable: true, composed: true, clientX: x, clientY: y, deltaX: dx, deltaY: dy, deltaMode: 0, view: window }, mods(m));
      if (fire(el, WheelEvent, 'wheel', init)) scrollFrom(el, dx, dy);
    },
    // A key: key is the key of a KeyboardEvent, text what it types.
    k(press, key, text, m) {
      const t = document.activeElement || document.body;
      const init = Object.assign({ key, bubbles: true, cancelable: true, composed: true, view: window }, mods(m));
      if (!press) {
        fire(t, KeyboardEvent, 'keyup', init);
        return;
      }
      if (!fire(t, KeyboardEvent, 'keydown', init)) return;
      const ed = editable(t);
      if (text) {
        if (ed && !(m & (4 | 16))) document.execCommand('insertText', false, text);
        return;
      }
      switch (key) {
        case 'Backspace':
          if (ed) document.execCommand('delete');
          break;
        case 'Delete':
          if (ed) document.execCommand('forwardDelete');
          break;
        case 'Enter':
          if (t.tagName === 'TEXTAREA' || t.isContentEditable) document.execCommand('insertParagraph');
          else if (t.tagName === 'INPUT' && t.form) t.form.requestSubmit();
          else if (t.tagName === 'BUTTON' || t.tagName === 'A') t.click();
          break;
        case 'ArrowLeft': case 'ArrowRight': case 'ArrowUp': case 'ArrowDown': case 'Home': case 'End':
          if (ed) caret(t, key, !!(m & 1));
          else if (key === 'ArrowUp' || key === 'ArrowDown') window.scrollBy(0, key === 'ArrowUp' ? -40 : 40);
          break;
        case 'PageUp': case 'PageDown':
          window.scrollBy(0, (key === 'PageUp' ? -0.9 : 0.9) * window.innerHeight);
          break;
      }
    },
    // The widget lost the focus: so does the field of the page.
    blur() {
      const a = document.activeElement;
      if (a && a !== document.body) a.blur();
    },
  };
})();
