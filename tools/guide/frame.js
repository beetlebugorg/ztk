/* Copyright (c) 2026 Jeremy Collins */
/* SPDX-License-Identifier: BSD-2-Clause */
// The frame of each section (the tab, the panel, and the ring around both)
// is drawn as one SVG path with smooth corners. A corner is a cubic
// bezier, a short circular arc, and a second cubic bezier: the curvature
// starts at zero on the straight edge and grows to 1/r, so no step shows
// where the edge meets the curve. The parameters follow the method of
// Figma ("Desperately seeking squircles", 2018). A corner with r 0 is sharp.
(function () {
  const S = 0.6;            // corner smoothing: 0 is a circular corner
  // The flare radius comes from the spec, through --flare of guide.css.
  const RING = 4, FLARE = parseFloat(getComputedStyle(document.documentElement).getPropertyValue('--flare')) || 0;
  const rad = d => d * Math.PI / 180;
  const fmt = q => q[0].toFixed(3) + ' ' + q[1].toFixed(3);
  function corner(V, e1, e2, r, out) {
    if (r <= 0) { out.push((out.length ? 'L' : 'M') + fmt(V)); return; }
    const p = (1 + S) * r;
    const arcDeg = 90 * (1 - S);
    const arcLen = Math.sin(rad(arcDeg / 2)) * r * Math.SQRT2;
    const alpha = (90 - arcDeg) / 2;
    const beta = 45 * S;
    const c = r * Math.tan(rad(alpha / 2)) * Math.cos(rad(beta));
    const d = c * Math.tan(rad(beta));
    const b = (p - arcLen - c - d) / 3, a = 2 * b;
    // A point in the frame of the corner: x along the edge in, y along the edge out.
    const P = (x, y) => [V[0] + (x - p) * e1[0] + y * e2[0], V[1] + (x - p) * e1[1] + y * e2[1]];
    const sweep = e1[0] * e2[1] - e1[1] * e2[0] > 0 ? 1 : 0;
    const x1 = a + b + c + arcLen, y1 = d + arcLen;
    out.push((out.length ? 'L' : 'M') + fmt(P(0, 0)));
    out.push('C' + fmt(P(a, 0)) + ' ' + fmt(P(a + b, 0)) + ' ' + fmt(P(a + b + c, d)));
    out.push('A' + r + ' ' + r + ' 0 0 ' + sweep + ' ' + fmt(P(x1, y1)));
    out.push('C' + fmt(P(x1 + d, y1 + c)) + ' ' + fmt(P(x1 + d, y1 + b + c)) + ' ' + fmt(P(p, p)));
  }
  // A path through points [x, y, r]; closed unless open is set.
  function path(pts, open) {
    const out = [], n = pts.length;
    for (let i = 0; i < n; i++) {
      const V = pts[i];
      if (open && (i === 0 || i === n - 1)) { out.push((out.length ? 'L' : 'M') + fmt(V)); continue; }
      const A = pts[(i + n - 1) % n], B = pts[(i + 1) % n];
      const u = [V[0] - A[0], V[1] - A[1]], w = [B[0] - V[0], B[1] - V[1]];
      const lu = Math.hypot(u[0], u[1]), lw = Math.hypot(w[0], w[1]);
      corner(V, [u[0] / lu, u[1] / lu], [w[0] / lw, w[1] / lw], V[2], out);
    }
    return out.join('') + (open ? '' : 'Z');
  }
  function offset(el, root) {
    let x = 0, y = 0;
    while (el && el !== root) { x += el.offsetLeft; y += el.offsetTop; el = el.offsetParent; }
    return [x, y];
  }
  function draw() {
    const R = parseFloat(getComputedStyle(document.documentElement).getPropertyValue('--r'));
    const NS = 'http://www.w3.org/2000/svg';
    document.querySelectorAll('svg.frame').forEach(s => s.remove());
    document.querySelectorAll('section, header.cover').forEach((sec, k) => {
      const tab = sec.querySelector('.tab'), pan = sec.querySelector('.panel');
      if (!tab || !pan) return;
      const [px, py] = offset(pan, sec), pw = pan.offsetWidth, ph = pan.offsetHeight;
      const [tx, ty] = offset(tab, sec), tw = tab.offsetWidth;
      const g = RING, h = 0.5;
      // The folder tab of ember.css: the tab and the panel are one shape,
      // open between them, with a concave flare of FLARE px at the foot of
      // the tab. One outline, at the outer edge of the line, makes all of
      // it: the ring is a stroke of it (RING px out), the fill is its
      // inside, and the line is a stroke of 2 px clipped to the inside
      // (1 px). The ring and the line are exact offsets of one curve.
      const outline = path([
        [px, py, R], [tx, py, FLARE], [tx, ty, R],
        [tx + tw, ty, R], [tx + tw, py, FLARE], [px + pw, py, R],
        [px + pw, py + ph, R], [px, py + ph, R]]);
      const svg = document.createElementNS(NS, 'svg');
      svg.setAttribute('class', 'frame');
      svg.setAttribute('aria-hidden', 'true');
      const id = 'inside' + k;
      const body = '<defs><clipPath id="' + id + '"><path d="' + outline + '"/></clipPath></defs>' +
        '<path class="ringline" stroke-width="' + (2 * g) + '" d="' + outline + '"/>' +
        '<path class="pfill" d="' + outline + '"/>' +
        '<path class="pline" clip-path="url(#' + id + ')" stroke-width="2" d="' + outline + '"/>';
      svg.innerHTML = body;
      sec.insertBefore(svg, sec.firstChild);
    });
  }
  // A section must fit one page of the letter guide: else its frame
  // splits. The names of the sections that do not fit go into the title,
  // which is the title of the PDF; build.tcl reads it and fails.
  function fit() {
    if (!document.body.classList.contains('letter')) return;
    const page = (11 - 1) * 96;
    const tall = [...document.querySelectorAll('section, header.cover')].filter(s => s.offsetHeight > page)
      .map(s => (s.id || s.className) + ' ' + s.offsetHeight + 'px');
    document.title = tall.length ? 'TOO TALL: ' + tall.join(', ') : 'Ember: the design of ztk';
  }
  const drawAll = () => { draw(); fit(); };
  // Print lays the page out again at the width of the paper: draw again then.
  drawAll();
  if (document.fonts) document.fonts.ready.then(drawAll);
  addEventListener('beforeprint', drawAll);
  matchMedia('print').addEventListener('change', e => { if (e.matches) drawAll(); });
})();
