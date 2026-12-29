// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// The page side of ztk in a browser. It loads ztk.wasm, gives it the
// clock, the size, the scale (devicePixelRatio), the color scheme, the
// reduced motion setting, and the input of the canvas, and draws each
// scene with WebGPU (web/webgpu.js), WebGL 2, or the CPU renderer of
// ztk.wasm and a 2D context. mount() is the API for a page, and start()
// is the API under it. The query parameter `?renderer=` with "webgpu",
// "webgl2", or "cpu" forces a renderer, as the option does. The shaders have the formulas of the CPU renderer
// (src/render/renderer.zig) and of src/render/shaders/quad.frag. A
// hidden text area gets the keyboard, so that text input and input
// methods work. A tree of hidden elements with ARIA roles follows the
// widgets, from ztk_a11y (`ariaTree`), and the focus of the page follows
// the focus of ztk.

import { createWebGPU } from "./webgpu.js";

const VS = `#version 300 es
layout(location=0) in vec4 a_rect;
layout(location=1) in vec4 a_clip;
layout(location=2) in vec4 a_radii;
layout(location=3) in vec4 a_border;
layout(location=4) in vec4 a_fill;
layout(location=5) in vec4 a_fill2;
layout(location=6) in vec4 a_border_color;
layout(location=7) in vec4 a_uv;
layout(location=8) in vec4 a_params;
layout(location=9) in uint a_kind;
layout(location=10) in uint a_shape;
uniform vec2 u_target;
flat out vec4 f_rect; flat out vec4 f_clip; flat out vec4 f_radii; flat out vec4 f_border;
flat out vec4 f_fill; flat out vec4 f_fill2; flat out vec4 f_border_color; flat out vec4 f_uv;
flat out vec4 f_params; flat out uint f_kind; flat out uint f_shape;
void main() {
  float pad = 0.0;
  if (a_kind == 0u || a_kind == 6u) pad = 1.0;
  if (a_kind == 1u) pad = max(a_params.z, 1.0) + 1.0;
  vec2 lo = max(a_rect.xy - pad, a_clip.xy);
  vec2 hi = min(a_rect.xy + a_rect.zw + pad, a_clip.xy + a_clip.zw);
  hi = max(hi, lo);
  vec2 corner = vec2(float(gl_VertexID & 1), float(gl_VertexID >> 1));
  vec2 pos = mix(lo, hi, corner);
  vec2 ndc = pos / u_target * 2.0 - 1.0;
  gl_Position = vec4(ndc.x, -ndc.y, 0.0, 1.0);
  f_rect = a_rect; f_clip = a_clip; f_radii = a_radii; f_border = a_border; f_fill = a_fill;
  f_fill2 = a_fill2; f_border_color = a_border_color; f_uv = a_uv; f_params = a_params; f_kind = a_kind; f_shape = a_shape;
}`;

const FS = `#version 300 es
precision highp float;
flat in vec4 f_rect; flat in vec4 f_clip; flat in vec4 f_radii; flat in vec4 f_border;
flat in vec4 f_fill; flat in vec4 f_fill2; flat in vec4 f_border_color; flat in vec4 f_uv;
flat in vec4 f_params; flat in uint f_kind; flat in uint f_shape;
uniform vec2 u_target;
uniform sampler2D u_atlas;
uniform sampler2D u_images;
out vec4 out_color;
float clamp01(float x) { return clamp(x, 0.0, 1.0); }
float cornerLen(float mx, float my, uint shape) {
    // A smooth corner (corner-shape: smooth) is a superellipse of
    // degree 4 in place of the circle.
    if ((shape & 0xffffu) == 1u) { float a = mx * mx; float b = my * my; return sqrt(sqrt(a * a + b * b)); }
    return sqrt(mx * mx + my * my);
}

float roundedDistance(vec2 p, vec4 rect, vec4 radii, uint shape) {
  float hw = rect.z * 0.5; float hh = rect.w * 0.5;
  float dx = p.x - (rect.x + hw); float dy = p.y - (rect.y + hh);
  float limit = min(hw, hh);
  float r = dy < 0.0 ? (dx < 0.0 ? radii.x : radii.y) : (dx < 0.0 ? radii.w : radii.z);
  r = min(r, limit);
  float qx = abs(dx) - hw + r; float qy = abs(dy) - hh + r;
  float mx = max(qx, 0.0); float my = max(qy, 0.0);
  // A stepped corner (corner-shape: step): cells of s device pixels, in or out by the circle at the center of the cell.
  if ((shape & 0xffu) == 2u && mx > 0.0 && my > 0.0) { float s = float((shape >> 8u) & 0xffu); float sx = (floor(mx / s) + 0.5) * s; float sy = (floor(my / s) + 0.5) * s; return (sx * sx + sy * sy <= r * r) ? -1.0 : 1.0; }
  return min(max(qx, qy), 0.0) + cornerLen(mx, my, shape) - r;
}
vec2 boxCoverage(vec2 p) {
  float outer = clamp01(0.5 - roundedDistance(p, f_rect, f_radii, f_shape));
  float bt = f_border.x; float br = f_border.y; float bb = f_border.z; float bl = f_border.w;
  if (bt == 0.0 && br == 0.0 && bb == 0.0 && bl == 0.0) return vec2(outer, 0.0);
  vec4 ir = vec4(f_rect.x + bl, f_rect.y + bt, f_rect.z - bl - br, f_rect.w - bt - bb);
  if (ir.z <= 0.0 || ir.w <= 0.0) return vec2(0.0, outer);
  vec4 irad = vec4(max(f_radii.x - max(bt, bl), 0.0), max(f_radii.y - max(bt, br), 0.0),
                   max(f_radii.z - max(bb, br), 0.0), max(f_radii.w - max(bb, bl), 0.0));
  float inner = clamp01(0.5 - roundedDistance(p, ir, irad, f_shape));
  return vec2(inner, max(outer - inner, 0.0));
}
// shadowCoverage (src/render/shaders/quad.frag): f_params.x 2 is a band
// of a flare (center f_uv.xy, from f_uv.z to f_uv.w); 1 is an inset
// shadow, the padding box less the blurred hole (f_uv, radii f_fill2).
float shadowCoverage(vec2 p) {
  float blur = max(f_params.z, 1.0);
  if (f_params.x > 1.5) {
    float d = length(p - f_uv.xy);
    float in1 = f_uv.w < 0.0 ? 1.0 : clamp01(f_uv.w - d + 0.5);
    return clamp01(d - f_uv.z + 0.5) * in1;
  }
  if (f_params.x > 0.5) {
    float mask = clamp01(0.5 - roundedDistance(p, f_rect, f_radii, f_shape));
    float u = clamp01(0.5 - roundedDistance(p, f_uv, f_fill2, f_shape) / blur);
    return mask * (1.0 - u * u * (3.0 - 2.0 * u));
  }
  float d = roundedDistance(p, f_rect, f_radii, f_shape);
  float t = clamp01(0.5 - d / blur);
  return t * t * (3.0 - 2.0 * t);
}
float gradientT(vec2 p) {
  float dx = f_params.x; float dy = f_params.y;
  float len = abs(f_rect.z * dx) + abs(f_rect.w * dy);
  if (len <= 0.0) return 0.0;
  return clamp01(((p.x - (f_rect.x + f_rect.z * 0.5)) * dx + (p.y - (f_rect.y + f_rect.w * 0.5)) * dy) / len + 0.5);
}
// The t of a ramp quad (kind 6) at p: rampT of src/render/raster/raster.zig.
float rampT(vec2 p) {
    float x = f_fill.x * p.x + f_fill.z * p.y + f_fill2.x;
    float y = f_fill.y * p.x + f_fill.w * p.y + f_fill2.y;
    vec4 g = f_border_color;
    float raw;
    uint shape = uint(max(f_fill2.z, 0.0));
    if (shape == 0u) {
        float dx = g.z - g.x;
        float dy = g.w - g.y;
        float l2 = dx * dx + dy * dy;
        raw = l2 == 0.0 ? 0.0 : ((x - g.x) * dx + (y - g.y) * dy) / l2;
    } else if (shape == 1u) {
        if (!(g.z > 0.0)) {
            raw = 1.0;
        } else if (!(f_params.z > 0.0)) {
            raw = sqrt((x - g.x) * (x - g.x) + (y - g.y) * (y - g.y)) / g.z;
        } else {
            float qx = x - f_params.x;
            float qy = y - f_params.y;
            float fx = f_params.x - g.x;
            float fy = f_params.y - g.y;
            float a = qx * qx + qy * qy;
            if (a == 0.0) {
                raw = 0.0;
            } else {
                float b = 2.0 * (fx * qx + fy * qy);
                float c = fx * fx + fy * fy - g.z * g.z;
                float disc = b * b - 4.0 * a * c;
                float s = disc < 0.0 ? -1.0 : (-b + sqrt(disc)) / (2.0 * a);
                raw = s <= 0.0 ? 1.0 : 1.0 / s;
            }
        }
    } else {
        float ang = atan(y - g.y, x - g.x) * (180.0 / 3.14159265358979) - g.z;
        raw = mod(ang, 360.0) / 360.0;
    }
    if (isnan(raw) || isinf(raw)) return 0.0;
    uint spread = uint(max(f_fill2.w, 0.0));
    if (spread == 0u) return clamp01(raw);
    if (spread == 1u) return raw - floor(raw);
    float m = mod(raw, 2.0);
    return m > 1.0 ? 2.0 - m : m;
}

// The color of the ramp row of the image page at t: rampColor.
vec4 rampColor(float t) {
    float w = max(f_uv.z, 1.0);
    float pos = t * (w - 1.0);
    float i0 = floor(pos);
    float f = pos - i0;
    float i1 = min(i0 + 1.0, w - 1.0);
    vec4 a = texelFetch(u_images, ivec2(int(f_uv.x + i0), int(f_uv.y)), 0);
    vec4 b = texelFetch(u_images, ivec2(int(f_uv.x + i1), int(f_uv.y)), 0);
    return a + (b - a) * f;
}

void main() {
  vec2 p = vec2(gl_FragCoord.x, u_target.y - gl_FragCoord.y);
  if (p.x < f_clip.x || p.y < f_clip.y || p.x >= f_clip.x + f_clip.z || p.y >= f_clip.y + f_clip.w) discard;
  float opacity = f_params.w;
  if (f_kind == 0u) {
    vec2 c = boxCoverage(p);
    vec4 col = (f_fill == f_fill2) ? f_fill : mix(f_fill, f_fill2, gradientT(p));
    float fa = col.a * c.x * opacity;
    float ba = f_border_color.a * c.y * opacity;
    out_color = vec4(f_border_color.rgb * ba + col.rgb * fa * (1.0 - ba), 1.0 - (1.0 - fa) * (1.0 - ba));
  } else if (f_kind == 1u) {
    float a = f_fill.a * shadowCoverage(p) * opacity;
    out_color = vec4(f_fill.rgb * a, a);
  } else if (f_kind == 2u) {
    ivec2 t = ivec2(f_uv.xy) + ivec2(floor(p)) - ivec2(f_rect.xy);
    float a = f_fill.a * texelFetch(u_atlas, t, 0).r * opacity;
    out_color = vec4(f_fill.rgb * a, a);
  } else if (f_kind == 3u) {
    // The bilinear filter of the CPU renderer, on four texels of the image page;
    // with f_params.x 1, the one texel under the pixel (nearest).
    vec4 c;
    if (f_params.x > 0.5) {
      c = texelFetch(u_images, ivec2(clamp(floor(f_uv.xy + (p - f_rect.xy) * (f_uv.zw / f_rect.zw)), vec2(0.0), vec2(textureSize(u_images, 0)) - 1.0)), 0);
    } else {
      vec2 u = clamp(f_uv.xy + (p - f_rect.xy) * (f_uv.zw / f_rect.zw) - 0.5, vec2(0.0), vec2(textureSize(u_images, 0)) - 2.0);
      vec2 f = u - floor(u);
      ivec2 i = ivec2(floor(u));
      c = mix(mix(texelFetch(u_images, i, 0), texelFetch(u_images, i + ivec2(1, 0), 0), f.x),
              mix(texelFetch(u_images, i + ivec2(0, 1), 0), texelFetch(u_images, i + ivec2(1, 1), 0), f.x), f.y);
    }
    float a = c.a * opacity;
    out_color = vec4(c.rgb * a, a);
  } else if (f_kind == 6u) {
    // A ramp: the shape of a box with no border, the colors of a row of the image page.
    vec4 col = rampColor(rampT(p));
    float a = col.a * boxCoverage(p).x * opacity;
    out_color = vec4(col.rgb * a, a);
  } else {
    discard;
  }
}`;

const QUAD_BYTES = 160;

// The meshes of the drawing API (src/render/meshgpu.zig, Vert): pos, off,
// ext, hw, cov, color, clip. The wasm makes the vertices; these shaders
// follow src/render/shaders/mesh.vert and mesh.frag.
const MESH_BYTES = 72;
const MESH_VS = `#version 300 es
layout(location=0) in vec2 a_pos;
layout(location=1) in vec2 a_off;
layout(location=2) in vec2 a_ext;
layout(location=3) in float a_hw;
layout(location=4) in float a_cov;
layout(location=5) in vec4 a_color;
layout(location=6) in vec4 a_clip;
uniform vec2 u_target;
out vec2 f_off; out vec2 f_ext; flat out float f_hw; out float f_cov; flat out vec4 f_color; flat out vec4 f_clip;
void main() {
  vec2 ndc = a_pos / u_target * 2.0 - 1.0;
  gl_Position = vec4(ndc.x, -ndc.y, 0.0, 1.0);
  f_off = a_off; f_ext = a_ext; f_hw = a_hw; f_cov = a_cov; f_color = a_color; f_clip = a_clip;
}`;
// A mesh with a paint (MeshPaint of src/render/raster/raster.zig) has the
// fields of its quad in the uniforms u_q*, set for each mesh: u_paint 1
// for a ramp, 2 for a tile, 0 for a color. The quads are flat, so the
// paint needs no move of a node.
const MESH_FS = `#version 300 es
precision highp float;
uniform vec2 u_target;
uniform sampler2D u_images;
uniform int u_paint;
uniform vec4 u_qradii; uniform vec4 u_qborder; uniform vec4 u_qgeo; uniform vec4 u_quv; uniform vec4 u_qparams; uniform vec4 u_qfill;
in vec2 f_off; in vec2 f_ext; flat in float f_hw; in float f_cov; flat in vec4 f_color; flat in vec4 f_clip;
out vec4 o;
float rampT(vec2 p) {
  float x = u_qradii.x * p.x + u_qradii.z * p.y + u_qborder.x;
  float y = u_qradii.y * p.x + u_qradii.w * p.y + u_qborder.y;
  vec4 g = u_qgeo;
  float raw;
  int shape = int(max(u_qborder.z, 0.0));
  if (shape == 0) {
    float dx = g.z - g.x;
    float dy = g.w - g.y;
    float l2 = dx * dx + dy * dy;
    raw = l2 == 0.0 ? 0.0 : ((x - g.x) * dx + (y - g.y) * dy) / l2;
  } else if (shape == 1) {
    if (!(g.z > 0.0)) {
      raw = 1.0;
    } else if (!(u_quv.w > 0.0)) {
      raw = sqrt((x - g.x) * (x - g.x) + (y - g.y) * (y - g.y)) / g.z;
    } else {
      float qx = x - u_qparams.x;
      float qy = y - u_qparams.y;
      float fx = u_qparams.x - g.x;
      float fy = u_qparams.y - g.y;
      float a = qx * qx + qy * qy;
      if (a == 0.0) {
        raw = 0.0;
      } else {
        float b = 2.0 * (fx * qx + fy * qy);
        float c = fx * fx + fy * fy - g.z * g.z;
        float disc = b * b - 4.0 * a * c;
        float s = disc < 0.0 ? -1.0 : (-b + sqrt(disc)) / (2.0 * a);
        raw = s <= 0.0 ? 1.0 : 1.0 / s;
      }
    }
  } else {
    float ang = atan(y - g.y, x - g.x) * (180.0 / 3.14159265358979) - g.z;
    raw = mod(ang, 360.0) / 360.0;
  }
  if (isnan(raw) || isinf(raw)) return 0.0;
  int spread = int(max(u_qborder.w, 0.0));
  if (spread == 0) return clamp(raw, 0.0, 1.0);
  if (spread == 1) return raw - floor(raw);
  float m = mod(raw, 2.0);
  return m > 1.0 ? 2.0 - m : m;
}
vec4 rampColor(float t) {
  float pos = t * 255.0;
  float i0 = floor(pos);
  float f = pos - i0;
  float i1 = min(i0 + 1.0, 255.0);
  vec4 a = texelFetch(u_images, ivec2(int(u_quv.y + i0), int(u_quv.z)), 0);
  vec4 b = texelFetch(u_images, ivec2(int(u_quv.y + i1), int(u_quv.z)), 0);
  return a + (b - a) * f;
}
vec4 tileColor(vec2 p) {
  vec4 t = u_qgeo;
  if (!(t.z >= 1.0) || !(t.w >= 1.0)) return vec4(0.0);
  float u = u_qradii.x * p.x + u_qradii.z * p.y + u_qborder.x;
  float v = u_qradii.y * p.x + u_qradii.w * p.y + u_qborder.y;
  if (isnan(u) || isinf(u) || isnan(v) || isinf(v)) return vec4(0.0);
  return texelFetch(u_images, ivec2(int(t.x + mod(floor(u), t.z)), int(t.y + mod(floor(v), t.w))), 0);
}
void main() {
  vec2 p = vec2(gl_FragCoord.x, u_target.y - gl_FragCoord.y);
  if (p.x < f_clip.x || p.y < f_clip.y || p.x >= f_clip.x + f_clip.z || p.y >= f_clip.y + f_clip.w) discard;
  float cov = f_hw > 0.0
    ? min(clamp(f_hw + 0.5 - length(f_off), 0.0, 1.0), clamp(f_hw + 0.5 - length(f_ext), 0.0, 1.0))
    : clamp(f_cov, 0.0, 1.0);
  if (cov <= 0.0) discard;
  if (u_paint == 0) {
    o = f_color * cov;
    return;
  }
  vec4 c = (u_paint == 1 ? rampColor(rampT(p)) : tileColor(p)) * u_qfill;
  float a = c.a * u_qparams.w;
  o = vec4(c.rgb * a, a) * cov;
}`;
const ATLAS = 1024;

// The X11 names of the printable keys that are not a letter or a digit.
const CHARS = {
  " ": "space", "=": "equal", "-": "minus", "+": "plus", "_": "underscore", "[": "bracketleft", "]": "bracketright",
  "{": "braceleft", "}": "braceright", "/": "slash", "\\": "backslash", "|": "bar", ",": "comma", ".": "period",
  "<": "less", ">": "greater", ";": "semicolon", ":": "colon", "'": "apostrophe", "\"": "quotedbl", "`": "grave",
  "~": "asciitilde", "!": "exclam", "@": "at", "#": "numbersign", "$": "dollar", "%": "percent", "^": "asciicircum",
  "&": "ampersand", "*": "asterisk", "(": "parenleft", ")": "parenright", "?": "question",
};

const KEYS = {
  Enter: "Return", Backspace: "BackSpace", Tab: "Tab", Escape: "Escape", Delete: "Delete",
  ArrowLeft: "Left", ArrowRight: "Right", ArrowUp: "Up", ArrowDown: "Down", Home: "Home", End: "End",
  PageUp: "Prior", PageDown: "Next", Insert: "Insert", Shift: "Shift_L", Control: "Control_L", Alt: "Alt_L",
  F1: "F1", F2: "F2", F3: "F3", F4: "F4", F5: "F5", F6: "F6", F7: "F7", F8: "F8", F9: "F9", F10: "F10", F11: "F11", F12: "F12",
};

// ---- The tree of the page for a screen reader (ztk#1224) ----
//
// A canvas has no content for a screen reader, so the page has one hidden
// element for each accessible node of ztk (`a11y_json.zig`). The roles,
// the states, and the properties are those of WAI-ARIA 1.2
// (https://www.w3.org/TR/wai-aria-1.2/), and the elements that can have
// them follow ARIA in HTML (https://www.w3.org/TR/html-aria/). An element
// stays while its widget lives: a change sets only the attributes that
// differ, so a screen reader keeps its place.

// The ARIA role of each role of a widget class of ztk. An empty role
// leaves the role of the element: `textbox` for a text field, and
// `generic` for a div with text, which a screen reader reads as text.
const ARIA_ROLES = {
  "button": "button", "check box": "checkbox", "radio button": "radio", "switch": "switch",
  "text field": "", "text area": "", "terminal": "", "spin button": "spinbutton", "combo box": "combobox",
  "slider": "slider", "scroll bar": "scrollbar", "progress bar": "progressbar", "separator": "separator",
  "listbox": "listbox", "tree": "tree", "tablist": "tablist", "menu": "menu", "menubar": "menubar",
  "canvas": "img", "group": "group", "document": "group", "window": "dialog", "label": "",
};
// The roles of `tk accessible set_acc_role` of Tk 9.1, in lower case,
// that have another name in ARIA.
const TK_ROLES = {
  "canvas": "img", "checkbutton": "checkbox", "entry": "textbox", "label": "", "notebook": "tablist",
  "radiobutton": "radio", "scale": "slider", "spinbox": "spinbutton", "text": "textbox", "frame": "group",
};
// The roles of WAI-ARIA 1.2 that a script can set with -role, without the
// abstract roles.
const ARIA_NAMES = new Set(("alert alertdialog application article banner blockquote button caption cell checkbox code columnheader " +
  "combobox complementary contentinfo definition deletion dialog directory document emphasis feed figure form generic grid gridcell " +
  "group heading img insertion link list listbox listitem log main marquee math menu menubar menuitem menuitemcheckbox " +
  "menuitemradio meter navigation none note option paragraph presentation progressbar radio radiogroup region row rowgroup " +
  "rowheader scrollbar search searchbox separator slider spinbutton status strong subscript superscript switch tab table " +
  "tablist tabpanel term textbox time timer toolbar tooltip tree treegrid treeitem").split(" "));
// The nodes that are a real text field of the page.
const FIELDS = { "text field": "input", "spin button": "input", "combo box": "input", "text area": "textarea", "terminal": "textarea" };
// The nodes whose element has no element of another widget in it: the
// children of these roles are presentational or are only items, or the
// element of HTML has no content. A child widget goes next to them.
const LEAVES = new Set(["button", "check box", "radio button", "switch", "text field", "text area", "terminal", "spin button",
  "combo box", "slider", "scroll bar", "progress bar", "separator", "listbox", "tree", "tablist", "menu", "menubar", "canvas", "label", "document"]);
// The nodes that leave the focus of the page on the hidden text area, so
// an input method and a dead key still type in a canvas or a frame.
const NO_FOCUS = new Set(["window", "canvas", "group", "label", "document", "separator", "progress bar"]);
const RANGES = new Set(["slider", "scroll bar", "progress bar", "spin button"]);
const ORIENTED = new Set(["slider", "scroll bar", "separator", "tablist", "menu", "menubar"]);
const FIELD_CSS = "margin:0;border:0;padding:0;box-sizing:border-box;resize:none;font-size:16px;-webkit-user-select:text;user-select:text;";
let ariaCount = 0;

/// The offset in UTF-16 units of `text` of the character `n`, as Tcl counts them.
const unitAt = (text, n) => {
  let i = 0;
  while (n > 0 && i < text.length) { i += text.codePointAt(i) > 0xffff ? 2 : 1; n--; }
  return i;
};
const charsOf = (text) => { let n = 0; for (const _ of text) n++; return n; };

/// The part that differs from `a` to `b`: `a` from `first` to `last`
/// becomes `text`. The part has the range from `lo` to `hi` of `a` in it.
export const textChange = (a, b, lo = a.length, hi = 0) => {
  let first = 0;
  while (first < lo && first < a.length && first < b.length && a[first] === b[first]) first++;
  let tail = 0;
  while (a.length - tail > Math.max(first, hi) && b.length - tail > first && a[a.length - 1 - tail] === b[b.length - 1 - tail]) tail++;
  return { first, last: a.length - tail, text: b.slice(first, b.length - tail) };
};

/// The text that a field of the page holds for the text of a widget: a
/// `<textarea>` has LF for each CR LF and CR, and an `<input>` has no line
/// break (HTML, the value of a text control). `toField` and `toText` map
/// an offset in UTF-16 units: `toText(n)` is the first offset in the text
/// with the field offset `n`, and `toText(n, true)` the last one.
export const fieldText = (text, multi) => {
  if (!(multi ? /\r/ : /[\r\n]/).test(text)) return { value: text, toField: (n) => n, toText: (n) => n };
  // The field offset of each offset in the text.
  const at = new Uint32Array(text.length + 1);
  let value = "", from = 0, n = 0;
  for (let i = 0; i < text.length; i++) {
    at[i] = n;
    const c = text[i];
    if (c !== "\r" && (multi || c !== "\n")) { n++; continue; }
    value += text.slice(from, i);
    from = i + 1;
    if (!multi) continue;
    // The LF of a CR LF is the line break.
    if (text[i + 1] === "\n") from = i + 1;
    else { value += "\n"; n++; }
  }
  value += text.slice(from);
  at[text.length] = n;
  // An offset between CR and LF is in no place of the field.
  const inside = (i) => multi && i > 0 && text[i - 1] === "\r" && text[i] === "\n";
  return {
    value,
    toField: (i) => (inside(i) ? at[i - 1] : at[Math.min(i, text.length)]),
    toText(k, last = false) {
      let lo = 0, hi = at.length;
      while (lo < hi) { const m = (lo + hi) >> 1; if (last ? at[m] <= k : at[m] < k) lo = m + 1; else hi = m; }
      let i = Math.min(last ? lo - 1 : lo, text.length);
      if (inside(i)) i -= 1;
      return i;
    },
  };
};

/// The change `d` of a field (`textChange`) as a change of the text of its
/// widget: the line breaks that the field does not show stay, unless they
/// are inside of the change. An insert goes to `caret`, the offset of the
/// widget, when that is its place in the field.
export const changeInText = (map, d, caret = -1) => {
  if (d.first === d.last) {
    const at = caret >= 0 && map.toField(caret) === d.first ? caret : map.toText(d.first, true);
    return { first: at, last: at, text: d.text };
  }
  const first = map.toText(d.first, true);
  return { first, last: Math.max(first, map.toText(d.last)), text: d.text };
};

/// Makes the tree in `parent`. `sync(nodes)` follows the list of
/// `ztk_a11y`. `focus` is the element for the focus of the page, or null
/// when the hidden text area has it.
function ariaTree(parent) {
  const base = `ztk-${++ariaCount}`;
  const root = document.createElement("div");
  // `overflow: clip` keeps a row out of view from a scroll bar of the page.
  root.style.cssText = "position:absolute;left:0;top:0;width:0;height:0;overflow:clip;opacity:0;pointer-events:none;transform-origin:0 0;direction:ltr;user-select:none;-webkit-user-select:none;";
  root.dataset.ztkAria = "";
  // The texts that `aria-describedby` names.
  const notes = document.createElement("div");
  notes.hidden = true;
  root.append(notes);
  parent.appendChild(root);
  const recs = new Map();
  let count = 0;
  const attr = (rec, name, v) => {
    const text = v === undefined || v === null || v === "" ? null : String(v);
    if ((rec.attrs[name] ?? null) === text) return;
    rec.attrs[name] = text;
    if (text === null) rec.el.removeAttribute(name);
    else rec.el.setAttribute(name, text);
  };
  const make = (tag) => {
    const rec = { el: document.createElement(tag), tag, id: `${base}-${++count}`, attrs: {}, css: "", items: null, note: null, node: null };
    rec.el.id = rec.id;
    return rec;
  };
  const box = (rec, x, y, w, h) => {
    const css = `position:absolute;left:${x}px;top:${y}px;width:${w}px;height:${h}px;${rec.tag === "div" ? "" : FIELD_CSS}`;
    if (rec.css === css) return;
    rec.css = css;
    rec.el.style.cssText = css;
  };
  const words = (rec, text) => {
    if (rec.words === text) return;
    rec.words = text;
    rec.el.textContent = text;
  };
  // Each step that a browser ends an edit for goes through here first: an
  // element leaves its place or its parent, or a field changes its type.
  // A browser sends no `compositionend` then, so the composition ends here,
  // and `updateA11y` gives the focus again.
  const cut = (el) => {
    const c = self.composing;
    if (!c || !el.contains(c)) return el;
    self.composing = null;
    self.lost();
    c.blur();
    return el;
  };
  const drop = (rec) => {
    cut(rec.el).remove();
    rec.note?.remove();
  };
  const roleOf = (n, host) => {
    if (n.path === ".") return "group";
    const own = n.role?.toLowerCase();
    if (own) {
      const table = [TK_ROLES, ARIA_ROLES].find((t) => Object.hasOwn(t, own));
      const r = table ? table[own] : ARIA_NAMES.has(own) ? own : undefined;
      if (r !== undefined) return r;
    }
    if (n.kind === "group") {
      if (host?.node.kind === "tablist") return "tabpanel";
      // A frame with no name is no element for a screen reader.
      return n.name ? "group" : "";
    }
    if (n.kind === "canvas" && !n.name) return "";
    return ARIA_ROLES[n.kind] ?? "group";
  };
  const describe = (rec, text) => {
    if (!text) { rec.note?.remove(); rec.note = null; return attr(rec, "aria-describedby", null); }
    if (!rec.note) {
      rec.note = document.createElement("span");
      rec.note.id = `${rec.id}-note`;
      notes.append(rec.note);
    }
    if (rec.note.textContent !== text) rec.note.textContent = text;
    attr(rec, "aria-describedby", rec.note.id);
  };
  // `Ctrl+Shift+S` of a menu in the form of aria-keyshortcuts.
  const shortcut = (keys) => {
    const names = new Map([["ctrl", "Control"], ["cmd", "Meta"], ["command", "Meta"], ["option", "Alt"]]);
    const parts = (keys ?? "").split("+").map((k) => names.get(k.toLowerCase()) ?? k);
    return parts.every((k) => /^\S+$/.test(k)) ? parts.join("+") : null;
  };
  // Puts `el` after the last placed child of `host`. A move takes the
  // focus and a composition away, so the element with the focus stays, and
  // its siblings move around it.
  const place = (last, host, el) => {
    const before = last.get(host);
    const next = () => (before ? before.nextSibling : host.firstChild);
    if (next() !== el) {
      if (el.parentNode !== host || !el.contains(self.composing ?? self.active())) host.insertBefore(cut(el), next());
      // `before` and the children up to it come after `el` now.
      else if (before && el.compareDocumentPosition(before) & Node.DOCUMENT_POSITION_FOLLOWING) while (el.previousSibling !== before) host.insertBefore(el.nextSibling, el);
      // The children between have their place after `el`.
      else while (next() !== el) host.append(next());
    }
    last.set(host, el);
  };
  const syncItems = (rec, n) => {
    const list = n.items ?? [];
    if (!list.length && !rec.items) return;
    rec.items ??= new Map();
    const keys = new Set(list.map((i) => i.key));
    for (const [key, item] of rec.items) if (!keys.has(key)) { drop(item); rec.items.delete(key); }
    const last = new Map();
    for (const i of list) {
      let item = rec.items.get(i.key);
      if (!item) rec.items.set(i.key, item = make("div"));
      item.el.dataset.key = i.key;
      attr(item, "role", i.role);
      words(item, i.name ?? "");
      attr(item, "aria-selected", i.selected);
      attr(item, "aria-checked", i.checked);
      attr(item, "aria-expanded", i.expanded);
      attr(item, "aria-disabled", i.disabled);
      attr(item, "aria-haspopup", i.popup ? "menu" : null);
      attr(item, "aria-level", i.level);
      attr(item, "aria-posinset", i.pos);
      attr(item, "aria-setsize", i.size);
      attr(item, "aria-keyshortcuts", i.keys ? shortcut(i.keys) : null);
      box(item, i.x, i.y, i.w, i.h);
      place(last, rec.el, item.el);
    }
  };
  const self = {
    root,
    recs,
    focus: null,
    /// The field that has a composition of an input method: its text stays.
    composing: null,
    /// Runs when that field goes away in the composition.
    lost: () => {},
    /// The node of an element of the tree, or null.
    nodeOf: (el) => recs.get(el?.closest?.("[data-path]")?.dataset.path)?.node ?? null,
    /// Gives a field the text and the selection of its widget again.
    restore(el) {
      const n = self.nodeOf(el);
      if (n && FIELDS[n.kind]) self.fill(el, n);
    },
    /// The text of the field `el` for its node.
    mapOf(el, n) {
      const rec = recs.get(n.path);
      if (rec.map?.text !== n.text) rec.map = { text: n.text, ...fieldText(n.text ?? "", el.tagName === "TEXTAREA") };
      return rec.map;
    },
    /// The selection of the widget, or its caret twice, in UTF-16 units.
    selection(el, n) {
      const caret = n.first === n.last;
      return [unitAt(n.text ?? "", caret ? n.caret : n.first), unitAt(n.text ?? "", caret ? n.caret : n.last)];
    },
    fill(el, n) {
      if (self.composing === el) return;
      const map = self.mapOf(el, n);
      if (el.value !== map.value) el.value = map.value;
      // Safari gives the focus to a field that gets a selection.
      if (el !== self.active()) return;
      const [a, b] = self.selection(el, n).map(map.toField);
      if (el.selectionStart !== a || el.selectionEnd !== b) el.setSelectionRange(a, b, n.first !== n.last && n.caret === n.first ? "backward" : "forward");
    },
    active: () => { const r = root.getRootNode(); return (r.activeElement !== undefined ? r : document).activeElement; },
    sync(list) {
      const paths = new Set(list.map((n) => n.path));
      for (const [path, rec] of recs) if (!paths.has(path)) { drop(rec); recs.delete(path); }
      const last = new Map([[root, notes]]);
      let focus = null;
      for (const n of list) {
        const tag = FIELDS[n.kind] ?? "div";
        let rec = recs.get(n.path);
        if (rec && rec.tag !== tag) { drop(rec); rec = null; }
        if (!rec) {
          rec = make(tag);
          rec.el.dataset.path = n.path;
          rec.el.tabIndex = -1;
          if (tag !== "div") { rec.el.autocomplete = "off"; rec.el.spellcheck = false; rec.el.setAttribute("autocapitalize", "off"); }
          recs.set(n.path, rec);
        }
        rec.node = n;
        const above = recs.get(n.parent);
        let host = above;
        while (host && LEAVES.has(host.node.kind)) host = recs.get(host.node.parent);
        const o = host?.node ?? { x: 0, y: 0 };
        const role = roleOf(n, above);
        const field = tag !== "div";
        attr(rec, "role", role);
        // A div with no role has no name of its own: a label gives its text.
        const text = n.kind === "label";
        if (text) words(rec, n.name ?? "");
        const tab = role === "tabpanel" ? above.items?.get(n.path) : null;
        attr(rec, "aria-labelledby", tab?.id);
        attr(rec, "aria-label", tab || text || (!role && !field) ? null : n.name);
        describe(rec, [n.description, n.help, RANGES.has(n.kind) ? "" : n.valuetext].filter(Boolean).join(". "));
        // The region of the page says the changes of a live widget.
        attr(rec, "aria-live", n.live ? "off" : null);
        attr(rec, "aria-disabled", n.disabled);
        attr(rec, "aria-invalid", n.invalid);
        attr(rec, "aria-checked", n.checked);
        attr(rec, "aria-readonly", n.readonly);
        attr(rec, "aria-placeholder", n.placeholder);
        attr(rec, "aria-modal", n.modal);
        attr(rec, "aria-multiselectable", n.multiselect);
        attr(rec, "aria-orientation", ORIENTED.has(n.kind) && n.vertical !== undefined ? (n.vertical ? "vertical" : "horizontal") : null);
        if (RANGES.has(n.kind)) {
          attr(rec, "aria-valuenow", n.now);
          attr(rec, "aria-valuemin", n.min);
          attr(rec, "aria-valuemax", n.max);
          attr(rec, "aria-valuetext", n.valuetext || (n.kind === "spin button" && n.now === undefined ? n.text : null));
        }
        attr(rec, "aria-haspopup", n.popup);
        attr(rec, "aria-expanded", n.expanded);
        syncItems(rec, n);
        if (field) {
          if (tag === "input" && rec.type !== !!n.password) {
            rec.type = !!n.password;
            // Browsers do not follow `off` for a password (HTML, autofill).
            rec.el.autocomplete = n.password ? "new-password" : "off";
            cut(rec.el).type = n.password ? "password" : "text";
          }
          const mode = n.readonly || n.disabled ? "none" : "text";
          if (rec.el.inputMode !== mode) rec.el.inputMode = mode;
          self.fill(rec.el, n);
        }
        if (self.composing !== rec.el) box(rec, n.x - o.x, n.y - o.y, n.w, n.h);
        place(last, host?.el ?? root, rec.el);
        if (n.focus && !NO_FOCUS.has(n.kind)) focus = rec.el;
      }
      // The elements that name another element, when all of them exist.
      for (const rec of recs.values()) {
        const n = rec.node;
        const open = n.kind === "combo box" ? recs.get(`${n.path} list`) : null;
        attr(rec, "aria-controls", (open ?? recs.get(n.controls))?.id);
        const from = open ?? rec;
        attr(rec, "aria-activedescendant", from.items?.get(from.node.active)?.id);
      }
      self.focus = focus;
    },
  };
  return self;
}

// The built-in modules of Node.js, through process.getBuiltinModule
// (Node.js 22.3 and later). The file has no `node:` import, so a
// bundler for the browser needs no shim.
function nodeModule(name) {
  return globalThis.process?.getBuiltinModule?.(name);
}

// A Tcl word in quotes: a backslash before each character that Tcl
// substitutes. So a name with a space, a brace, or a dollar sign is one word.
export const tclWord = (s) => '"' + String(s).replace(/[\\[\]${}";\s]/g, (c) => (c === "\n" ? "\\n" : c === "\t" ? "\\t" : c === "\r" ? "\\r" : "\\" + c)) + '"';

/// The URL of the ztk.wasm file next to this file. Bundlers (Vite,
/// webpack 5) find it through the `new URL("./ztk.wasm", import.meta.url)`
/// form, and a CDN serves it from the folder of this file.
export function wasmURL() {
  return new URL("./ztk.wasm", import.meta.url);
}

async function compileFrom(u) {
  const url = new URL(u, globalThis.location?.href);
  const fs = nodeModule("node:fs/promises");
  if (url.protocol === "file:" && fs) return WebAssembly.compile(await fs.readFile(url));
  const res = await fetch(url);
  if (!res.ok) throw new Error(`ztk.wasm: HTTP ${res.status}`);
  if (WebAssembly.compileStreaming && res.headers.get("content-type") === "application/wasm") {
    return WebAssembly.compileStreaming(res);
  }
  return WebAssembly.compile(await res.arrayBuffer());
}

/// The built-in fonts of ztk.wasm, by slot: the module has no font of its
/// own (ztk#845), and the page gives it the bytes of each file. The files
/// are in the folder fonts/ next to ztk.wasm.
export const FONT_FILES = ["InterVariable.ttf", "JetBrainsMonoVariable.ttf"];

/// The URLs of the font files next to this file. Each is a literal
/// `new URL(..., import.meta.url)`, so that a bundler copies the files
/// as it copies ztk.wasm.
export function fontURLs() {
  return [
    new URL("./fonts/InterVariable.ttf", import.meta.url),
    new URL("./fonts/JetBrainsMonoVariable.ttf", import.meta.url),
  ];
}

/// The bytes of a font file, read one time for each URL.
const fontFiles = new Map();
export function fontBytes(url) {
  const u = String(url);
  if (!fontFiles.has(u)) {
    const p = (async () => {
      const url2 = new URL(u, globalThis.location?.href);
      const fs = nodeModule("node:fs/promises");
      if (url2.protocol === "file:" && fs) return new Uint8Array(await fs.readFile(url2));
      // A fetch that fails in the network (a reset connection) is tried
      // two more times: a page with no font cannot start.
      let res;
      for (let n = 0; ; n++) {
        try {
          res = await fetch(url2);
          break;
        } catch (e) {
          if (n >= 2) throw e;
          await new Promise((r) => setTimeout(r, 100 * (n + 1)));
        }
      }
      if (!res.ok) throw new Error(`${url2.pathname}: HTTP ${res.status}`);
      return new Uint8Array(await res.arrayBuffer());
    })();
    p.catch(() => fontFiles.delete(u));
    fontFiles.set(u, p);
  }
  return fontFiles.get(u);
}

// The limit "none" of ztk_set_limits: the maximum of u64.
const NO_LIMIT = 0xffffffffffffffffn;
const bigLimit = (n) => (n == null ? NO_LIMIT : BigInt(Math.max(0, Math.floor(Number(n)))));

// A module that links the command `dom` of ztcl (ztk#1404) imports
// `ztcl_host.dom`. `host()` gives the DomHost of ztcl.mjs, or null when
// the page gave no grant "dom". With no grant the command `dom` does not
// exist, so no call comes.
// The same module imports `ztcl_host.web` for the commands `web::` of
// ztcl: `web()` gives the Bridge of ztcl-web.mjs, or null with no grant
// "web:GROUP".
function addDomImport(module, imports, host, web = () => null) {
  if (!WebAssembly.Module.imports(module).some((i) => i.module === "ztcl_host")) return;
  imports.ztcl_host = {
    dom: (op, h, a, aLen, b, bLen) => host()?.call(op, h, a, aLen, b, bLen) ?? -1,
    web: (op, h, a, aLen, b, bLen) => web()?.call(op, h, a, aLen, b, bLen) ?? -1,
  };
}

// ---- The commands web:: of ztcl ----
// A grant "web:GROUP", such as "web:websocket", loads ztcl-web.mjs, the
// bridge of the pinned ztcl, which calls only the members of the Web IDL
// of the granted groups. The module then has `web::` and the Tcl wrapper
// of each group: "web:websocket" gives ztcl::websocket on the WebSocket
// of the page. Each event of the bridge (a message, the end of a
// promise) runs in the module with `ztk_web_event`, from `run(ev)`.
// `kick` asks for that run. Gives { bridge, module } or null.
async function webGrants(ex, allow, { web, webRoot, kick }) {
  const groups = allow.filter((c) => c.startsWith("web:")).map((c) => c.slice(4));
  if (!groups.length) return null;
  if (!ex.ztk_web_allow) throw new Error(`web:${groups[0]}: this ztk.wasm has no web:: (an older build)`);
  const module = web ?? await import(new URL("./ztcl-web.mjs", import.meta.url).href);
  // The bridge reads the memory and the exports of ztcl-host.wasm by
  // these names; ztk.wasm has the same calls under its own names.
  const x = {
    get memory() { return ex.memory; },
    ztcl_alloc: (n) => ex.ztk_alloc(n),
    ztcl_free: (p, n) => ex.ztk_free(p, n),
    ztcl_web_split: (p, n) => ex.ztcl_web_split(p, n),
    ztcl_web_reply: ex.ztcl_web_reply,
  };
  const bridge = new module.Bridge({ h: 0, x, _kick: kick }, { groups, root: webRoot ?? globalThis });
  return { bridge, module, groups };
}

// Grants each group of WEB (webGrants) in the module with `ztk_web_allow`.
function allowWebGroups(web, withBytes, ex, result) {
  for (const g of web.groups) {
    const rc = withBytes(g, (p, n) => ex.ztk_web_allow(p, n));
    if (rc === 1) throw new Error(`web:${g}: ${result()}`);
    if (rc === 2) throw new Error(`web:${g}: ztcl has no wrapper of the group "${g}"`);
  }
}

// Runs one event of the bridge: gives the code of ztk_web_event.
function webEvent(web, withBytes, ex, { script, vals, subst = false }) {
  const v = web.module.encodeReply(vals);
  return withBytes(script, (sp, sn) => withBytes(v, (vp, vn) => ex.ztk_web_event(sp, sn, vp, vn, subst ? 1 : 0)));
}

// ---- Threads (ztk#2262) ----
// The capability `thread` of the async mode of ztcl. The main
// interpreter is the module of the page. Each thread is a Web Worker
// that runs ztcl-thread-worker.mjs with ztcl-async.wasm, the two files
// next to this one, and each worker has its own memory. `threadHost`
// gives the imports "ztcl" of the module and routes the scripts and the
// replies between the workers and the module. A script for the main
// interpreter runs when its message comes, also while a script of the
// page waits for a frame, as an event runs in `vwait`.
const THREAD_CAPS = 1 | 4 | 2048; // package, clock, and thread of src/interp.zig of ztcl
const DIED = (() => {
  // "target thread died" in the byte form of a string (src/webasync.zig of ztcl).
  const t = new TextEncoder().encode("target thread died");
  const b = new Uint8Array(5 + t.length);
  b[0] = 0x73;
  new DataView(b.buffer).setUint32(1, t.length, true);
  b.set(t, 5);
  return b;
})();
function threadHost(getEx, options, log) {
  const enc = new TextEncoder();
  const dec = new TextDecoder();
  const base = options.threads ?? import.meta.url;
  const workers = new Map(); // thread id to { w, ready }
  let mod = null;
  let stopped = false;
  const module = () => (mod ??= fetch(new URL("./ztcl-async.wasm", base)).then((r) => {
    if (!r.ok) throw new Error(`ztcl-async.wasm: HTTP ${r.status}`);
    return r.arrayBuffer();
  }).then((b) => WebAssembly.compile(b)));
  const withBytes = (b, f) => {
    const ex = getEx();
    const p = ex.ztk_alloc(Math.max(b.length, 1));
    new Uint8Array(ex.memory.buffer, p, b.length).set(b);
    try { return f(p, b.length); } finally { ex.ztk_free(p, Math.max(b.length, 1)); }
  };
  // A message of thread `from` for the main interpreter.
  const toMain = (from, m) => {
    if (stopped) return;
    const ex = getEx();
    if (m.deliver) {
      const { token, script } = m.deliver;
      const code = withBytes(enc.encode(script), (p, n) => ex.ztk_thread_recv(from, token, p, n));
      if (token) post(from, { reply: { token, code, bytes: new Uint8Array(ex.memory.buffer, ex.ztk_thread_msg_ptr(), ex.ztk_thread_msg_len()).slice() } });
    } else if (m.reply) {
      withBytes(m.reply.bytes, (p, n) => ex.ztk_thread_reply(m.reply.token, m.reply.code, p, n));
    }
  };
  // The messages to a worker go in order, after its init.
  const post = (id, msg) => {
    const r = workers.get(id);
    if (!r) return false;
    r.ready = r.ready.then(() => r.w.postMessage(msg), () => {});
    return true;
  };
  const end = (id) => {
    const r = workers.get(id);
    if (!r) return;
    r.w.terminate();
    workers.delete(id);
    if (!stopped) getEx().ztk_thread_gone(id);
  };
  const route = (id, m) => {
    if (stopped) return;
    if (m.output) log(m.output.replace(/\n$/, ""));
    if (m.fatal) {
      log(`error: thread tid0x${id.toString(16)}: ${m.fatal}`);
      return end(id);
    }
    if (m.exit) return end(id);
    if (m.send) {
      const { to, token, script } = m.send;
      const targets = to === 0 ? [1, ...[...workers.keys()].filter((k) => k !== id)] : [to];
      for (const t of targets) {
        if (t === 1) toMain(id, { deliver: { token, script } });
        else if (!post(t, { deliver: { from: id, token, script } }) && token) post(id, { reply: { token, code: 1, bytes: DIED } });
      }
      return;
    }
    if (m.reply) {
      if (m.reply.to === 1) toMain(id, { reply: m.reply });
      else post(m.reply.to, { reply: m.reply });
    }
  };
  const start = (id, script) => {
    const url = new URL("./ztcl-thread-worker.mjs", base);
    // A worker script must have the origin of the page.
    const w = globalThis.location && url.origin !== globalThis.location.origin
      ? new Worker(URL.createObjectURL(new Blob([`import ${JSON.stringify(url.href)};`], { type: "text/javascript" })), { type: "module" })
      : new Worker(url, { type: "module" });
    w.onmessage = ({ data }) => route(id, data);
    w.onerror = (e) => route(id, { fatal: e?.message ?? String(e) });
    const init = { id, role: "thread", script, caps: THREAD_CAPS, limits: {}, computeLimit: options.computeLimit ?? null, memLimit: options.memLimit ?? null };
    const ready = module().then((m) => w.postMessage({ init: { ...init, module: m } }));
    ready.catch((e) => queueMicrotask(() => route(id, { fatal: e?.message ?? String(e) })));
    workers.set(id, { w, ready });
  };
  const text = (p, n) => dec.decode(new Uint8Array(getEx().memory.buffer, p, n));
  const imports = {
    now_ms: () => performance.timeOrigin + performance.now(),
    thread_create: (id, p, n) => start(id, text(p, n)),
    // A send of the main interpreter. A reply to it comes after the
    // current call of the module.
    thread_send: (to, p, n, token) => {
      const script = text(p, n);
      for (const t of to === 0 ? [...workers.keys()] : [to]) {
        if (!post(t, { deliver: { from: 1, token, script } }) && token) queueMicrotask(() => toMain(t, { reply: { token, code: 1, bytes: DIED } }));
      }
    },
    thread_end: () => {},
  };
  const stop = () => {
    stopped = true;
    for (const r of workers.values()) r.w.terminate();
    workers.clear();
  };
  return { imports, stop };
}

// A module with the threads of ztcl imports "ztcl": the calls of its
// host. With no grant "thread" the commands do not exist, so the module
// makes no call.
function addThreadImport(module, imports, host) {
  if (!WebAssembly.Module.imports(module).some((i) => i.module === "ztcl")) return;
  imports.ztcl = host?.imports ?? { now_ms: () => performance.timeOrigin + performance.now(), thread_create: () => {}, thread_send: () => {}, thread_end: () => {} };
}

/// Compiles ztk.wasm one time for each URL. With no URL, it is the
/// ztk.wasm file next to this file.
const compiled = new Map();
export function compileModule(url) {
  const u = String(url || wasmURL());
  if (!compiled.has(u)) {
    const p = compileFrom(u);
    p.catch(() => compiled.delete(u));
    compiled.set(u, p);
  }
  return compiled.get(u);
}

// The parts of a module (ztk#845): the files parts/NAME-HASH.wasm next to
// it, which put their functions and their data into the instance with the
// exports RAW. The module has their names in its section ztk.parts. A
// module in one file has no such section, and each part is in it.
// `give(id)` loads one part and gives 1, or 0 when it did not come: the
// next use then tries again. `all()` loads each part.
function moduleParts(module, raw, wasm, log) {
  const section = raw.ztk_part_set ? WebAssembly.Module.customSections(module, "ztk.parts")[0] : null;
  if (!section) {
    if (raw.ztk_part_set) for (let id = 0; id < 32; id++) raw.ztk_part_set(id);
    return { give: async () => 1, all: async () => {} };
  }
  const files = new TextDecoder().decode(section).trim().split("\n");
  const base = new URL(String(wasm || wasmURL()), globalThis.location?.href);
  const loads = [];
  const give = (id) => (loads[id] ??= (async () => {
    await WebAssembly.instantiate(await compileModule(new URL("parts/" + files[id], base)), { c: raw });
    raw.ztk_part_set(id);
    return 1;
  })().catch((e) => {
    loads[id] = null;
    log(`ztk: ${files[id]}: ${e}`);
    return 0;
  }));
  return { give, all: () => Promise.all(files.map((_, id) => give(id))) };
}

let logged = false;

/// The renderers that this file has, in the order of "auto".
export const renderers = ["webgpu", "webgl2", "cpu"];

// True after a WebGPU canvas of the page fell back to WebGL 2. Each later
// app of the page with "auto" then starts with WebGL 2.
let webgpuFailed = false;

// The WebGL 2 renderer: the quads of the scene in one instanced draw.
function webgl2(canvas, ex, alpha = false) {
  const gl = canvas.getContext("webgl2", { premultipliedAlpha: true, antialias: false, alpha, preserveDrawingBuffer: true });
  if (!gl) return null;
  const compile = (type, src) => {
    const s = gl.createShader(type);
    gl.shaderSource(s, src);
    gl.compileShader(s);
    if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s));
    return s;
  };
  const link = (vs, fs) => {
    const p = gl.createProgram();
    gl.attachShader(p, compile(gl.VERTEX_SHADER, vs));
    gl.attachShader(p, compile(gl.FRAGMENT_SHADER, fs));
    gl.linkProgram(p);
    if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(p));
    return p;
  };
  // The mesh program and its vertex array (the meshes of the drawing API).
  const meshProg = link(MESH_VS, MESH_FS);
  const meshTarget = gl.getUniformLocation(meshProg, "u_target");
  const meshU = {};
  for (const k of ["u_paint", "u_qradii", "u_qborder", "u_qgeo", "u_quv", "u_qparams", "u_qfill", "u_images"]) meshU[k] = gl.getUniformLocation(meshProg, k);
  gl.useProgram(meshProg);
  gl.uniform1i(meshU.u_images, 1);
  const meshVao = gl.createVertexArray();
  gl.bindVertexArray(meshVao);
  const meshBuf = gl.createBuffer();
  gl.bindBuffer(gl.ARRAY_BUFFER, meshBuf);
  for (const [loc, size, off] of [[0, 2, 0], [1, 2, 8], [2, 2, 16], [3, 1, 24], [4, 1, 28], [5, 4, 32], [6, 4, 48]]) {
    gl.enableVertexAttribArray(loc);
    gl.vertexAttribPointer(loc, size, gl.FLOAT, false, MESH_BYTES, off);
  }
  const prog = gl.createProgram();
  gl.attachShader(prog, compile(gl.VERTEX_SHADER, VS));
  gl.attachShader(prog, compile(gl.FRAGMENT_SHADER, FS));
  gl.linkProgram(prog);
  if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(prog));
  const vao = gl.createVertexArray();
  gl.bindVertexArray(vao);
  const buf = gl.createBuffer();
  gl.bindBuffer(gl.ARRAY_BUFFER, buf);
  // The attributes of the quads from quad `first` on: WebGL 2 has no first
  // instance, so a run of quads after a mesh starts at an offset.
  const quadAttrs = (first) => {
    const base = first * QUAD_BYTES;
    for (let i = 0; i < 9; i++) {
      gl.enableVertexAttribArray(i);
      gl.vertexAttribPointer(i, 4, gl.FLOAT, false, QUAD_BYTES, base + i * 16);
      gl.vertexAttribDivisor(i, 1);
    }
    gl.enableVertexAttribArray(9);
    gl.vertexAttribIPointer(9, 1, gl.UNSIGNED_INT, QUAD_BYTES, base + 144);
    gl.vertexAttribDivisor(9, 1);
    gl.enableVertexAttribArray(10);
    gl.vertexAttribIPointer(10, 1, gl.UNSIGNED_INT, QUAD_BYTES, base + 148);
    gl.vertexAttribDivisor(10, 1);
  };
  quadAttrs(0);
  const tex = gl.createTexture();
  gl.bindTexture(gl.TEXTURE_2D, tex);
  gl.pixelStorei(gl.UNPACK_ALIGNMENT, 1);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.R8, ATLAS, ATLAS, 0, gl.RED, gl.UNSIGNED_BYTE, null);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
  // The RGBA image page, on texture unit 1.
  const imgTex = gl.createTexture();
  gl.activeTexture(gl.TEXTURE1);
  gl.bindTexture(gl.TEXTURE_2D, imgTex);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, ATLAS, ATLAS, 0, gl.RGBA, gl.UNSIGNED_BYTE, null);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
  gl.activeTexture(gl.TEXTURE0);
  gl.useProgram(prog);
  gl.uniform1i(gl.getUniformLocation(prog, "u_atlas"), 0);
  gl.uniform1i(gl.getUniformLocation(prog, "u_images"), 1);
  const uTarget = gl.getUniformLocation(prog, "u_target");
  // The rows of `imgTex`: the image page grows (`ztk_image_rows`).
  let imageRows = ATLAS;
  let atlasVersion = -1;
  // True when the next draw draws all.
  let full = true;
  // Builds the quads and the meshes of the frame and uploads them, one time
  // for all its boxes (ztk#2572). Each call of `ztk_quads` builds the quads
  // of the whole scene, so the meshes share one call too (ztk#2562).
  let runs = 0, r = null, quads = 0;
  const prepare = (n) => {
    runs = 0;
    if (n === 0) return;
    gl.bindBuffer(gl.ARRAY_BUFFER, buf);
    // The call can make the memory grow, and then a view from before it is empty.
    const at = ex.ztk_quads();
    gl.bufferData(gl.ARRAY_BUFFER, new Uint8Array(ex.memory.buffer, at, n * QUAD_BYTES), gl.STREAM_DRAW);
    runs = ex.ztk_mesh_runs ? ex.ztk_mesh_runs() : 0;
    if (runs === 0) return;
    r = new Uint32Array(ex.memory.buffer, ex.ztk_mesh_run_ptr(), runs * 3).slice();
    gl.bindBuffer(gl.ARRAY_BUFFER, meshBuf);
    gl.bufferData(gl.ARRAY_BUFFER, new Uint8Array(ex.memory.buffer, ex.ztk_mesh_verts(), ex.ztk_mesh_vert_count() * MESH_BYTES), gl.STREAM_DRAW);
    quads = ex.ztk_quads();
  };
  // The quads of the scene, after the clear, in the scissor if set.
  const paint = (n, w, h, c) => {
    // A transparent canvas takes premultiplied alpha.
    if (alpha) gl.clearColor(c[0] * c[3], c[1] * c[3], c[2] * c[3], c[3]);
    else gl.clearColor(c[0], c[1], c[2], c[3]);
    gl.clear(gl.COLOR_BUFFER_BIT);
    if (n > 0) {
      gl.useProgram(prog);
      gl.bindVertexArray(vao);
      gl.bindBuffer(gl.ARRAY_BUFFER, buf);
      gl.uniform2f(uTarget, w, h);
      gl.enable(gl.BLEND);
      gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
      if (runs === 0) {
        gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, 4, n);
      } else {
        // The quads in runs between the mesh quads, in paint order.
        gl.useProgram(meshProg);
        gl.uniform2f(meshTarget, w, h);
        let start = 0;
        const quadRun = (end) => {
          if (end <= start) return;
          gl.useProgram(prog);
          gl.bindVertexArray(vao);
          gl.bindBuffer(gl.ARRAY_BUFFER, buf);
          quadAttrs(start);
          gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, 4, end - start);
        };
        for (let i = 0; i < runs; i++) {
          quadRun(r[i * 3]);
          if (r[i * 3 + 2] > 0) {
            gl.useProgram(meshProg);
            gl.bindVertexArray(meshVao);
            // The paint of the quad: the floats of Quad (QUAD_BYTES each)
            // and its shape, the u32 at float 37.
            const at = quads + r[i * 3] * QUAD_BYTES;
            const qf = new Float32Array(ex.memory.buffer, at, QUAD_BYTES / 4);
            const paint = new Uint32Array(ex.memory.buffer, at, QUAD_BYTES / 4)[37] & 0xffff;
            gl.uniform1i(meshU.u_paint, paint);
            if (paint !== 0) {
              gl.uniform4fv(meshU.u_qradii, qf.subarray(8, 12));
              gl.uniform4fv(meshU.u_qborder, qf.subarray(12, 16));
              gl.uniform4fv(meshU.u_qfill, qf.subarray(16, 20));
              gl.uniform4fv(meshU.u_qgeo, qf.subarray(24, 28));
              gl.uniform4fv(meshU.u_quv, qf.subarray(28, 32));
              gl.uniform4fv(meshU.u_qparams, qf.subarray(32, 36));
            }
            gl.drawArrays(gl.TRIANGLES, r[i * 3 + 1], r[i * 3 + 2]);
          }
          start = r[i * 3] + 1;
        }
        quadRun(n);
        gl.bindVertexArray(vao);
        gl.bindBuffer(gl.ARRAY_BUFFER, buf);
        quadAttrs(0);
      }
    }
    };
  return {
    name: "webgl2",
    draw(n, w, h) {
      const v = ex.ztk_atlas_version();
      if (v !== atlasVersion) {
        atlasVersion = v;
        const p = ex.ztk_atlas();
        if (p) gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, ATLAS, ATLAS, gl.RED, gl.UNSIGNED_BYTE, new Uint8Array(ex.memory.buffer, p, ATLAS * ATLAS));
        const ip = ex.ztk_images ? ex.ztk_images() : 0;
        if (ip) {
          gl.activeTexture(gl.TEXTURE1);
          gl.bindTexture(gl.TEXTURE_2D, imgTex);
          const rows = ex.ztk_image_rows ? ex.ztk_image_rows() : ATLAS;
          const px = new Uint8Array(ex.memory.buffer, ip, ATLAS * rows * 4);
          if (rows !== imageRows) gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, ATLAS, rows, 0, gl.RGBA, gl.UNSIGNED_BYTE, px);
          else gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, ATLAS, rows, gl.RGBA, gl.UNSIGNED_BYTE, px);
          imageRows = rows;
          gl.activeTexture(gl.TEXTURE0);
          gl.bindTexture(gl.TEXTURE_2D, tex);
        }
      }
      // A copy: the memory can grow before the clear.
      const c = new Float32Array(ex.memory.buffer, ex.ztk_clear_color(), 4).slice();
      gl.viewport(0, 0, w, h);
      gl.disable(gl.SCISSOR_TEST);
      // The damage of the frame (ztk#689): the canvas keeps its pixels, so
      // a frame where a part changed draws only in its boxes, each with a
      // scissor; one where nothing changed draws nothing. A full draw
      // comes with -1.
      // The call records each frame, also a full one.
      const d = ex.ztk_damage ? ex.ztk_damage(atlasVersion) : -1;
      const nd = full ? -1 : d;
      full = false;
      if (nd === 0) return;
      prepare(n);
      if (nd > 0) {
        const r = new Int32Array(ex.memory.buffer, ex.ztk_damage_rects(), nd * 4).slice();
        gl.enable(gl.SCISSOR_TEST);
        for (let i = 0; i < nd; i++) {
          const [x0, y0, x1, y1] = r.subarray(i * 4, i * 4 + 4);
          // GL counts y from the bottom.
          gl.scissor(x0, h - y1, x1 - x0, y1 - y0);
          paint(n, w, h, c);
        }
        gl.disable(gl.SCISSOR_TEST);
        return;
      }
      paint(n, w, h, c);
    },
    // The next draw draws all: a snapshot or a lost context.
    forget() {
      full = true;
      ex.ztk_damage_forget?.();
    },
    destroy() {
      gl.deleteBuffer(buf);
      gl.deleteTexture(tex);
      gl.deleteTexture(imgTex);
      gl.deleteVertexArray(vao);
      gl.deleteProgram(prog);
      gl.deleteBuffer(meshBuf);
      gl.deleteVertexArray(meshVao);
      gl.deleteProgram(meshProg);
    },
  };
}

// The CPU renderer: ztk.wasm draws each frame to an RGBA image (the
// renderer of src/render/cpu.zig), and a 2D context shows it.
function cpu(canvas, ex, alpha = false) {
  const ctx = canvas.getContext("2d", { alpha });
  if (!ctx) return null;
  ex.ztk_cpu(true);
  return {
    name: "cpu",
    draw(_n, w, h) {
      const p = ex.ztk_image();
      if (!p || w === 0 || h === 0) return;
      const px = new Uint8ClampedArray(ex.memory.buffer, p, w * h * 4).slice();
      // The image has premultiplied alpha, and a 2D canvas takes straight alpha.
      if (alpha) for (let j = 0; j < px.length; j += 4) {
        const a = px[j + 3];
        if (a !== 0 && a !== 255) { px[j] = px[j] * 255 / a; px[j + 1] = px[j + 1] * 255 / a; px[j + 2] = px[j + 2] * 255 / a; }
      }
      ctx.putImageData(new ImageData(px, w, h), 0, 0);
    },
    destroy() {},
  };
}

/// The imports of the fonts of the browser (src/platform/webtext.zig): the
/// text of a character that Inter and JetBrains Mono lack, such as Hangul,
/// kana, Han, Devanagari, Thai, Arabic, or an emoji, measured and drawn
/// with a 2D canvas, so the fonts of the system show it. A glyph is one
/// cluster of the text (Intl.Segmenter), or a phrase of a script that
/// joins its letters or runs from right to left, so the canvas joins and
/// orders it. Its id names its text in `glyphs`, the same for each face;
/// a full table gives 0, no glyph. A face is a CSS family, a weight, and
/// a style, with units of a thousandth of the em. With no OffscreenCanvas
/// (Node), each character has no glyph, as with no import at all.
export function browserText(memory) {
  const enc = new TextEncoder();
  const dec = new TextDecoder();
  const canvas = typeof OffscreenCanvas === "function" ? new OffscreenCanvas(64, 64) : null;
  const ctx = canvas ? canvas.getContext("2d", { willReadFrequently: true }) : null;
  const graphemes = typeof Intl === "object" && Intl.Segmenter ? new Intl.Segmenter(undefined, { granularity: "grapheme" }) : null;
  const faces = [];
  const glyphs = [""];
  const colors = [false];
  const ids = new Map();
  let shaped = [];
  let pixels = null;
  // The scripts that join their letters or run from right to left.
  const joins = /[\p{Script=Arabic}\p{Script=Hebrew}\p{Script=Syriac}\p{Script=Thaana}\p{Script=Nko}\p{Script=Mongolian}\p{Script=Adlam}\p{Script=Mandaic}\p{Script=Samaritan}]/u;
  const emoji = /\p{Extended_Pictographic}|\p{Regional_Indicator}/u;
  const generic = new Set(["serif", "sans-serif", "monospace", "cursive", "fantasy", "system-ui", "emoji", "math"]);
  // A script that joins or runs from right to left (`joins`) has no
  // monospaced form in common use: in the monospace face the browser
  // gives each letter of such a font one wide cell, so a Hebrew word
  // shows gaps between its letters (ztk#2373). Its text takes the
  // sans-serif face of the browser in place of the monospace one.
  const font = (face, px, text) => {
    const f = faces[face] || faces[0];
    const family = f.family === "monospace" && text && joins.test(text) ? "sans-serif" : f.family;
    return `${f.style} ${f.weight} ${px}px ${family}`;
  };
  const idOf = (text) => {
    let id = ids.get(text);
    if (id !== undefined) return id;
    if (glyphs.length > 0xffff) return 0;
    id = glyphs.length;
    glyphs.push(text);
    colors.push(emoji.test(text));
    ids.set(text, id);
    return id;
  };
  const mem = () => memory().buffer;
  const clusters = (text) => graphemes ? Array.from(graphemes.segment(text), (s) => s.segment) : Array.from(text);
  return {
    ztk_text_open(p, n, weight, italic) {
      if (!ctx) return -1;
      const name = dec.decode(new Uint8Array(mem(), p, n));
      const family = generic.has(name) ? name : `"${name.replace(/["\\]/g, "")}", sans-serif`;
      faces.push({ family, weight: Math.min(Math.max(weight, 1), 1000), style: italic ? "italic" : "normal" });
      return faces.length - 1;
    },
    ztk_text_metrics(face, out) {
      if (!ctx) return;
      ctx.font = font(face, 1000);
      const m = ctx.measureText("Hg");
      const up = m.fontBoundingBoxAscent ?? m.actualBoundingBoxAscent ?? 800;
      const down = m.fontBoundingBoxDescent ?? m.actualBoundingBoxDescent ?? 200;
      new Int32Array(mem(), out, 3).set([Math.round(up), -Math.round(down), 0]);
    },
    ztk_text_glyph: (cp) => (ctx && cp >= 0x20 && !(cp >= 0x7f && cp < 0xa0) ? idOf(String.fromCodePoint(cp)) : 0),
    ztk_text_advance(face, g) {
      if (!ctx || !glyphs[g]) return 0;
      ctx.font = font(face, 1000, glyphs[g]);
      return Math.round(ctx.measureText(glyphs[g]).width);
    },
    ztk_text_shape(face, em, p, n, widthOut) {
      shaped = [];
      if (!ctx) return 0;
      const text = dec.decode(new Uint8Array(mem(), p, n));
      ctx.font = font(face, em, text);
      // The pieces: one cluster each, but a run of clusters of a script
      // that joins, with the spaces between them, is one piece.
      const pieces = [];
      const parts = clusters(text);
      for (let i = 0; i < parts.length; i++) {
        const c = parts[i];
        const last = pieces[pieces.length - 1];
        if (last && last.join) {
          if (joins.test(c)) { last.text += c; continue; }
          if (/^\s+$/u.test(c)) {
            let j = i + 1;
            while (j < parts.length && /^\s+$/u.test(parts[j])) j++;
            if (j < parts.length && joins.test(parts[j])) { last.text += c; continue; }
          }
        }
        pieces.push({ text: c, join: joins.test(c) });
      }
      let prefix = "";
      let bytes = 0;
      for (const piece of pieces) {
        const x = prefix ? ctx.measureText(prefix).width : 0;
        const id = idOf(piece.text);
        shaped.push(id, x, bytes, colors[id] ? 1 : 0);
        prefix += piece.text;
        bytes += enc.encode(piece.text).length;
      }
      new Float32Array(mem(), widthOut, 1)[0] = ctx.measureText(text).width;
      return pieces.length;
    },
    ztk_text_glyphs(out) {
      const u = new Uint32Array(mem(), out, shaped.length);
      const f = new Float32Array(mem(), out, shaped.length);
      for (let i = 0; i < shaped.length; i += 4) {
        u[i] = shaped[i];
        f[i + 1] = shaped[i + 1];
        u[i + 2] = shaped[i + 2];
        u[i + 3] = shaped[i + 3];
      }
    },
    ztk_text_raster(face, g, em, subX, out) {
      const box = new Int32Array(mem(), out, 4);
      box.set([0, 0, 0, 0]);
      pixels = null;
      const text = glyphs[g];
      if (!ctx || !text) return;
      ctx.font = font(face, em, text);
      const m = ctx.measureText(text);
      const left = Math.floor(subX - (m.actualBoundingBoxLeft || 0)) - 1;
      const right = Math.ceil(subX + (m.actualBoundingBoxRight || m.width)) + 1;
      const top = Math.floor(-(m.actualBoundingBoxAscent || em)) - 1;
      const bottom = Math.ceil(m.actualBoundingBoxDescent || 0) + 1;
      const w = right - left;
      const h = bottom - top;
      if (w <= 0 || h <= 0 || w > 4096 || h > 4096) return;
      if (canvas.width < w) canvas.width = w;
      if (canvas.height < h) canvas.height = h;
      ctx.clearRect(0, 0, w, h);
      ctx.font = font(face, em, text);
      ctx.fillStyle = "#fff";
      ctx.textBaseline = "alphabetic";
      ctx.fillText(text, subX - left, -top);
      const rgba = ctx.getImageData(0, 0, w, h).data;
      pixels = new Uint8Array(w * h);
      for (let i = 0; i < pixels.length; i++) pixels[i] = rgba[i * 4 + 3];
      box.set([w, h, left, top]);
    },
    ztk_text_color(face, g, em, w, h, top) {
      pixels = null;
      const text = glyphs[g];
      if (!ctx || !text || !colors[g] || w > 4096 || h > 4096) return false;
      if (canvas.width < w) canvas.width = w;
      if (canvas.height < h) canvas.height = h;
      ctx.clearRect(0, 0, w, h);
      ctx.font = font(face, em, text);
      ctx.fillStyle = "#000";
      ctx.textBaseline = "alphabetic";
      ctx.fillText(text, 0, -top);
      pixels = ctx.getImageData(0, 0, w, h).data;
      return true;
    },
    ztk_text_pixels(out) {
      if (pixels) new Uint8Array(mem(), out, pixels.length).set(pixels);
      pixels = null;
    },
  };
}

/// The error of `call`, `callAsync`, and `tcl` of an app: `message` is the
/// error message, `code` the value of `-errorcode`, and `info` the value
/// of `-errorinfo`.
export class TclError extends Error {
  constructor(message, code = "NONE", info = "") {
    super(message);
    this.name = "TclError";
    this.code = code;
    this.info = info;
  }
}

// The items of src/jscall.zig for `values`: a string, a number, a bigint,
// or a boolean is text, an array is a list, and a function is the id that
// `take` gives. The module quotes the words, so this code quotes nothing.
function encodeItems(values, take = null) {
  const enc = new TextEncoder();
  const parts = [];
  let size = 0;
  const head = (kind, n) => {
    const b = new Uint8Array(8);
    const v = new DataView(b.buffer);
    v.setUint32(0, kind, true);
    v.setUint32(4, n, true);
    parts.push(b);
    size += 8;
  };
  const add = (v) => {
    if (typeof v === "string" || typeof v === "number" || typeof v === "bigint" || typeof v === "boolean") {
      const b = enc.encode(String(v));
      head(0, b.length);
      parts.push(b);
      size += b.length;
    } else if (typeof v === "function" && take) {
      head(1, take(v));
    } else if (Array.isArray(v)) {
      const items = Array.from(v);
      head(2, items.length);
      for (const one of items) add(one);
    } else {
      throw new TypeError(`call: an argument must be a string, a number, a boolean, a function, or an array, not ${v === null ? "null" : typeof v}`);
    }
  };
  for (const v of values) add(v);
  const out = new Uint8Array(size);
  let at = 0;
  for (const b of parts) { out.set(b, at); at += b.length; }
  return out;
}

// The texts of the records of src/jscall.zig: a u32 count of bytes, and
// the bytes.
function records(bytes) {
  const dec = new TextDecoder("utf-8", { ignoreBOM: true });
  const v = new DataView(bytes.buffer, bytes.byteOffset, bytes.length);
  const out = [];
  for (let at = 0; at + 4 <= bytes.length;) {
    const n = v.getUint32(at, true);
    out.push(dec.decode(bytes.subarray(at + 4, at + 4 + n)));
    at += 4 + n;
  }
  return out;
}

// The commands of an app as methods: `p.NAME(...args)` runs `NAME ...args`,
// and `p.NAME.SUB(...args)` runs `NAME SUB ...args`. `run` gets the words.
// `then` is no property, so `await` of a proxy ends.
function commandProxy(run, prefix = []) {
  return new Proxy((...args) => run([...prefix, ...args]), {
    get: (_, prop) => (typeof prop !== "string" || prop === "then" ? undefined : commandProxy(run, [...prefix, prop])),
  });
}

/// Starts ztk.wasm on a canvas. `mount` is the API for a page. Options:
/// module or wasm (the module, or the URL of ztk.wasm), renderer ("auto",
/// "webgpu", "webgl2", or "cpu"), colorSpace ("srgb" or "display-p3" for
/// WebGPU), loop (false: the page calls frame()), dark (true, false, or undefined for the
/// color scheme of the page), width and height (a fixed logical size),
/// scale (in place of devicePixelRatio), transparent (true: the canvas has
/// alpha, so a clear background of the toplevel shows the page under it),
/// log (gets the text of puts and the errors), fonts (the URL of the
/// folder of the font files, by default fonts/ next to ztk.wasm), and
/// touch (true or false for `tk touchscreen`; by default true when the
/// browser reports touch points or a coarse pointer), and computeLimit
/// and memLimit (the compute units and the bytes of each eval and of each
/// frame: a page that shows the code of others sets them).
export async function start(firstCanvas, options = {}) {
  let canvas = firstCanvas;
  const enc = new TextEncoder();
  const dec = new TextDecoder();
  let ex = null;
  // The exports of the instance itself.
  let raw = null;
  const log = options.log || ((t) => console.log(t));
  // A vwait or a tkwait of a script (a dialog) suspends the module with
  // the JavaScript Promise Integration (JSPI): ztk_frame_async and
  // ztk_eval_async run through WebAssembly.promising, and ztk_wait is
  // the suspending import. In the time of a suspension, ztk_wait draws
  // the scene of each step of the wait, and the frame loop of the page
  // runs no frame of its own. With no JSPI, a wait of a script ends with
  // an error, as before.
  const jspi = typeof WebAssembly.Suspending === "function" && typeof WebAssembly.promising === "function";
  // The count of calls of the module that wait for a frame (suspended) or run.
  let busy = 0;
  // True after the call that runs began to wait for an event (waitFrame).
  let waits = false;
  // The functions that hear of a new value of `busy` or of `waits`.
  let hears = [];
  const tell = () => { const all = hears; hears = []; for (const f of all) f(); };
  const ended = () => { busy--; waits = false; tell(); };
  // The count of functions of the page that the module calls now, such as
  // a callback or `log`. Their calls count down from the rest of the
  // limit of the call around them.
  let inside = 0;
  // Waits until no call of the module runs, or until one waits for an
  // event. The module has one stack, so a call that can suspend starts
  // after each frame of the module left it: also after a synchronous
  // call, which `busy` does not count.
  const idle = async () => {
    if (inside > 0) await null;
    while (busy > 0 && !waits) await new Promise((res) => hears.push(res));
  };
  const waitFrame = async (n) => {
    waits = true;
    tell();
    // After destroy() the stack of the module stays suspended.
    const never = () => new Promise(() => {});
    if (signal.aborted) await never();
    if (n >= 0) draw(n);
    drawPops();
    await new Promise((res) => requestAnimationFrame(res));
    if (signal.aborted) await never();
    setScreen();
    return performance.now();
  };
  // The built-in fonts. Inter, a variable font with each weight, comes
  // before the script starts. With JSPI, the monospace font comes at its
  // first use:
  // the module suspends in ztk_font_wait while the page fetches the file,
  // so a text never draws with another font in place of its own. With no
  // JSPI, or with frames that the page calls itself (loop false, which
  // cannot suspend), both come before the start.
  // The folder of the fonts: the option fonts, else fonts/ next to the
  // module of the option wasm, else the files next to this file.
  const fontBase = options.fonts || options.wasm
    ? new URL(options.fonts || "fonts/", new URL(String(options.wasm || wasmURL()), globalThis.location?.href))
    : null;
  const fontURL = (slot) => (fontBase ? new URL(FONT_FILES[slot], fontBase) : fontURLs()[slot]);
  const given = FONT_FILES.map(() => false);
  const giveFont = async (slot) => {
    const b = await fontBytes(fontURL(slot));
    if (given[slot] || !ex.ztk_font_set) return;
    const p = ex.ztk_alloc(b.length);
    new Uint8Array(ex.memory.buffer, p, b.length).set(b);
    if (!ex.ztk_font_set(slot, p, b.length)) ex.ztk_free(p, b.length);
    given[slot] = true;
  };
  // The parts of the module that load at their first use (ztk#845).
  let givePart = async () => 0;
  // The decode of JPEG, WebP, AVIF, and HEIF by the browser (ztk#851):
  // the module waits in ztk_image_decode, so image create gives its
  // image at once. The pixels wait here for ztk_image_pixels.
  let decoded = null;
  // The RGBA pixels of image bytes: { w, h, data }, or 1 for bytes that
  // the browser cannot decode, 2 for more than max pixels.
  const decodeBytes = async (bytes, max) => {
    let bmp;
    try {
      // The native decoders show no EXIF orientation and no color profile.
      bmp = await createImageBitmap(new Blob([bytes]), { imageOrientation: "none", premultiplyAlpha: "none", colorSpaceConversion: "none" });
    } catch {
      return 1;
    }
    const w = bmp.width, h = bmp.height;
    if (w * h > max) { bmp.close(); return 2; }
    const g = new OffscreenCanvas(w, h).getContext("2d", { willReadFrequently: true });
    g.drawImage(bmp, 0, 0);
    bmp.close();
    return { w, h, data: g.getImageData(0, 0, w, h).data };
  };
  const decodeImage = async (p, n, max, sizePtr) => {
    decoded = null;
    const r = await decodeBytes(new Uint8Array(ex.memory.buffer, p, n).slice(), max);
    if (typeof r === "number") return r;
    decoded = r.data;
    new Uint32Array(ex.memory.buffer, sizePtr, 2).set([r.w, r.h]);
    return 0;
  };
  // The images of the app of a bundle, decoded before its script starts,
  // so that image create finds them in each browser and in each call.
  const prepareImages = async () => {
    if (!ex.ztk_bundle_images || typeof createImageBitmap !== "function") return;
    const n = ex.ztk_bundle_images();
    const files = [];
    for (let i = 0; i < n; i++) files.push(new Uint8Array(ex.memory.buffer, ex.ztk_bundle_image_ptr(i), ex.ztk_bundle_image_len(i)).slice());
    const all = await Promise.all(files.map((b) => decodeBytes(b, 16384 * 16384)));
    all.forEach((r, i) => {
      if (typeof r === "number") return;
      const p = ex.ztk_image_put(i, r.w, r.h);
      if (p) new Uint8Array(ex.memory.buffer, p, r.data.length).set(r.data);
    });
    ex.ztk_bundle_images_done();
  };
  // The browser pickers of the file dialogs (ztk#902, ztk#786, ztk#2343).
  // The kind: 0 one file and 1 more files (the device button of the open
  // box), 2 a folder (tk_chooseDirectory), 3 a save (the device button of
  // the save box). The files of an open
  // go to /picked of the files in memory, with their folder for kind 2;
  // the count of the files, 0 for a cancel. A save opens
  // showSaveFilePicker where the browser has it, and keeps its file for
  // the close of /downloads/NAME; -1 for a cancel, 0 with no such dialog
  // (the close then downloads the file).
  const saveHandles = new Map();
  const pickFiles = async (kind, p, n) => {
    const text = dec.decode(new Uint8Array(ex.memory.buffer, p, n));
    if (kind === 3) {
      if (typeof globalThis.showSaveFilePicker !== "function") return 0;
      try {
        saveHandles.set("downloads/" + text, await globalThis.showSaveFilePicker({ suggestedName: text }));
        return 1;
      } catch (e) {
        if (e && e.name === "AbortError") return -1;
        log("ztk: showSaveFilePicker: " + e);
        return 0;
      }
    }
    return new Promise((resolve) => {
      const input = document.createElement("input");
      input.type = "file";
      input.multiple = kind === 1;
      if (kind === 2) input.webkitdirectory = true;
      else if (text) input.accept = text;
      input.addEventListener("cancel", () => resolve(0));
      input.addEventListener("change", async () => {
        let count = 0;
        for (const f of input.files) {
          const name = kind === 2 && f.webkitRelativePath ? f.webkitRelativePath : f.name;
          const data = new Uint8Array(await f.arrayBuffer());
          if (withBytes(name, (pn, nn) => withBytes(data, (pd, nd) => ex.ztk_fs_pick(pn, nn, pd, nd, Math.floor(f.lastModified / 1000)))) === 0) count++;
        }
        resolve(count);
      });
      input.click();
    });
  };
  // The share sheet of ztk::share::sheet (ztk#1004): navigator.share,
  // with the end of its promise for the module.
  const canShare = typeof navigator !== "undefined" && typeof navigator.share === "function";
  const share = (tp, tn, up, un) => {
    const data = {};
    if (tn) data.text = dec.decode(new Uint8Array(ex.memory.buffer, tp, tn));
    if (un) data.url = dec.decode(new Uint8Array(ex.memory.buffer, up, un));
    if (typeof navigator.canShare === "function" && !navigator.canShare(data)) return 1;
    const end = (status) => { ex.ztk_share_end(status); wake(); };
    navigator.share(data).then(() => end(0), (e) => {
      if (!e || e.name !== "AbortError") log("ztk: navigator.share: " + e);
      end(1);
    });
    return 0;
  };
  // The calls of the iframes of ztk::webview: the host is made with the layers below.
  let webviewOp = () => {};
  const imports = {
    env: {
      ztk_webview: (op, id, a, an, b, bn) => {
        const m = new Uint8Array(ex.memory.buffer);
        webviewOp(op, id, dec.decode(m.subarray(a, a + an)), dec.decode(m.subarray(b, b + bn)));
      },
      ztk_font_wait: jspi ? new WebAssembly.Suspending(giveFont) : () => {},
      ztk_part_wait: jspi ? new WebAssembly.Suspending((id) => givePart(id)) : () => 0,
      ztk_pick: jspi ? new WebAssembly.Suspending(pickFiles) : () => 0,
      ztk_share: share,
      ztk_js_call: (id, p, n) => callFunction(id, new Uint8Array(ex.memory.buffer, p, n)),
      ztk_js_drop: (id) => forgetFunction(id),
      ...browserText(() => ex.memory),
      ztk_now_ms: () => performance.now(),
      ztk_print: (p, n) => { inside++; try { log(dec.decode(new Uint8Array(ex.memory.buffer, p, n))); } finally { inside--; } },
      ztk_wait: jspi ? new WebAssembly.Suspending(waitFrame) : () => performance.now(),
      ztk_image_decode: jspi && typeof createImageBitmap === "function" ? new WebAssembly.Suspending(decodeImage) : () => 3,
      ztk_image_pixels: (p) => {
        if (p && decoded) new Uint8Array(ex.memory.buffer, p, decoded.length).set(decoded);
        decoded = null;
      },
    },
  };
  // A page with several demos compiles the module one time and gives it as options.module.
  const module = options.module || await compileModule(options.wasm);
  let web = null;
  addDomImport(module, imports, () => null, () => web?.bridge ?? null);
  const threads = threadHost(() => ex, options, (t) => log(t));
  addThreadImport(module, imports, threads);
  const instance = await WebAssembly.instantiate(module, imports);
  // The calls that give the module no input: the frames, the reads of
  // the scene and of the layers, the limits, the reads of the changed
  // files, the memory, and the exports of WebAssembly.promising,
  // which need the function of the module itself. Each other call can
  // bring work, so it wakes the frame loop, which rests while the module
  // needs no frame (`ztk_next_ms`).
  const quiet = new Set(["memory", "ztk_cursor", "ztk_frame", "ztk_frame_async", "ztk_eval_async", "ztk_call_async", "ztk_js_reply", "ztk_js_has", "ztk_next_ms", "ztk_quads", "ztk_scene_width",
    "ztk_scene_height", "ztk_clear_color", "ztk_atlas", "ztk_atlas_version", "ztk_images", "ztk_image_rows", "ztk_image", "ztk_result_ptr",
    "ztk_result_len", "ztk_alloc", "ztk_free", "ztk_bundle_images", "ztk_bundle_image_ptr", "ztk_bundle_image_len", "ztk_image_put", "ztk_bundle_images_done", "ztk_font_set", "ztk_a11y", "ztk_a11y_ptr", "ztk_announced", "ztk_announced_ptr", "ztk_popups", "ztk_popup_image", "ztk_popup_rect",
    "ztk_draws", "ztk_frames", "ztk_screen", "ztk_zoom", "ztk_clock", "ztk_time_origin", "ztk_zone", "ztk_locale",
    "ztk_layers", "ztk_layer_rect", "ztk_layer_image", "ztk_webviews", "ztk_webview_places", "ztk_set_limits", "ztk_fs_changes", "ztk_fs_get", "ztk_fs_mtime"]);
  let wake = () => {};
  // While the loop rests, the clock of the module stays at the last
  // frame: a call first sets it to now. A page that calls frame() itself
  // (loop false) keeps its own times.
  raw = instance.exports;
  const clock = options.loop === false || !raw.ztk_clock ? () => {} : () => raw.ztk_clock(performance.now());
  // The exports object of the instance is frozen, so the page gets a
  // plain object with the same names.
  ex = Object.fromEntries(Object.entries(raw).map(([k, v]) =>
    [k, typeof v !== "function" || quiet.has(k) ? v : (...a) => { clock(); const r = v(...a); wake(); return r; }]));

  // Each listener of the page and of the canvas goes away with destroy().
  const life = new AbortController();
  const signal = life.signal;
  // Resolves when the app is destroyed: a call that waits in a dialog
  // then ends for the page, and its stack in the module stays suspended.
  const destroyed = new Promise((res) => signal.addEventListener("abort", () => res(null), { once: true }));
  const dark = matchMedia("(prefers-color-scheme: dark)");
  // The scheme of the page: data-theme="light" or "dark" on <html> (the
  // theme button of the site) wins over the scheme of the system.
  const pageDark = () => {
    const t = document.documentElement.dataset.theme;
    return t === "dark" ? true : t === "light" ? false : dark.matches;
  };
  const reduce = matchMedia("(prefers-reduced-motion: reduce)");
  let forceDark = options.dark;
  // The window of the script starts with the size of the element that
  // holds the canvas, or with a fixed logical size (options.width and
  // options.height) that the page shows at the size it gave the canvas.
  // The toplevel then takes its own size, as in Tk (geometry propagation),
  // so the canvas gets its CSS size from the scene after each frame:
  // the scene width times k / scale, where k is the count of CSS pixels in
  // one logical pixel. The backing store is the scene in device pixels.
  // So the window keeps its aspect ratio and is sharp at each
  // devicePixelRatio.
  // A script can zoom its window (`wm attributes -zoom`, as `ztk::game
  // view` does to fit a game). The module then divides the size that the
  // page gave by the zoom and draws at the scale of the page times the
  // zoom, as a phone does. The scene keeps its count of pixels, so the
  // canvas keeps its size on the page.
  const fixed = Boolean(options.width && options.height);
  const host = canvas.parentElement;
  const size = () => {
    if (fixed) return [options.width, options.height];
    const r = host.getBoundingClientRect();
    return [Math.max(1, Math.round(r.width)), Math.max(1, Math.round(r.height))];
  };
  let k = 1;
  // The scale of the last frame: the backing store is the scene at this
  // scale. It is the scale of the page times the zoom of the window in
  // that frame, drawnZoom.
  let drawnScale = 0;
  let drawnZoom = 1;
  if (fixed) {
    const r = canvas.getBoundingClientRect();
    if (r.width > 0) k = r.width / options.width;
  }
  const scaleNow = () => options.scale || devicePixelRatio * k;
  const [w0, h0] = size();
  // A module of a build before ztk#845 has its fonts inside.
  if (ex.ztk_font_set) {
    const now = jspi && options.loop !== false ? [0] : FONT_FILES.map((_, slot) => slot);
    await Promise.all(now.map(giveFont));
  }
  const parts = moduleParts(module, raw, options.wasm, log);
  givePart = parts.give;
  // A page whose calls cannot wait takes each part before the start.
  if (!jspi || options.loop === false) await parts.all();
  // `tk touchscreen`: a phone or a tablet, or a screen with touch points.
  const touch = options.touch ?? (navigator.maxTouchPoints > 0 || matchMedia("(pointer: coarse)").matches);
  // `clock` has the time and the time zone of the page (ztk#1057). A
  // module of an older build has no such exports.
  if (ex.ztk_time_origin) {
    ex.ztk_time_origin(performance.timeOrigin);
    const zone = new TextEncoder().encode(Intl.DateTimeFormat().resolvedOptions().timeZone || "");
    if (zone.length > 0) {
      const p = ex.ztk_alloc(zone.length);
      new Uint8Array(ex.memory.buffer, p, zone.length).set(zone);
      ex.ztk_zone(p, zone.length);
      ex.ztk_free(p, zone.length);
    }
  }
  // msgcat starts in the language of the page (ztk#1068).
  if (ex.ztk_locale) {
    const lang = new TextEncoder().encode((navigator.languages && navigator.languages[0]) || navigator.language || "");
    if (lang.length > 0 && lang.length <= 96) {
      const p = ex.ztk_alloc(lang.length);
      new Uint8Array(ex.memory.buffer, p, lang.length).set(lang);
      ex.ztk_locale(p, lang.length);
      ex.ztk_free(p, lang.length);
    }
  }
  ex.ztk_share_has?.(canShare);
  // The keys follow the system of the user: Command on a Mac, as in a
  // native app there, and Control elsewhere (ztk#2369).
  ex.ztk_host_mac?.(/Mac|iPhone|iPad/.test(navigator.platform || navigator.userAgent));
  if (!ex.ztk_init(w0, h0, scaleNow(), forceDark ?? pageDark(), reduce.matches, Boolean(touch))) throw new Error("ztk_init failed");
  ex.ztk_fs_epoch?.(Date.now() - performance.now());
  dark.addEventListener("change", () => forceDark == null && ex.ztk_dark(pageDark()), { signal });
  document.addEventListener("themechange", () => forceDark == null && ex.ztk_dark(pageDark()), { signal });
  reduce.addEventListener("change", () => ex.ztk_reduce_motion(reduce.matches), { signal });
  // A hidden page pauses the loop of ztk::game, as an app in the background does.
  document.addEventListener("visibilitychange", () => ex.ztk_visible?.(!document.hidden), { signal });

  // The files in memory (ztk#902, ztk#2343). /appdata (`tk appdata`) and
  // /documents (`tk documents`, the first place of the file box) are
  // saved in IndexedDB under the key options.storage (the default: the
  // path of the page; false: no save), and a file of /downloads (the
  // device button of the save box) goes to the file of the save dialog,
  // or is downloaded, when the script closes it.
  let storage = options.storage === false || typeof indexedDB === "undefined" ? null : String(options.storage ?? location.pathname);
  let db = null;
  const openDB = () => db || (db = new Promise((resolve, reject) => {
    const req = indexedDB.open("ztk-files", 1);
    req.onupgradeneeded = () => req.result.createObjectStore("files");
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  }));
  const done = (req) => new Promise((resolve, reject) => { req.onsuccess = () => resolve(req.result); req.onerror = () => reject(req.error); });
  // Puts the saved files of /appdata and /documents into memory, before the scripts run.
  // Chrome with --virtual-time-budget (a screenshot tool) does not wait
  // for IndexedDB: the budget ends before the read does, and the app
  // never starts (ztk#2261). So the read gets loadWaitMs on the clock of
  // the page. After that time the app starts with no saved files, and it
  // saves no file, so that the files of the last visit stay as they are.
  const loadWaitMs = 1000;
  const loadFiles = async () => {
    if (!storage || !ex.ztk_fs_load) return 0;
    const read = (async () => {
      const store = (await openDB()).transaction("files").objectStore("files");
      const range = IDBKeyRange.bound([storage, ""], [storage, "\uffff"]);
      return Promise.all([done(store.getAllKeys(range)), done(store.getAll(range))]);
    })();
    let timer;
    const wait = new Promise((res) => { timer = setTimeout(() => res(null), loadWaitMs); });
    const got = await Promise.race([read, wait]).finally(() => clearTimeout(timer));
    if (got == null) {
      log(`ztk: the saved files of /appdata and /documents did not load in ${loadWaitMs} ms; the app starts without them and saves no file`);
      storage = null;
      read.catch(() => {});
      return 0;
    }
    const [keys, values] = got;
    keys.forEach(([, path], i) => {
      const v = values[i];
      withBytes(path, (pp, pn) => v.dir ? ex.ztk_fs_load(pp, pn, 0, -1, 0) : withBytes(v.data, (pd, nd) => ex.ztk_fs_load(pp, pn, pd, nd, v.mtime)));
    });
    return keys.length;
  };
  let saving = Promise.resolve();
  const download = (path, data) => {
    const url = URL.createObjectURL(new Blob([data]));
    const a = document.createElement("a");
    a.href = url;
    a.download = path.slice(path.lastIndexOf("/") + 1);
    a.click();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  };
  // Writes a file of /downloads to the file of its save dialog. A failed
  // write downloads it.
  const writeSaved = (path, data) => {
    const h = saveHandles.get(path);
    saving = saving.then(async () => {
      try {
        const w = await h.createWritable();
        await w.write(data);
        await w.close();
      } catch (e) {
        log("ztk: the save of " + path + ": " + e);
        download(path, data);
      }
    });
  };
  // Reads the changes of the scripts: saves /appdata and /documents, and
  // writes or downloads the files of /downloads.
  const savedTops = ["appdata", "documents"];
  const saveFiles = () => {
    if (!ex.ztk_fs_changes || ex.ztk_fs_changes() === 0) return;
    const paths = result().split("\n").filter((p) => p);
    const writes = [];
    for (const path of paths) {
      const kind = withBytes(path, (p, n) => ex.ztk_fs_get(p, n));
      const data = kind === 0 ? new Uint8Array(ex.memory.buffer, ex.ztk_result_ptr(), ex.ztk_result_len()).slice() : null;
      if (path.startsWith("downloads/") && kind === 0) (saveHandles.has(path) ? writeSaved : download)(path, data);
      if (!storage || !savedTops.some((top) => path === top || path.startsWith(top + "/"))) continue;
      const mtime = kind === 0 ? withBytes(path, (p, n) => ex.ztk_fs_mtime(p, n)) : 0;
      writes.push({ path, kind, data, mtime });
    }
    if (writes.length === 0) return;
    saving = saving.then(async () => {
      const tx = (await openDB()).transaction("files", "readwrite");
      const store = tx.objectStore("files");
      for (const w of writes) {
        if (w.kind < 0) {
          store.delete([storage, w.path]);
          store.delete(IDBKeyRange.bound([storage, w.path + "/"], [storage, w.path + "/\uffff"]));
        } else {
          store.put(w.kind === 0 ? { data: w.data, mtime: w.mtime } : { dir: true }, [storage, w.path]);
        }
      }
      await new Promise((resolve, reject) => { tx.oncomplete = resolve; tx.onerror = () => reject(tx.error); });
    }).catch((e) => log("ztk: the save of the files: " + e));
  };
  // Turns on open, file, and glob, for a page script with no manifest.
  // Puts a file in the memory file system of the app (after allowFiles),
  // with the folders above it: a project folder of an example (ztk#2424).
  const putFile = (path, text) => {
    if (!ex.ztk_fs_load) throw new Error("ztk_fs_load: no memory file system");
    if (withBytes(path, (pp, pn) => withBytes(text, (pd, nd) => ex.ztk_fs_load(pp, pn, pd, nd, Date.now()))) !== 0) throw new Error(`ztk_fs_load: ${path}`);
  };
  const allowFiles = () => { if (ex.ztk_fs_allow && ex.ztk_fs_allow() !== 0) throw new Error("ztk_fs_allow: out of memory"); };
  // The grants "web:GROUP" (webGrants). The events of the bridge run
  // after the current task, as the events of the page do.
  let webQueued = false;
  const allowWeb = async (allow) => {
    let w = null;
    const drain = () => {
      webQueued = false;
      if (signal.aborted || !w) return;
      for (const ev of w.bridge.take()) {
        if (signal.aborted) break;
        try {
          // Each event starts with its own limits, as each eval and frame does.
          limits();
          if (webEvent(w, withBytes, ex, ev) !== 0) log("ztk: web:: event: " + result());
        } catch (e) {
          log("ztk: web:: event: " + (e && e.message ? e.message : String(e)));
        }
      }
    };
    w = await webGrants(ex, allow, { web: options.web, webRoot: options.webRoot, kick: () => { if (!webQueued) { webQueued = true; setTimeout(drain, 0); } } });
    if (w) allowWebGroups(w, withBytes, ex, result);
    web = w;
    return w;
  };

  // Puts a string (as UTF-8) or a Uint8Array into the memory of the module for f.
  const withBytes = (text, f) => {
    const b = typeof text === "string" ? enc.encode(text) : text;
    const p = ex.ztk_alloc(Math.max(b.length, 1));
    if (!p) throw new Error("ztk_alloc: out of memory");
    new Uint8Array(ex.memory.buffer, p, b.length).set(b);
    try { return f(p, b.length); } finally { ex.ztk_free(p, Math.max(b.length, 1)); }
  };
  const result = () => dec.decode(new Uint8Array(ex.memory.buffer, ex.ztk_result_ptr(), ex.ztk_result_len()));
  // The compute limit and the memory limit of each call of the page
  // (options.computeLimit and options.memLimit): each eval and each
  // frame counts down from them.
  const limited = options.computeLimit != null || options.memLimit != null;
  const limits = () => { if (limited && inside === 0) ex.ztk_set_limits?.(bigLimit(options.computeLimit), bigLimit(options.memLimit)); };
  // With main true, the debug state keeps the place of the text, for the
  // line in the script of a command in a proc (ztk_eval_main).
  const evalScript = (text, main = false) => {
    limits();
    const code = withBytes(text, (p, n) => (main ? ex.ztk_eval_main : ex.ztk_eval)(p, n));
    const r = result();
    saveFiles();
    if (code !== 0) log("error: " + r);
    return { ok: code === 0, result: r };
  };
  // evalScript in a call that can suspend: a dialog of the script waits
  // for its answer, and the promise resolves after the script ends.
  const evalAsyncExport = jspi ? WebAssembly.promising(ex.ztk_eval_async) : null;
  const evalAsync = async (text, main = false) => {
    if (evalAsyncExport && inside > 0) {
      await idle();
      if (signal.aborted) return { ok: false, result: "the app was destroyed" };
    }
    if (!evalAsyncExport || busy > 0) return evalScript(text, main);
    const b = enc.encode(text);
    const p = ex.ztk_alloc(Math.max(b.length, 1));
    new Uint8Array(ex.memory.buffer, p, b.length).set(b);
    busy++;
    limits();
    let code;
    try { code = await Promise.race([evalAsyncExport(p, b.length, main), destroyed]); } finally { ended(); }
    if (signal.aborted) return { ok: false, result: "the app was destroyed" };
    wake();
    ex.ztk_free(p, Math.max(b.length, 1));
    const r = result();
    saveFiles();
    if (code !== 0) log("error: " + r);
    return { ok: code === 0, result: r };
  };

  // The commands of Tcl as calls (ztk#1138). The page gives the words of
  // one command as items (encodeItems), and the module makes the list of
  // words, so no script text exists.
  // A function has one id while the module has a command for it.
  const functions = new Map();
  const functionIds = new Map();
  let nextFunction = 1;
  const forgetFunction = (id) => { functionIds.delete(functions.get(id)); functions.delete(id); };
  // The items of `words`, and `settle`, which drops each new function that
  // the module made no command for.
  const takeWords = (words) => {
    const fresh = [];
    const settle = () => { for (const id of fresh) if (!ex.ztk_js_has(id)) forgetFunction(id); };
    try {
      const bytes = encodeItems(words, (f) => {
        let id = functionIds.get(f);
        if (id === undefined) {
          id = nextFunction++;
          functions.set(id, f);
          functionIds.set(f, id);
          fresh.push(id);
        }
        return id;
      });
      return { bytes, settle };
    } catch (e) {
      settle();
      throw e;
    }
  };
  const checkCall = (words) => {
    if (signal.aborted) throw new Error("the app was destroyed");
    if (!ex.ztk_call) throw new Error("call: this ztk.wasm has no ztk_call (an older build)");
    if (words.length === 0) throw new TypeError("call: no command name");
  };
  // The value of a call that ended with `code`, or its error.
  const answer = (code) => {
    // The files of saveFiles come through the same memory, so this is a copy.
    const bytes = new Uint8Array(ex.memory.buffer, ex.ztk_result_ptr(), ex.ztk_result_len()).slice();
    saveFiles();
    if (code === 0) return new TextDecoder("utf-8", { ignoreBOM: true }).decode(bytes);
    const [message, errorCode, info] = records(bytes);
    throw new TclError(message, errorCode, info);
  };
  const callExport = jspi && ex.ztk_call_async ? WebAssembly.promising(ex.ztk_call_async) : null;
  const callAsync = async (...given) => {
    checkCall(given);
    const name = given[0];
    if (!callExport) throw new Error(`${name}: this browser has no JavaScript Promise Integration (JSPI), so a call cannot wait`);
    // The page can change an array before the call starts.
    const copy = (v) => (Array.isArray(v) ? Array.from(v, copy) : v);
    const words = given.map(copy);
    if (inside > 0 || busy > 0) {
      await idle();
      checkCall(words);
      // Another call can start before this one goes on.
      while (busy > 0 && !waits) await idle();
      if (busy > 0) throw new Error(`${name}: another call of the app waits, so this call cannot wait`);
      checkCall(words);
    }
    const { bytes, settle } = takeWords(words);
    const n = bytes.length;
    const p = ex.ztk_alloc(n);
    if (!p) { settle(); throw new Error("ztk_alloc: out of memory"); }
    new Uint8Array(ex.memory.buffer, p, n).set(bytes);
    busy++;
    limits();
    let code;
    try { code = await Promise.race([callExport(p, n), destroyed]); } finally { ended(); }
    checkCall(words);
    wake();
    ex.ztk_free(p, n);
    settle();
    return answer(code);
  };
  const call = (...words) => {
    checkCall(words);
    const { bytes, settle } = takeWords(words);
    let code;
    try {
      limits();
      code = withBytes(bytes, (p, n) => ex.ztk_call(p, n));
    } finally {
      settle();
    }
    return code === 2 ? callAsync(...words) : answer(code);
  };
  const tcl = commandProxy((words) => call(...words));
  // The import ztk_js_call: runs a function with its arguments as
  // strings. An error of the function is the error of its command. No
  // error goes through the frames of the module.
  const callFunction = (id, args) => {
    const texts = records(args);
    let code = 0;
    let item;
    inside++;
    try {
      if (inside > 100) throw new Error("too many nested calls of JavaScript functions");
      const f = functions.get(id);
      const v = f(...texts);
      // An object, such as the promise of an async function, has no text.
      item = encodeItems([v == null || typeof v === "function" || (typeof v === "object" && !Array.isArray(v)) ? "" : v]);
    } catch (e) {
      code = 1;
      let message = "error in a JavaScript function";
      try { message = String(e?.message ?? e); } catch { /* the value has no text */ }
      item = encodeItems([message]);
    } finally {
      inside--;
    }
    try { withBytes(item, (p, n) => ex.ztk_js_reply(p, n)); } catch { return 1; }
    return code;
  };

  // The renderer. "auto" selects the first one that the browser has. A
  // canvas has one context type, so WebGPU asks for its device before it
  // gets the context of the canvas. A forced renderer that the browser
  // does not have rejects.
  const query = globalThis.location ? new URLSearchParams(location.search).get("renderer") : null;
  const want = options.renderer || query || "auto";
  let lastN = 0;
  const makers = {
    webgpu: () => createWebGPU(canvas, ex, { colorSpace: options.colorSpace, transparent: Boolean(options.transparent), restored: () => draw(lastN), failed: (why) => fallback(why) }),
    // A failed WebGPU start can restart the GPU process of the browser,
    // and WebGL 2 has no context for a short time after it. The page
    // then asks again 3 times, 200 ms apart.
    webgl2: async () => {
      for (let i = 0; ; i++) {
        const r = webgl2(canvas, ex, Boolean(options.transparent));
        if (r || i === 3 || !webgpuFailed) return r;
        await new Promise((res) => setTimeout(res, 200));
      }
    },
    cpu: () => cpu(canvas, ex, Boolean(options.transparent)),
  };
  if (want !== "auto" && !makers[want]) throw new Error(`ztk: no renderer "${want}"`);
  let renderer = null;
  for (const name of want === "auto" ? renderers : [want]) {
    if (name === "webgpu" && want === "auto" && webgpuFailed) continue;
    try {
      renderer = await makers[name]();
    } catch (e) {
      if (want !== "auto") throw e;
      if (name === "webgpu") webgpuFailed = true;
      console.warn(`ztk: the renderer ${name} failed: ${e}`);
    }
    if (renderer || want !== "auto") break;
  }
  const names = { webgpu: "WebGPU", webgl2: "WebGL 2", cpu: "a 2D canvas" };
  if (!renderer) throw new Error(want === "auto" ? "ztk: WebGPU, WebGL 2, and a 2D canvas are not available" : `ztk: ${names[want]} is not available`);
  if (!logged) {
    logged = true;
    console.info(`ztk: the renderer is ${renderer.name}`);
  }

  // A WebGPU canvas can stay blank on the screen, as on some
  // software adapters. The first frame of WebGPU goes into a 1 by 1 2D
  // canvas: an opaque canvas gives an alpha of 255 there, and a blank one
  // gives 0. A blank first frame, a GPU error, or a loss with no new
  // device makes the page render with WebGL 2, or with the CPU renderer
  // when WebGL 2 is not there. A canvas has one context type, so a new
  // canvas goes in the place of the old one. A forced "webgpu" stays.
  let firstFrame = true;
  const blank = () => {
    try {
      const probe = document.createElement("canvas");
      probe.width = probe.height = 1;
      const g = probe.getContext("2d", { willReadFrequently: true });
      g.drawImage(canvas, 0, 0, 1, 1);
      return g.getImageData(0, 0, 1, 1).data[3] === 0;
    } catch (_) {
      return false;
    }
  };
  let falling = false;
  const fallback = (why) => {
    if (falling || renderer?.name !== "webgpu" || want === "webgpu" || signal.aborted) return;
    falling = true;
    webgpuFailed = true;
    console.warn(`ztk: WebGPU ${why}, so the renderer is now WebGL 2`);
    renderer.destroy();
    const next = canvas.cloneNode(false);
    canvas.replaceWith(next);
    canvas = next;
    bindCanvas();
    renderer = null;
    (async () => {
      try { renderer = await makers.webgl2(); } catch (_) { /* no WebGL 2 */ }
      renderer ??= cpu(canvas, ex);
      falling = false;
      draw(lastN);
    })();
  };

  // zoom(s) shows the window at s CSS pixels for each logical pixel and
  // draws it at the scale s * devicePixelRatio, so a page that shows a
  // large window in a small place gets a sharp picture. A CSS transform
  // would scale the backing store and blur each line. zoom() gives s.
  const zoom = (s) => {
    if (s === undefined) return k;
    if (!(s > 0) || Math.abs(s - k) < 1e-4) return k;
    k = s;
    ex.ztk_scale(scaleNow());
    return k;
  };

  const draw = (n, show = false) => {
    lastN = n;
    // No renderer while a fallback waits for WebGL 2.
    if (!renderer) return;
    const w = ex.ztk_scene_width(), h = ex.ztk_scene_height();
    const sc = scaleNow();
    if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; }
    // A module of a build before ztk#2541 has no ztk_zoom: the page
    // then reads no zoom, as before.
    drawnZoom = ex.ztk_zoom ? ex.ztk_zoom() : 1;
    drawnScale = sc * drawnZoom;
    const cw = `${(w * k) / sc}px`, ch = `${(h * k) / sc}px`;
    if (canvas.style.width !== cw || canvas.style.height !== ch) { canvas.style.width = cw; canvas.style.height = ch; }
    renderer.draw(n, w, h, show);
    if (firstFrame && renderer.name === "webgpu") {
      firstFrame = false;
      if (blank()) return fallback("rendered a blank frame");
      // The check reads the canvas in the task of the draw. Safari then
      // shows a black canvas in place of that frame until the next one
      // (issue 674), so the first frame draws once more.
      renderer.draw(n, w, h, true);
    }
    updateA11y();
  };

  // Input. The keyboard focus is on the element of the tree of the widget
  // with the focus (ztk#1224), or on a hidden text area for a widget with
  // no such element, such as a canvas. The two get the same events.
  const on = (target, type, f) => target.addEventListener(type, f, { signal });
  const input = document.createElement("textarea");
  input.setAttribute("aria-hidden", "true");
  // A font of 16 pixels keeps Safari on iOS from a zoom of the page at
  // the focus. The keyboard of a touch screen stays closed (inputmode
  // none): a widget for typed text has a field of the tree.
  input.style.cssText = "position:absolute;left:0;top:0;width:1px;height:1px;opacity:0;pointer-events:none;font-size:16px;";
  input.inputMode = "none";
  input.setAttribute("autocapitalize", "off");
  input.setAttribute("autocomplete", "off");
  input.spellcheck = false;
  canvas.parentElement.style.position ||= "relative";
  canvas.parentElement.appendChild(input);
  const aria = ariaTree(canvas.parentElement);
  const tree = aria.root;
  // An event of the keyboard comes to the text area or to the tree.
  const onKeys = (type, f) => { on(input, type, f); on(tree, type, f); };
  const isField = (el) => el === input || el.tagName === "INPUT" || el.tagName === "TEXTAREA";
  const hasFocus = () => { const a = aria.active(); return a === input || (a !== null && tree.contains(a)); };
  // Gives the focus of the page to the element of the ztk focus.
  let moving = false;
  const focusPage = () => {
    const el = aria.focus ?? input;
    if (aria.active() === el) return;
    moving = true;
    try { el.focus({ preventScroll: true }); } finally { moving = false; }
    aria.restore(el);
  };
  // Tab of the page comes in at the first widget of the app, and
  // Shift-Tab at the last one: 1 or -1 during such a key.
  let tabbing = 0;
  document.addEventListener("keydown", (e) => {
    if (e.key !== "Tab") return;
    tabbing = e.shiftKey ? -1 : 1;
    setTimeout(() => { tabbing = 0; }, 0);
  }, { capture: true, signal });
  // The text area is the stop of the app for Tab of the page. It is none
  // while the app has the focus, so Shift-Tab leaves the app too.
  const tabStop = () => { const t = hasFocus() ? -1 : 0; if (input.tabIndex !== t) input.tabIndex = t; };
  for (const el of [input, tree]) {
    on(el, "focusin", tabStop);
    on(el, "focusout", (e) => { input.tabIndex = e.relatedTarget && (e.relatedTarget === input || tree.contains(e.relatedTarget)) ? -1 : 0; });
  }
  // The text area is no element for a screen reader while it has no focus.
  on(input, "focus", () => {
    input.removeAttribute("aria-hidden");
    if (moving) return;
    if (tabbing && ex.ztk_tab_enter) { ex.ztk_tab_enter(tabbing < 0); updateA11y(); }
    if (aria.focus) focusPage();
  });
  on(input, "blur", () => input.setAttribute("aria-hidden", "true"));
  // The place of an event in logical pixels. It uses the CSS box of the
  // canvas, because a page can stretch the canvas (a width of 100 % in a
  // frame that turns with a phone).
  // The logical pixels of the app in one CSS pixel of the page, on each
  // axis: 1 for a canvas at its own size, and more for a canvas that the
  // page draws smaller (a fixed size, a CSS transform).
  const perCss = (r) => {
    if (!(canvas.width > 0 && canvas.height > 0 && r.width > 0 && r.height > 0 && drawnScale > 0)) return [1 / k, 1 / k];
    return [canvas.width / drawnScale / r.width, canvas.height / drawnScale / r.height];
  };
  const pos = (e) => {
    const r = canvas.getBoundingClientRect();
    const [fx, fy] = perCss(r);
    return [(e.clientX - r.left) * fx, (e.clientY - r.top) * fy];
  };
  // A finger after the first on a touch screen.
  const second = (e) => e.pointerType === "touch" && !e.isPrimary;
  const mods = (e) => ex.ztk_mods(e.shiftKey, e.ctrlKey, e.altKey, e.metaKey);
  // The listeners of the canvas. A fallback of the renderer puts them on the new canvas.
  const bindCanvas = () => {
    on(canvas, "pointermove", (e) => { if (second(e)) return; mods(e); ex.ztk_pointer(...pos(e)); });
    // Only the first finger of a touch screen is the pointer: a second
    // finger (a pinch) sends no event (second).
    on(canvas, "pointerdown", (e) => {
      e.preventDefault();
      if (second(e)) return;
      mods(e); ex.ztk_pointer(...pos(e)); ex.ztk_button([1, 2, 3][e.button] || 1, true);
      try { canvas.setPointerCapture(e.pointerId); } catch (_) { /* a synthetic event has no capture */ }
      takeFocus();
    });
    on(canvas, "pointerup", (e) => {
      if (second(e)) return;
      mods(e); ex.ztk_pointer(...pos(e)); ex.ztk_button([1, 2, 3][e.button] || 1, false);
      openKeyboard(e);
    });
    on(canvas, "pointerleave", () => ex.ztk_leave());
    // deltaMode 0 is pixels: a trackpad, or a wheel that the browser
    // turns into about 100 pixels a step. Those scroll by the pixels, as
    // a page does (#830): the content moves with the fingers, also on a
    // canvas that the page draws smaller (#824). deltaMode 1 is lines, 3
    // to a step, and 2 pages.
    // A pinch also gives <<PinchBegan>>, <<PinchMoved>> with %d the scale
    // since its start, and <<PinchEnded>> (ztk#2422). A step of a wheel
    // with ctrlKey multiplies the scale by exp(-deltaY / 300): a pinch of
    // about 3 to 4 cm of a laptop trackpad zooms 2x. Chrome and Firefox
    // send no end: the pinch ends 150 ms after its last step.
    let pinchScale = 0;
    let pinchTimer = 0;
    const pinchTo = (scale) => {
      if (!ex.ztk_pinch) return;
      if (!pinchScale) ex.ztk_pinch(0, 1);
      pinchScale = scale;
      ex.ztk_pinch(1, scale);
    };
    const pinchEnd = () => { if (pinchScale) ex.ztk_pinch?.(2, pinchScale); pinchScale = 0; };
    canvas.addEventListener("wheel", (e) => {
      e.preventDefault();
      mods(e); ex.ztk_pointer(...pos(e));
      if (e.ctrlKey && e.deltaMode === 0) {
        pinchTo((pinchScale || 1) * Math.exp(-e.deltaY / 300));
        clearTimeout(pinchTimer);
        pinchTimer = setTimeout(pinchEnd, 150);
      }
      // A pinch of a trackpad comes as a wheel with ctrlKey and deltaMode
      // 0: it goes to the wheel with Control, so <Control-MouseWheel>
      // zooms, as on the desktop (ztk#2422). Two fingers that scroll pan.
      if (e.deltaMode === 0 && !e.ctrlKey && ex.ztk_pan) {
        const [fx, fy] = perCss(canvas.getBoundingClientRect());
        ex.ztk_pan(e.deltaX * fx, e.deltaY * fy);
        return;
      }
      const k = e.deltaMode === 1 ? 1 / 3 : e.deltaMode === 2 ? 10 : 1 / 100;
      ex.ztk_wheel(e.deltaX * k, e.deltaY * k);
    }, { passive: false, signal });
    // Safari sends a pinch as gesture events with a scale from the
    // start of the gesture, and zooms the page with no preventDefault.
    // Each change goes to the wheel with Control as a pinch of the other
    // browsers does: a change of 1 in the scale is one wheel step
    // (ztk#2422).
    let gestureScale = 1;
    canvas.addEventListener("gesturestart", (e) => { e.preventDefault(); gestureScale = 1; }, { passive: false, signal });
    canvas.addEventListener("gesturechange", (e) => {
      e.preventDefault();
      ex.ztk_mods(e.shiftKey, true, e.altKey, e.metaKey); ex.ztk_pointer(...pos(e));
      ex.ztk_wheel(0, -(e.scale - gestureScale));
      gestureScale = e.scale;
      if (e.scale > 0) pinchTo(e.scale);
    }, { passive: false, signal });
    canvas.addEventListener("gestureend", (e) => { e.preventDefault(); pinchEnd(); }, { passive: false, signal });
    on(canvas, "contextmenu", (e) => e.preventDefault());
    // Drops of files and text from the desktop or another page
    // (docs/commands/dnd.md). They count only when a widget of the app
    // is a drop target. Otherwise the browser keeps its own handling.
    const accepts = () => ex.ztk_drop_types() !== 0;
    on(canvas, "dragenter", (e) => { if (!accepts()) return; e.preventDefault(); ex.ztk_drag(0, ...pos(e)); });
    on(canvas, "dragover", (e) => {
      if (!accepts()) return;
      e.preventDefault();
      e.dataTransfer.dropEffect = "copy";
      ex.ztk_drag(1, ...pos(e));
    });
    on(canvas, "dragleave", () => { if (accepts()) ex.ztk_drag(2, 0, 0); });
    on(canvas, "drop", (e) => {
      if (!accepts()) return;
      e.preventDefault();
      const [x, y] = pos(e);
      const dt = e.dataTransfer;
      const uris = dt.getData("text/uri-list").split(/\r?\n/).filter((l) => l && !l.startsWith("#")).join("\n");
      dropIn(x, y, [...dt.files], dt.getData("text/plain") || uris);
    });
    watchSize();
  };
  // The page reads the bytes of each file and gives them to the module,
  // which mounts them for the script (ztk_drop). A file past the limits
  // of the module (16 MiB for a file, 32 MiB for a drop, 64 files) is
  // not part of the drop.
  const maxFile = 16 << 20, maxDrop = 32 << 20, maxFiles = 64;
  const dropIn = async (x, y, files, text) => {
    let total = 0;
    for (const f of files.slice(0, maxFiles)) {
      if (f.size > maxFile || total + f.size > maxDrop) { console.warn(`ztk: the file ${f.name} is too large for a drop`); continue; }
      let bytes;
      try { bytes = new Uint8Array(await f.arrayBuffer()); } catch (_) { continue; /* a folder or a file that the browser cannot read */ }
      if (signal.aborted) return;
      if (withBytes(f.name, (np, nl) => withBytes(bytes, (p, l) => ex.ztk_drop_file(np, nl, p, l)))) total += f.size;
    }
    if (signal.aborted) return;
    withBytes(text, (p, l) => ex.ztk_drop(x, y, p, l));
  };
  // A page can show the canvas of a fixed size at another CSS size than
  // the one that this file gives it. k then follows the CSS width of the
  // canvas, so the backing store stays the CSS size times
  // devicePixelRatio, for example after a turn of a phone.
  let sizeWatch = null;
  const watchSize = () => {
    if (!fixed || typeof ResizeObserver === "undefined") return;
    sizeWatch?.disconnect();
    sizeWatch = new ResizeObserver(() => {
      const r = canvas.getBoundingClientRect();
      if (!(r.width > 0 && canvas.width > 0 && drawnScale > 0)) return;
      // The width of the canvas in logical pixels at a zoom of 1.
      const k2 = r.width / (canvas.width * drawnZoom / drawnScale);
      if (Math.abs(k2 - k) / k < 0.01) return;
      k = k2;
      ex.ztk_scale(scaleNow());
    });
    sizeWatch.observe(canvas);
  };
  signal.addEventListener("abort", () => sizeWatch?.disconnect());
  bindCanvas();
  // An input method: the text area holds the composition, which the
  // text widget with the focus shows at its insert cursor (a preedit),
  // and the text area sits at that cursor, so the browser opens the
  // window of the candidates there.
  let composing = false;
  const preedit = (text, caret) => withBytes(text, (p, n) => ex.ztk_preedit(p, n, enc.encode(text.slice(0, caret)).length));
  const caretBox = new Float32Array(3);
  const placeInput = () => {
    if (!ex.ztk_caret) return;
    const p = ex.ztk_alloc(12);
    const on = ex.ztk_caret(p);
    if (on) caretBox.set(new Float32Array(ex.memory.buffer, p, 3));
    ex.ztk_free(p, 12);
    if (!on) return;
    const field = aria.composing;
    if (field) {
      // A field of the tree has its place in logical pixels of its parent.
      const o = aria.nodeOf(field.parentElement) ?? { x: 0, y: 0 };
      Object.assign(field.style, { left: `${caretBox[0] - o.x}px`, top: `${caretBox[1] - o.y}px`, width: "1px", height: `${Math.max(1, caretBox[2])}px` });
      return;
    }
    const r = canvas.getBoundingClientRect();
    const [fx, fy] = perCss(r);
    const pr = canvas.parentElement.getBoundingClientRect();
    input.style.left = `${r.left - pr.left + caretBox[0] / fx}px`;
    input.style.top = `${r.top - pr.top + caretBox[1] / fy}px`;
    input.style.height = `${Math.max(1, caretBox[2] / fy)}px`;
  };
  // A field of the tree has the text of its widget, so a change of the
  // browser is the part that differs. A composition at the selection is a
  // preedit of the widget. An input method that takes a word before the
  // caret back into the composition (Android) changes the widget itself
  // at each step: `comp.direct`.
  let comp = null;
  // `d` is a change of the text of the field, from `textChange`.
  const replaceIn = (el, d) => {
    const n = aria.nodeOf(el);
    if (!n || (d.first === d.last && !d.text)) return false;
    const text = comp?.text ?? n.text ?? "";
    const c = changeInText(comp?.map ?? aria.mapOf(el, n), d, comp && comp.text !== comp.start ? -1 : aria.selection(el, n)[1]);
    const old = text.slice(c.first, c.last);
    const at = (comp ? comp.from : n.from ?? 0) + charsOf(text.slice(0, c.first));
    const done = withBytes(n.path, (pp, pn) => withBytes(old, (op, on) => withBytes(c.text, (tp, tn) => ex.ztk_a11y_replace(pp, pn, at, at + charsOf(old), op, on, tp, tn))));
    if (comp && done) {
      comp.text = text.slice(0, c.first) + c.text + text.slice(c.last);
      comp.map = fieldText(comp.text, el.tagName === "TEXTAREA");
    } else if (comp) comp.refused = true;
    return done;
  };
  const composeIn = (el, end) => {
    // A script moved the focus away in the composition: its text stays in
    // the widget where it started.
    if (end && aria.focus !== el && !comp.direct) {
      preedit("", 0);
      replaceIn(el, textChange(comp.base, el.value, comp.first, comp.last));
      return;
    }
    const d = comp.direct ? textChange(comp.base, el.value) : textChange(comp.base, el.value, comp.first, comp.last);
    if (!comp.direct && d.first === comp.first && d.last === comp.last) {
      if (!end) preedit(d.text, Math.max(0, (el.selectionEnd ?? el.value.length) - comp.first));
      else if (d.text) withBytes(d.text, (p, n) => ex.ztk_commit(p, n));
      else preedit("", 0);
      return;
    }
    if (!comp.direct) preedit("", 0);
    comp.direct = true;
    if (!comp.refused) replaceIn(el, d);
    comp.base = el.value;
  };
  onKeys("compositionstart", (e) => {
    composing = true;
    if (e.target !== input && isField(e.target)) {
      const el = aria.composing = e.target;
      // The selection of the widget: an input method can select a word of
      // the field that it takes back.
      const n = aria.nodeOf(el);
      const map = aria.mapOf(el, n);
      const [first, last] = aria.selection(el, n).map(map.toField);
      comp = { base: el.value, first, last, from: n.from ?? 0, text: n.text ?? "", start: n.text ?? "", map, direct: false, refused: false };
    }
    placeInput();
  });
  onKeys("compositionupdate", (e) => { if (e.target === input) { const t = e.data || ""; preedit(t, t.length); } });
  // The field went away with its widget: the next key types again.
  aria.lost = () => { comp = null; composing = false; preedit("", 0); };
  onKeys("compositionend", (e) => {
    composing = false;
    if (e.target !== input && !comp) return;
    if (comp) {
      const el = aria.composing;
      // The focus of ztk now, for a script that moved it since the frame.
      updateA11y();
      if (!comp) return;
      composeIn(el, true);
      comp = null;
      aria.composing = null;
      refreshA11y();
      return;
    }
    if (e.data) withBytes(e.data, (p, n) => ex.ztk_commit(p, n));
    else preedit("", 0);
    input.value = "";
  });
  const typeText = (text) => withBytes(text, (p, n) => ex.ztk_text(p, n));
  // Typed text goes to the widget with the focus, which can change it or
  // drop it, and the field then gets the text of the widget. A change of
  // another kind, such as dictation or an autocorrect, goes on to `input`.
  on(tree, "beforeinput", (e) => {
    if (composing || e.isComposing || !e.cancelable) return;
    if (e.inputType === "insertText" && e.data) { e.preventDefault(); typeText(e.data); }
    else if (e.inputType === "insertLineBreak" || e.inputType === "insertParagraph" || e.inputType.startsWith("history")) e.preventDefault();
  });
  onKeys("input", (e) => {
    const el = e.target;
    if (comp) return composeIn(el, false);
    // A composition that ended here (`aria.lost`) and not in the browser.
    if (el !== input && e.isComposing) return;
    // The caret of a composition, once the text area has its text.
    if (composing || e.isComposing) {
      if (el.value) preedit(el.value, el.selectionEnd ?? el.value.length);
      return;
    }
    if (el !== input) {
      const n = aria.nodeOf(el);
      if (n && !n.password) replaceIn(el, textChange(aria.mapOf(el, n).value, el.value));
      refreshA11y();
      return;
    }
    if (input.value) typeText(input.value);
    input.value = "";
  });
  // A printable key goes to Tk by its key symbol, not as text, in two
  // cases. With Control or Command it types no text, so this is the
  // only way that a shortcut of the app, such as Ctrl+Z or Ctrl+=, gets
  // to Tk; the browser then keeps its own action, such as the zoom of
  // the page. Copy, Cut, and Paste keep the path of the clipboard below.
  // Space goes as a key too, so the app sees its press and its release,
  // as the hand of a drawing app needs; the key gives its text, so a
  // text widget still gets the space. `held` gives the release the name
  // of its press.
  const held = new Map();
  const printable = (e) => {
    if (e.isComposing || e.key.length !== 1) return null;
    const chord = (e.ctrlKey || e.metaKey) && !e.altKey;
    if (chord && "cxv".includes(e.key.toLowerCase())) return null;
    if (!chord && e.key !== " ") return null;
    return CHARS[e.key] ?? e.key;
  };
  const key = (e, down) => {
    // At the last widget, Tab goes on to the next element of the page.
    if (down && e.key === "Tab" && !e.ctrlKey && !e.altKey && !e.metaKey && !composing && ex.ztk_tab_leaves?.(e.shiftKey)) return;
    mods(e);
    let name = KEYS[e.key];
    if (!name && down) {
      name = printable(e);
      if (name) { held.set(e.code, name); e.preventDefault(); }
    } else if (!name) {
      name = held.get(e.code);
      held.delete(e.code);
    }
    if (!name) {
      // An element that is no text field gets no event `input`.
      if (down && !isField(e.target) && e.key.length === 1 && (e.altKey || !(e.ctrlKey || e.metaKey))) { e.preventDefault(); typeText(e.key); }
      return;
    }
    withBytes(name, (p, n) => ex.ztk_key(p, n, down));
    if (e.key === "Tab" || e.key.startsWith("Arrow") || e.key === "Backspace") e.preventDefault();
    // In the tree these keys edit a field or scroll the page.
    if (e.target !== input && EDIT_KEYS.has(e.key)) e.preventDefault();
  };
  const EDIT_KEYS = new Set(["Enter", "Delete", "Home", "End", "PageUp", "PageDown"]);
  // A key with no composition of the browser: one that is still open here
  // had no end, and it must not keep the field.
  const settle = (e) => {
    if (!composing || e.isComposing || e.keyCode === 229) return;
    aria.composing = null;
    aria.lost();
    refreshA11y();
  };
  onKeys("keydown", (e) => { settle(e); clipKey(e); key(e, true); });
  onKeys("keyup", (e) => { key(e, false); clipDone(); });
  // The clipboard of the system. Copy, Cut, and Paste of the browser
  // (the keys of the system or its menu) come to the hidden input as the
  // events copy, cut, and paste. They need no permission. A copy sends
  // <<Copy>> to the widget with the focus and puts the text that it
  // copied on the clipboard of the system. A paste puts the text of the
  // system on the clipboard of the app and sends <<Paste>>. With no text
  // to copy, the event goes on as before.
  const CLIP_TAKE = `apply {{ev} {
    set w [focus]
    if {$w eq ""} { return -code error none }
    if {[catch {clipboard get} old]} { set old "" }
    clipboard clear
    event generate $w $ev
    if {[catch {clipboard get} t] || $t eq ""} {
      clipboard clear
      if {$old ne ""} { clipboard append $old }
      return -code error none
    }
    return $t
  }}`;
  const CLIP_PUT = `apply {{t} {
    clipboard clear
    clipboard append $t
    set w [focus]
    if {$w ne ""} { event generate $w <<Paste>> }
  }}`;
  const clipTake = (ev) => (withBytes(`${CLIP_TAKE} ${ev}`, (p, n) => ex.ztk_eval(p, n)) === 0 ? result() : null);
  // Firefox on macOS sends the key of Copy and Cut through the Edit menu,
  // and the menu turns Copy off while the text area has no selection
  // (ztk#2031). So the key itself takes the text from the widget: the
  // text area gets it, selected, and the copy of the browser has a
  // selection. The event copy or cut then uses this text, and with no
  // event the browser copies the selection of the text area.
  const MAC = /Mac|iPhone|iPad/.test(navigator.platform || navigator.userAgent);
  let clipKeyText = null;
  const clipKey = (e) => {
    if (e.isComposing || e.altKey || e.shiftKey || !(MAC ? e.metaKey && !e.ctrlKey : e.ctrlKey && !e.metaKey)) return;
    const k = e.key.toLowerCase();
    if (k !== "c" && k !== "x") return;
    clipKeyText = clipTake(k === "c" ? "<<Copy>>" : "<<Cut>>") ?? "";
    clipField = isField(e.target) ? e.target : null;
    if (!clipKeyText) return;
    if (clipField) { clipField.value = clipKeyText; clipField.select(); }
    // With no selection, Safari and Firefox send no event copy.
    else navigator.clipboard?.writeText(clipKeyText).catch(() => {});
  };
  let clipField = null;
  // The field gets the text back that it had before the copy.
  const clipBack = () => {
    if (clipField === input) input.value = "";
    else if (clipField) refreshA11y();
    clipField = null;
  };
  const clipDone = () => {
    if (clipKeyText == null) return;
    if (clipKeyText) clipBack();
    clipKeyText = null;
  };
  for (const [type, ev] of [["copy", "<<Copy>>"], ["cut", "<<Cut>>"]]) {
    onKeys(type, (e) => {
      const t = clipKeyText ?? clipTake(ev);
      clipDone();
      if (!t || !e.clipboardData) return;
      e.clipboardData.setData("text/plain", t);
      e.preventDefault();
    });
  }
  onKeys("paste", (e) => {
    const t = e.clipboardData?.getData("text/plain");
    if (!t) return;
    e.preventDefault();
    withBytes(`${CLIP_PUT} ${tclWord(t)}`, (p, n) => ex.ztk_eval(p, n));
  });
  // A change of devicePixelRatio sends the new scale, so the next frame is
  // drawn sharp at the new scale. A change of the size of the page does
  // not resize the window: in Tk a toplevel keeps its own size, and a
  // resize from the platform would stop its geometry propagation.
  // resize() and mount({ size: "fill" }) resize the window.
  const watchScale = () => {
    const m = matchMedia(`(resolution: ${devicePixelRatio}dppx)`);
    m.addEventListener("change", () => { ex.ztk_scale(scaleNow()); watchScale(); }, { once: true, signal });
  };
  watchScale();

  // The tree of the page for a screen reader (`ariaTree`).
  let lastA11y = "";
  // The live regions of the page (ztk#2466): one polite and one
  // assertive, made once, so a screen reader hears each change of their
  // text: a new element is not heard. The texts of ztk::announce and of the live regions of
  // the app go here.
  const liveRegion = (politeness) => {
    const el = document.createElement("div");
    el.setAttribute("aria-live", politeness);
    el.setAttribute("aria-atomic", "true");
    el.dataset.ztkLive = politeness;
    el.style.cssText = "position:absolute;width:1px;height:1px;overflow:hidden;clip-path:inset(50%);white-space:nowrap;";
    tree.parentElement.appendChild(el);
    // The region goes with the app: destroy() and a mount that fails
    // leave the element as it was.
    signal.addEventListener("abort", () => el.remove(), { once: true });
    return el;
  };
  const live = { polite: liveRegion("polite"), assertive: liveRegion("assertive") };
  // The same text twice in a row is heard twice: the text goes away and
  // comes back.
  const say = (politeness, text) => {
    const el = live[politeness];
    if (!el) return;
    if (el.textContent === text) el.textContent = "";
    queueMicrotask(() => { el.textContent = text; });
  };
  const updateAnnounced = () => {
    if (!ex.ztk_announced) return;
    const n = ex.ztk_announced();
    if (n <= 2) return;
    for (const [politeness, text] of JSON.parse(dec.decode(new Uint8Array(ex.memory.buffer, ex.ztk_announced_ptr(), n)))) say(politeness, text);
  };
  // The tree has the place and the scale of the canvas in the page.
  let treeCss = "";
  const placeTree = () => {
    const r = canvas.getBoundingClientRect();
    const pr = canvas.parentElement.getBoundingClientRect();
    const [fx, fy] = perCss(r);
    // A CSS transform of the page scales the tree too, so its place is in
    // the pixels of its parent.
    const q = pr.width / canvas.parentElement.offsetWidth || 1;
    const css = [(r.left - pr.left) / q, (r.top - pr.top) / q, r.width * fx, r.height * fy, 1 / fx / q, 1 / fy / q].map((v) => +v.toFixed(3));
    if (treeCss === (treeCss = css.join())) return;
    const [left, top, w, h, sx, sy] = css;
    Object.assign(tree.style, { left: `${left}px`, top: `${top}px`, width: `${w}px`, height: `${h}px`, transform: sx === 1 && sy === 1 ? "" : `scale(${sx},${sy})` });
  };
  const updateA11y = () => {
    updateAnnounced();
    placeTree();
    const n = ex.ztk_a11y();
    const text = dec.decode(new Uint8Array(ex.memory.buffer, ex.ztk_a11y_ptr(), n));
    if (!n || text === lastA11y) return;
    lastA11y = text;
    const ours = hasFocus();
    aria.sync(JSON.parse(text));
    // The focus of ztk moves the focus of the page only inside the app.
    if (ours) focusPage();
    tabStop();
  };
  // The tree, also when the module gives the same text as before: a
  // browser changed a field that the widget did not follow.
  const refreshA11y = () => { lastA11y = ""; updateA11y(); };
  // A screen reader sends a click to an element, and can give it the
  // focus. The pointer of the user goes through the tree to the canvas.
  on(tree, "click", (e) => {
    const n = aria.nodeOf(e.target);
    if (!n || !ex.ztk_a11y_press) return;
    const key = e.target.closest("[data-key]")?.dataset.key;
    withBytes(n.path, (p, l) => (key === undefined ? ex.ztk_a11y_press(p, l, p, -1) : withBytes(key, (kp, kl) => ex.ztk_a11y_press(p, l, kp, kl))));
  });
  on(tree, "focusin", (e) => {
    const n = aria.nodeOf(e.target);
    if (moving || !n || e.target === aria.focus) return;
    if (!NO_FOCUS.has(n.kind) && n.kind !== "menu" && n.kind !== "menubar" && !n.path.includes(" ")) withBytes(n.path, (p, l) => ex.ztk_a11y_focus?.(p, l));
    updateA11y();
    // The grab of a dialog keeps the focus.
    if (hasFocus()) focusPage();
  });

  // A press on the canvas gives the page focus to the app. The widget
  // gets its focus at the next frame, and the focus of the page follows.
  let before = null;
  const takeFocus = () => {
    before = aria.active();
    if (!hasFocus()) focusPage();
  };
  // The keyboard of a touch screen opens only for a widget for typed text.
  // Safari on iOS opens it only for a focus in the handler of a release,
  // so a field that got the focus from this press gets it again.
  const openKeyboard = (e) => {
    updateA11y();
    const el = aria.focus;
    if (e.pointerType === "touch" && el && el !== before && el === aria.active() && el.inputMode === "text") {
      moving = true;
      el.blur();
      moving = false;
      focusPage();
    }
  };

  // The layers: each toplevel other than "." (a dialog), a posted menu
  // and its cascades, the list of a combobox, and a tooltip. Each one is
  // a 2D canvas in a fixed layer above the page, at the place of its
  // window, so it can extend past the canvas of "." and past the frame
  // of the app. The toplevels go under the popups. The screen of the
  // layers is the viewport. The image of a layer has premultiplied
  // alpha, and a 2D canvas takes straight alpha.
  const layer = document.createElement("div");
  layer.style.cssText = "position:fixed;left:0;top:0;width:0;height:0;overflow:visible;z-index:2147483647;";
  layer.dataset.ztkPopups = "";
  // The toplevels go in a first child; the popup canvases stay direct
  // children of the layer, after it, so they draw above the toplevels.
  const topLayer = document.createElement("div");
  topLayer.dataset.ztkLayers = "";
  layer.append(topLayer);
  const popLayer = layer;
  document.body.appendChild(layer);
  // The iframes of ztk::webview (src/webview/web.zig) go in a first child,
  // under the toplevels and the popups. A view has its iframe, its page
  // (the text of -html, or null for a URL), and the scripts of Tcl that
  // wait for the load of the page. The kinds of the messages are those
  // of src/webview/hub.zig: message 0, loaded 1, title 2, url 3.
  const webLayer = document.createElement("div");
  webLayer.dataset.ztkWebviews = "";
  layer.prepend(webLayer);
  const views = new Map();
  const viewPost = (id, kind, text) => withBytes(text, (p, n) => ex.ztk_webview_post(id, kind, p, n));
  // With no allow-same-origin, a page of -html, and a page of the origin
  // of the app, gets an opaque origin: it cannot reach the app or its storage.
  const SANDBOX = "allow-scripts allow-forms allow-modals allow-popups allow-downloads";
  const otherOrigin = (url) => { try { return new URL(url, location.href).origin !== location.origin; } catch (_) { return false; } };
  const viewRun = (v, js) => {
    if (v.ready) v.frame.contentWindow?.postMessage({ ztkRun: js }, "*");
    else v.waiting.push(js);
  };
  webviewOp = (op, id, a, b) => {
    const v = views.get(id);
    if (op === 0) {
      const f = document.createElement("iframe");
      f.style.cssText = "position:absolute;border:0;display:none;";
      f.setAttribute("allow", "fullscreen; clipboard-write");
      f.setAttribute("sandbox", SANDBOX);
      f.title = "web view";
      const nv = { frame: f, bridge: a, html: null, url: "", ready: false, waiting: [] };
      f.addEventListener("load", () => {
        // The first load of an iframe with no page is about:blank.
        if (nv.html == null && nv.url === "") return;
        nv.ready = true;
        for (const js of nv.waiting.splice(0)) f.contentWindow?.postMessage({ ztkRun: js }, "*");
        const url = nv.html != null ? "about:srcdoc" : nv.url;
        viewPost(id, 3, url);
        viewPost(id, 1, url);
      }, { signal });
      views.set(id, nv);
      webLayer.append(f);
      return;
    }
    if (!v) return;
    const f = v.frame;
    switch (op) {
      case 1: f.remove(); views.delete(id); break;
      case 2:
        v.html = null; v.url = a; v.ready = false;
        f.removeAttribute("srcdoc");
        f.setAttribute("sandbox", otherOrigin(a) ? SANDBOX + " allow-same-origin" : SANDBOX);
        f.src = a;
        break;
      case 3: {
        v.html = a; v.ready = false;
        f.setAttribute("sandbox", SANDBOX);
        f.removeAttribute("src");
        // The bridge goes first, after a doctype, so the page keeps its mode.
        const base = b ? `<base href="${b.replace(/&/g, "&amp;").replace(/"/g, "&quot;")}">` : "";
        const head = `<script>window.__ztkWeb=true;${v.bridge.replace(/<\/(script)/gi, "<\\/$1")}</script>${base}`;
        const doctype = /^\s*<!doctype[^>]*>/i.exec(a);
        f.srcdoc = doctype ? doctype[0] + head + a.slice(doctype[0].length) : head + a;
        break;
      }
      case 4: viewRun(v, a); break;
      case 5: viewRun(v, "history.back()"); break;
      case 6: viewRun(v, "history.forward()"); break;
      case 7:
        v.ready = false;
        if (v.html != null) { f.srcdoc = f.srcdoc; } else f.src = v.url;
        break;
      case 8: viewRun(v, "window.stop()"); break;
    }
  };
  addEventListener("message", (e) => {
    for (const [id, v] of views) {
      if (e.source !== v.frame.contentWindow) continue;
      const d = e.data;
      if (d && typeof d.ztk === "string") viewPost(id, 0, d.ztk);
      else if (d && typeof d.ztkTitle === "string") viewPost(id, 2, d.ztkTitle);
      return;
    }
  }, { signal });
  // Each iframe at the place of its widget, cut to the part that the
  // parents of the widget show (ztk_webview_places).
  const placeViews = () => {
    if (views.size === 0 || !ex.ztk_webviews) return;
    const n = ex.ztk_webviews();
    const all = new Int32Array(ex.memory.buffer, ex.ztk_webview_places(), n * 9);
    const cr = canvas.getBoundingClientRect();
    const q = shownK(cr);
    const seen = new Set();
    for (let i = 0; i < n; i++) {
      const [id, x, y, w, h, cx, cy, cw, ch] = all.subarray(i * 9, i * 9 + 9);
      const v = views.get(id);
      if (!v) continue;
      seen.add(id);
      const st = v.frame.style;
      if (cw <= 0 || ch <= 0) { st.display = "none"; continue; }
      st.display = "block";
      st.left = `${cr.left + x * q}px`;
      st.top = `${cr.top + y * q}px`;
      st.width = `${w * q}px`;
      st.height = `${h * q}px`;
      const cut = cx > x || cy > y || cx + cw < x + w || cy + ch < y + h;
      st.clipPath = cut ? `inset(${(cy - y) * q}px ${(x + w - cx - cw) * q}px ${(y + h - cy - ch) * q}px ${(cx - x) * q}px)` : "";
    }
    for (const [id, v] of views) if (!seen.has(id)) v.frame.style.display = "none";
  };
  const pops = [];
  const tops = [];
  let popDraws = -1;
  let popPlace = "";
  // The CSS pixels in one logical pixel of the canvas as the page shows
  // it. It differs from k when the page stretches the canvas, as pos()
  // allows.
  const shownK = (r) => (canvas.width > 0 && r.width > 0 && drawnScale > 0 ? r.width * drawnScale / canvas.width : k);
  const popPos = (c, e) => {
    const r = c.getBoundingClientRect();
    const q = shownK(canvas.getBoundingClientRect());
    return [(e.clientX - r.left) / q, (e.clientY - r.top) / q];
  };
  // A layer canvas. `kind` is "popup" or "layer": the names of the exports of its input.
  const makeLayer = (i, kind, parent) => {
    const c = document.createElement("canvas");
    c.style.cssText = kind === "layer"
      ? "position:absolute;touch-action:none;box-shadow:0 10px 36px rgba(0,0,0,.35),0 0 0 1px rgba(0,0,0,.12);border-radius:2px;"
      : "position:absolute;touch-action:none;";
    c.setAttribute("aria-hidden", "true");
    const f = (name) => ex[`ztk_${kind}_${name}`];
    on(c, "pointermove", (e) => { mods(e); f("pointer")(i, ...popPos(c, e)); });
    on(c, "pointerdown", (e) => {
      mods(e); f("pointer")(i, ...popPos(c, e)); f("button")(i, [1, 2, 3][e.button] || 1, true);
      if (kind === "layer") try { c.setPointerCapture(e.pointerId); } catch (_) { /* a synthetic event has no capture */ }
      takeFocus(); e.preventDefault();
    });
    on(c, "pointerup", (e) => { mods(e); f("pointer")(i, ...popPos(c, e)); f("button")(i, [1, 2, 3][e.button] || 1, false); });
    on(c, "pointerleave", () => f("leave")(i));
    on(c, "contextmenu", (e) => e.preventDefault());
    if (kind === "layer") {
      c.addEventListener("wheel", (e) => {
        e.preventDefault();
        mods(e); ex.ztk_layer_pointer(i, ...popPos(c, e));
        // In wheel steps, as on the canvas of "." with no pixel scroll.
        const unit = e.deltaMode === 1 ? 1 / 3 : e.deltaMode === 2 ? 10 : 1 / 100;
        ex.ztk_layer_wheel(i, e.deltaX * unit, e.deltaY * unit);
      }, { passive: false, signal });
    }
    parent.appendChild(c);
    return c;
  };
  // The CSS cursor of each shape of platform.Cursor, in its order: the
  // page shows the cursor of the browser, and ztk draws none (ztk#825).
  const cursors = ["default", "pointer", "text", "wait", "progress", "crosshair", "move", "not-allowed",
    "help", "grab", "grabbing", "ew-resize", "ns-resize", "nwse-resize", "nesw-resize"];
  let shownCursor = "";
  const syncCursor = () => {
    if (!ex.ztk_cursor) return;
    const c = cursors[ex.ztk_cursor()] || "default";
    if (c === shownCursor) return;
    shownCursor = c;
    canvas.style.cursor = c;
    for (const p of pops) p.style.cursor = c;
    for (const p of tops) p.style.cursor = c;
  };
  // Shows the image of each window of a list in its canvas at its place.
  const showLayers = (list, n, rect, image, fresh, cr, q) => {
    for (let i = 0; i < n; i++) {
      const c = list[i];
      const r = new Int32Array(ex.memory.buffer, rect(i), rect === ex.ztk_popup_rect ? 7 : 6);
      const [x, y, w, h, iw, ih] = r;
      c.style.left = `${cr.left + x * q}px`;
      c.style.top = `${cr.top + y * q}px`;
      c.style.width = `${w * q}px`;
      c.style.height = `${h * q}px`;
      // A popup that takes no pointer (a tooltip) lets the pointer through.
      if (r.length === 7) c.style.pointerEvents = r[6] ? "" : "none";
      const p = image(i);
      if (!fresh || !p || iw === 0 || ih === 0) continue;
      if (c.width !== iw || c.height !== ih) { c.width = iw; c.height = ih; }
      const px = new Uint8ClampedArray(ex.memory.buffer, p, iw * ih * 4).slice();
      for (let j = 0; j < px.length; j += 4) {
        const a = px[j + 3];
        if (a !== 0 && a !== 255) { px[j] = px[j] * 255 / a; px[j + 1] = px[j + 1] * 255 / a; px[j + 2] = px[j + 2] * 255 / a; }
      }
      c.getContext("2d").putImageData(new ImageData(px, iw, ih), 0, 0);
    }
  };
  const drawPops = () => {
    syncCursor();
    placeViews();
    const n = ex.ztk_popups();
    while (pops.length > n) pops.pop().remove();
    while (pops.length < n) pops.push(makeLayer(pops.length, "popup", popLayer));
    const nt = ex.ztk_layers ? ex.ztk_layers() : 0;
    while (tops.length > nt) tops.pop().remove();
    while (tops.length < nt) tops.push(makeLayer(tops.length, "layer", topLayer));
    if (n === 0 && nt === 0) return;
    const cr = canvas.getBoundingClientRect();
    const q = shownK(cr);
    const draws = ex.ztk_draws();
    const place = `${cr.left},${cr.top},${q},${n},${nt}`;
    if (draws === popDraws && place === popPlace) return;
    const fresh = draws !== popDraws;
    popDraws = draws;
    popPlace = place;
    showLayers(tops, nt, ex.ztk_layer_rect, ex.ztk_layer_image, fresh, cr, q);
    showLayers(pops, n, ex.ztk_popup_rect, ex.ztk_popup_image, fresh, cr, q);
  };
  // A press outside the windows closes the popups, as a compositor does.
  document.addEventListener("pointerdown", (e) => {
    if (pops.length > 0 && e.target !== canvas && !layer.contains(e.target)) ex.ztk_popup_dismiss();
  }, { capture: true, signal });
  // A scroll or a resize of the page moves the layers with the frame of
  // the app, and the next frame keeps them in the viewport.
  const follow = () => { if (pops.length > 0 || tops.length > 0) { popPlace = ""; wake(); } };
  addEventListener("scroll", follow, { capture: true, passive: true, signal });
  addEventListener("resize", follow, { passive: true, signal });
  // Set below: the part of the window that the keyboard of a phone covers.
  let keyboard = null;
  const setScreen = () => {
    const r = canvas.getBoundingClientRect();
    const q = shownK(r);
    ex.ztk_screen(Math.round(-r.left / q), Math.round(-r.top / q), Math.round(innerWidth / q), Math.round(innerHeight / q));
    // The canvas can move or change its size with no event of the
    // viewport, as when its host does: each frame measures again.
    keyboard?.(r);
  };

  // The keyboard of a phone covers the foot of the page, and the page keeps
  // its size: only the visual viewport gets lower. The part of the window
  // below it is the keyboard of `tk insets` (ztk#2589). A page that a
  // person zoomed in has a smaller visual viewport too, and no keyboard.
  // A canvas in a long page can go on below the window: that part is out of
  // sight and under no keyboard. So a viewport that reaches the foot of the
  // window has none. With the bar of the browser hidden, a phone shows more
  // than clientHeight, and innerHeight has that part.
  const view = window.visualViewport;
  let covered = -1;
  const measure = (at) => {
    if (!view || !ex.ztk_keyboard_inset) return;
    const r = at || canvas.getBoundingClientRect();
    const q = shownK(r);
    const zoomed = Math.abs((view.scale || 1) - 1) > 0.01;
    const foot = view.offsetTop + view.height;
    const { clientHeight } = document.documentElement;
    const up = !zoomed && foot < clientHeight - 1;
    const below = up ? Math.min(r.height, Math.min(r.bottom, Math.max(clientHeight, innerHeight)) - foot) : 0;
    const now = Math.max(0, Math.round(below / q));
    if (now === covered) return;
    covered = now;
    ex.ztk_keyboard_inset(now);
    wake();
  };
  if (view) {
    const changed = () => measure();
    view.addEventListener("resize", changed, { passive: true, signal });
    view.addEventListener("scroll", changed, { passive: true, signal });
    addEventListener("resize", changed, { passive: true, signal });
    // A page that opens with the keyboard up has no event of the
    // viewport: the first frame measures.
    keyboard = measure;
  }

  let raf = 0;
  // A frame that can suspend, for a dialog in a binding. It gives -1 at
  // once while a call of the module waits: the wait draws the frames.
  const frameAsyncExport = jspi ? WebAssembly.promising(ex.ztk_frame_async) : null;
  const frameAsync = async (t) => {
    if (signal.aborted || busy > 0) return -1;
    if (!frameAsyncExport) return frame(t);
    setScreen();
    busy++;
    limits();
    let n;
    try { n = await Promise.race([frameAsyncExport(t), destroyed]); } finally { ended(); }
    if (signal.aborted) return -1;
    if (n >= 0) draw(n);
    drawPops();
    saveFiles();
    return n;
  };
  const loop = (t) => {
    raf = 0;
    frameAsync(t).then(plan);
  };
  // The next frame: at the next display frame, after the time of the
  // next timer, or at the next call that wakes the loop. A page with no
  // change and no timer gets no call of the module.
  let rest = 0;
  const schedule = () => {
    // A page that draws the frames itself (loop false) hears the wake
    // through options.onwake, so its loop can rest too.
    if (options.loop === false) { if (!signal.aborted) options.onwake?.(); return; }
    if (raf || signal.aborted) return;
    clearTimeout(rest);
    rest = 0;
    raf = requestAnimationFrame(loop);
  };
  const plan = () => {
    if (raf || signal.aborted) return;
    const ms = ex.ztk_next_ms ? ex.ztk_next_ms() : 0;
    if (ms === 0 || busy > 0) schedule();
    else if (ms > 0) rest = setTimeout(schedule, Math.max(1, ms - 8));
  };
  wake = schedule;
  // options.loop false leaves the frames to the page, for a test.
  if (options.loop !== false) raf = requestAnimationFrame(loop);
  const addFile = (name, text) => withBytes(name, (pn, nn) => withBytes(text, (pt, nt) => ex.ztk_add_file(pn, nn, pt, nt)));
  const frame = (t) => {
    if (signal.aborted || busy > 0) return -1;
    setScreen();
    limits();
    const n = ex.ztk_frame(t);
    // A function of the page can destroy the app in the frame.
    if (signal.aborted) return -1;
    if (n >= 0) draw(n);
    if (aria.composing || aria.active() === input) placeInput();
    drawPops();
    saveFiles();
    return n;
  };
  // The window of the script gets a new logical size.
  const resize = (w, h) => ex.ztk_resize(Math.max(1, Math.round(w)), Math.max(1, Math.round(h)), scaleNow());
  // "dark", "light", or "auto" (the color scheme of the page).
  const setTheme = (theme) => {
    forceDark = theme === "dark" ? true : theme === "light" ? false : undefined;
    ex.ztk_dark(forceDark ?? pageDark());
  };
  const destroy = () => {
    if (signal.aborted) return;
    threads.stop();
    life.abort();
    cancelAnimationFrame(raf);
    clearTimeout(rest);
    renderer?.destroy();
    input.remove();
    tree.remove();
    layer.remove();
  };
  // A WebGPU canvas keeps its image only until the frame is shown, so a
  // snapshot draws the last scene again and reads the canvas at once.
  const redraw = () => draw(lastN, true);
  const snapshot = (type = "image/png") => { redraw(); return canvas.toDataURL(type); };
  // The picture and the widgets as ztk has them (ztk#798): `ztk::snapshot`
  // draws the scene with the CPU renderer, so the PNG is the same with
  // each renderer and on the desktop, and has nothing of the page.
  const ask = (script) => {
    const r = evalScript(script);
    if (!r.ok) throw new Error(`ztk: ${r.result}`);
    return r.result;
  };
  const picture = (path = ".") => Uint8Array.from(atob(ask(`ztk::snapshot ${tclWord(path)}`)), (c) => c.charCodeAt(0));
  // `ztk::tree` as JSON, made by Tcl, so a path with any character is one string.
  const TREE_JSON = String.raw`apply {{p} {
    set q {}
    foreach w [ztk::tree $p] {
      lassign $w path class x y width height mapped
      set j [string map {\\ \\\\ \" \\\" \n \\n \r \\r \t \\t} $path]
      lappend q "{\"path\":\"$j\",\"class\":\"$class\",\"x\":$x,\"y\":$y,\"width\":$width,\"height\":$height,\"mapped\":[expr {$mapped ? "true" : "false"}]}"
    }
    return "\[[join $q ,]\]"
  }}`;
  const widgets = (path = ".") => JSON.parse(ask(`${TREE_JSON} ${tclWord(path)}`));
  // A test: the GPU device is lost, and the renderer draws on a new one.
  const loseDevice = async () => (renderer?.lose ? renderer.lose() : false);
  // The app of a bundle (`ztk bundle --target wasm`): null for a module
  // with no app, else the path of its main script after the mount.
  const bundle = () => {
    if (!ex.ztk_bundle_has || ex.ztk_bundle_has() !== 1) return null;
    const code = ex.ztk_bundle_mount();
    const r = result();
    if (code !== 0) throw new Error(`ztk: the app of the bundle: ${r}`);
    return r;
  };
  // wakes: options.onwake is called (loop false), so the page can rest.
  const allowWebview = () => ex.ztk_webview_allow?.();
  // The commands of the threads (ztk#2262), for the grant "thread".
  const allowThreads = () => {
    if (!ex.ztk_thread_allow) throw new Error("thread: this ztk.wasm has no threads (an older build)");
    if (ex.ztk_thread_allow() !== 0) throw new Error("ztk_thread_allow: out of memory");
  };
  return { wakes: true, eval: evalScript, evalAsync, call, callAsync, tcl, bundle, prepareImages, allowFiles, putFile, allowWebview, allowThreads, allowWeb, loadFiles, filesOn: () => ex.ztk_fs_on?.() === 1, get saved() { return saving; }, exports: ex, frame, frameAsync, get waiting() { return busy > 0; }, tree, addFile, get canvas() { return canvas; }, resize, setTheme, destroy, get renderer() { return renderer?.name ?? "none"; }, redraw, snapshot, picture, widgets, loseDevice, signal, zoom };
}

/// Mounts a ztk app on an element. `el` is a canvas, or an element that
/// gets a new canvas. Options:
///   script    Tcl text to run, after the files. With a ztk.wasm that has
///             an app inside (`ztk bundle --target wasm`), the app starts
///             after this script, so the script can set its data.
///   files     { name: text } for `ztk::style load`, for example a style sheet.
///   theme     "auto" (the default: the color scheme of the page), "light", or "dark".
///   size      "auto" (the default: the size of the element at the start,
///             and then the size the window computes), "fill" (the window
///             follows the size of the element), or [width, height] in
///             logical pixels (the canvas shows the window at its CSS size).
///   renderer  "auto" (the default), "webgpu", "webgl2", or "cpu".
///   scale     The device pixels in one logical pixel. The default is devicePixelRatio.
///   transparent  true: the canvas has alpha, so where the toplevel has a
///             clear background (the style `Ztk { background: transparent; }`)
///             the page under the canvas shows. The default is false.
///   touch     true or false for `tk touchscreen`, as for start().
///   allow     ["file"]: the scripts get open, file, and glob on files in
///             memory, as an app with `allow file` in its manifest does.
///             `tk appdata` is /appdata and `tk documents` /documents,
///             both saved in IndexedDB; tk_getOpenFile and tk_getSaveFile
///             show the file box of ztk on them, with a button for a
///             file of the device. ["webview"]: `ztk::webview` shows each page
///             in an iframe over the canvas (docs/commands/webview.md).
///             ["thread"]: `thread::*` and `tpool::*` of ztcl, each thread
///             in a Web Worker with its own memory (ztk#2262). The commands
///             that wait for another thread give an error.
///   threads   The URL of the folder of ztcl-thread-worker.mjs and
///             ztcl-async.wasm. The default is the folder of ztk.js.
///   storage   The key of the saved files of /appdata and /documents in IndexedDB. The
///             default is the path of the page. false: no save. A read
///             that takes more than 1 s on the clock of the page (as
///             under --virtual-time-budget) starts the app with no saved
///             files and no save.
///   module, wasm, log, computeLimit, memLimit  As for start().
/// The app has call(...words), callAsync(...words), and tcl, which run one
/// command of Tcl with each argument as one word (docs/web.md).
/// A script error destroys the app and rejects with the error text.
export async function mount(el, options = {}) {
  if (!el || typeof el.appendChild !== "function") throw new Error("ztk.mount: el must be an element");
  const own = !(el instanceof HTMLCanvasElement);
  const canvas = own ? document.createElement("canvas") : el;
  const { size = "auto", theme = "auto" } = options;
  if (own) {
    // With "fill", the canvas has no part in the layout of the element,
    // so the size of the element comes from the page only.
    canvas.style.cssText = size === "fill" ? "display:block;touch-action:none;position:absolute;left:0;top:0;" : "display:block;touch-action:none;";
    el.appendChild(canvas);
  }
  const opts = { module: options.module, wasm: options.wasm, fonts: options.fonts, log: options.log, scale: options.scale, renderer: options.renderer, transparent: options.transparent, touch: options.touch, storage: options.storage, computeLimit: options.computeLimit, memLimit: options.memLimit, threads: options.threads };
  if (theme !== "auto") opts.dark = theme === "dark";
  if (Array.isArray(size)) [opts.width, opts.height] = size;
  else if (size && typeof size === "object") ({ width: opts.width, height: opts.height } = size);
  let app;
  try {
    app = await start(canvas, opts);
  } catch (e) {
    if (own) canvas.remove();
    throw e;
  }
  const destroy = app.destroy;
  let observer = null;
  if (size === "fill" && typeof ResizeObserver !== "undefined") {
    // The window keeps the size of the element: a `wm geometry .` of the
    // script, which can come after the first size, such as from a
    // document framework at idle, changes the canvas, and the observer of
    // the canvas gives the window the size of the element again.
    // A fallback of the renderer puts a new canvas in place of the old
    // one, so the observer follows app.canvas.
    const host = canvas.parentElement;
    let watched = null;
    const fit = () => {
      if (watched !== app.canvas) {
        if (watched) observer.unobserve(watched);
        watched = app.canvas;
        observer.observe(watched);
      }
      const w = host.clientWidth, h = host.clientHeight;
      if (!(w > 0 && h > 0)) return;
      const r = watched.getBoundingClientRect();
      if (Math.abs(r.width - w) > 0.5 || Math.abs(r.height - h) > 0.5) app.resize(w, h);
    };
    observer = new ResizeObserver(fit);
    observer.observe(host);
    const swap = new MutationObserver(fit);
    swap.observe(host, { childList: true });
    observer.swap = swap;
  }
  app.destroy = () => {
    observer?.disconnect();
    observer?.swap?.disconnect();
    destroy();
    if (own) app.canvas.remove();
  };
  for (const [name, text] of Object.entries(options.files || {})) app.addFile(name, text);
  let main;
  try {
    main = app.bundle();
    if (main != null) await app.prepareImages();
    if ((options.allow || []).includes("file")) app.allowFiles();
    if ((options.allow || []).includes("webview")) app.allowWebview();
    if ((options.allow || []).includes("thread")) app.allowThreads();
    await app.allowWeb(options.allow || []);
    if (app.filesOn()) await app.loadFiles();
  } catch (e) {
    app.destroy();
    throw e;
  }
  const scripts = [options.script, main != null ? `source ${tclWord(main)}` : null].filter((s) => s != null);
  for (const text of scripts) {
    const r = await app.evalAsync(text);
    if (!r.ok) {
      app.destroy();
      const err = new Error(r.result);
      err.result = r;
      throw err;
    }
  }
  app.frame(performance.now());
  return app;
}

/// An interpreter of ztk.wasm with no canvas, for a page that runs Tcl
/// on the elements of the page, such as the search panel of a docs site
/// (ztk#1404). Its window "." exists and does not show. A live window of
/// the same page is start() with the option module: the module of this
/// Interp, so the page compiles ztk.wasm one time. Options:
///   module, wasm     As for start(). The first argument can be the module.
///   allow            Grants: "dom" adds the command `dom` of ztcl, and
///                    "dom-html" lets `dom html` set HTML. The default is
///                    none, and then the command `dom` does not exist.
///   domRoot          The element of the handle 0 of `dom`. The default is
///                    document.body.
///   ztcl             The module ztcl.mjs, for its DomHost. The default is
///                    the file ztcl.mjs next to this file.
///   computeLimit     The compute units of each eval and of each frame of
///                    the timers. null (the default) is no limit.
///   memLimit         The bytes of the interpreter. null is no limit.
///   domComputeLimit  The compute units of the script of each event of
///                    `dom on`. The default is 1,000,000.
///   onOutput         A function that gets the text of `puts`.
///   onEvents         A function that gets { ok, result, output } of each
///                    run of the events of `dom on` and of the timers.
///   dark, scale      The color scheme (false by default) and the device
///                    pixels in one logical pixel (devicePixelRatio by
///                    default), for `ztk::snapshot`.
///   fonts            As for start(): the folder of the font files.
/// eval(text) and runEvents() give { ok, result, output }. create() gives
/// the module the regular font, which the App needs. loadFonts() gives
/// it the monospace font too.
export class Interp {
  static async create(module, options = {}) {
    if (module && typeof module === "object" && !(module instanceof WebAssembly.Module) && !(module instanceof URL)) [module, options] = [undefined, module];
    const mod = module instanceof WebAssembly.Module ? module : options.module || await compileModule(module ?? options.wasm);
    const allow = options.allow ?? [];
    for (const c of allow) if (c !== "dom" && c !== "dom-html" && !c.startsWith("web:")) throw new Error(`ztk Interp: no grant "${c}": the grants are dom, dom-html, and web:GROUP`);
    let self = null;
    // Each import of "env" gives 0 or the time: the Interp has no frame
    // wait, font wait, decode of an image, or dialog of files.
    const env = {};
    for (const i of WebAssembly.Module.imports(mod)) if (i.module === "env" && i.kind === "function") env[i.name] = () => 0;
    env.ztk_print = (p, n) => self._print(p, n);
    env.ztk_now_ms = env.ztk_wait = () => performance.now();
    env.ztk_image_decode = () => 3;
    env.ztk_share = () => 1;
    const imports = { env };
    addDomImport(mod, imports, () => self?._domHost ?? null, () => self?._web?.bridge ?? null);
    addThreadImport(mod, imports, null);
    const instance = await WebAssembly.instantiate(mod, imports);
    self = new Interp(instance, mod, options);
    self._fontBase = options.fonts || options.wasm || (module instanceof WebAssembly.Module ? null : module)
      ? new URL(options.fonts || "fonts/", new URL(String(options.wasm || module || wasmURL()), globalThis.location?.href))
      : null;
    self._parts = moduleParts(mod, self.x, options.wasm || (module instanceof WebAssembly.Module ? null : module), (t) => console.error(t));
    // The App of ztk_init needs the regular font. The monospace font
    // comes with loadFonts().
    await self._font(0);
    if (!self.x.ztk_init(1, 1, options.scale ?? globalThis.devicePixelRatio ?? 1, Boolean(options.dark), false, false)) throw new Error("ztk_init failed");
    self.x.ztk_visible?.(false);
    if (allow.includes("dom")) {
      const z = options.ztcl ?? await import(new URL("./ztcl.mjs", import.meta.url).href);
      self._allowDom(z.DomHost, options.domRoot ?? globalThis.document?.body, allow.includes("dom-html"));
    }
    self._web = await webGrants(self.x, allow, { web: options.web, webRoot: options.webRoot, kick: () => self._kick() });
    if (self._web) allowWebGroups(self._web, (t, f) => self._withBytes(t, f), self.x, () => self._result());
    return self;
  }

  constructor(instance, module, { computeLimit = null, memLimit = null, domComputeLimit = 1000000, onOutput = null, onEvents = null } = {}) {
    this.x = instance.exports;
    this.module = module;
    this.computeLimit = computeLimit;
    this.memLimit = memLimit;
    this.domComputeLimit = domComputeLimit;
    this.onOutput = onOutput;
    this.onEvents = onEvents;
    this._out = "";
    this._domHost = null;
    this._timer = null;
    this._kickTimer = null;
    this._closed = false;
    if (!this.x.ztk_set_limits) throw new Error("ztk Interp: this ztk.wasm has no ztk_set_limits (an older build)");
  }

  /// Gives the module the built-in fonts. Resolves after the last one.
  async loadFonts() {
    await Promise.all(FONT_FILES.map((_, slot) => this._font(slot)));
  }

  /// Loads the parts of a module in parts, for `ztk::terminal` and
  /// `ztcl::vt`: a call of the Interp cannot wait for them. With a module
  /// in one file, it does nothing.
  async loadParts() {
    await this._parts.all();
  }

  // Gives the module the font of `slot` one time.
  async _font(slot) {
    if (!this.x.ztk_font_set) return;
    this._fonts ??= new Map();
    if (!this._fonts.has(slot)) this._fonts.set(slot, (async () => {
      const b = await fontBytes(this._fontBase ? new URL(FONT_FILES[slot], this._fontBase) : fontURLs()[slot]);
      if (this._closed) return;
      const p = this.x.ztk_alloc(b.length);
      if (!p) throw new Error("ztk_alloc: out of memory");
      new Uint8Array(this.x.memory.buffer, p, b.length).set(b);
      if (!this.x.ztk_font_set(slot, p, b.length)) this.x.ztk_free(p, b.length);
    })());
    return this._fonts.get(slot);
  }

  /// Sets the color scheme: true for dark.
  setDark(on) {
    this.x.ztk_dark(Boolean(on));
  }

  _print(p, n) {
    const t = new TextDecoder().decode(new Uint8Array(this.x.memory.buffer, p, n));
    this._out += t;
  }

  _allowDom(DomHost, root, html) {
    if (!DomHost) throw new Error("dom: the module ztcl.mjs has no DomHost");
    if (!root) throw new Error("dom: no domRoot and no document.body");
    if (!this.x.ztk_dom_allow) throw new Error("dom: this ztk.wasm has no dom (an older build)");
    this._domHost = new DomHost({ exports: this.x, alloc: (n) => this.x.ztk_alloc(n), root, html, kick: () => this._kick() });
    if (this.x.ztk_dom_allow() !== 0) throw new Error("ztk_dom_allow: out of memory");
  }

  // Runs f with the limits, and gives { ok, result, output }.
  _call(f, units = this.computeLimit) {
    if (this._closed) throw new Error("the interpreter is closed");
    this._out = "";
    this.x.ztk_set_limits(bigLimit(units), bigLimit(this.memLimit));
    const rc = f();
    const result = new TextDecoder().decode(new Uint8Array(this.x.memory.buffer, this.x.ztk_result_ptr(), this.x.ztk_result_len()));
    const output = this._out;
    this._out = "";
    if (output && this.onOutput) this.onOutput(output);
    return { ok: rc === 0, result, output };
  }

  // Copies a string (as UTF-8) or a Uint8Array into the memory of the
  // module for f(ptr, len).
  _withBytes(data, f) {
    return typeof data === "string" ? this._withText(data, f) : this._withRaw(data, f);
  }

  _withRaw(b, f) {
    const p = this.x.ztk_alloc(Math.max(b.length, 1));
    if (!p) throw new Error("ztk_alloc: out of memory");
    new Uint8Array(this.x.memory.buffer, p, b.length).set(b);
    try { return f(p, b.length); } finally { this.x.ztk_free(p, Math.max(b.length, 1)); }
  }

  _result() {
    return new TextDecoder().decode(new Uint8Array(this.x.memory.buffer, this.x.ztk_result_ptr(), this.x.ztk_result_len()));
  }

  // Copies text into the memory of the module for f(ptr, len).
  _withText(text, f) {
    const b = new TextEncoder().encode(String(text));
    const p = this.x.ztk_alloc(Math.max(b.length, 1));
    if (!p) throw new Error("ztk_alloc: out of memory");
    new Uint8Array(this.x.memory.buffer, p, b.length).set(b);
    try { return f(p, b.length); } finally { this.x.ztk_free(p, Math.max(b.length, 1)); }
  }

  /// Runs a script at the global level.
  eval(text) {
    const r = this._call(() => this._withText(text, (p, n) => this.x.ztk_eval(p, n)));
    this._plan();
    return r;
  }

  /// Runs the scripts of the events of `dom on` in the queue, each with
  /// domComputeLimit, and then the timers that are due.
  runEvents() {
    const r = { ok: true, result: "", output: "" };
    const add = (one) => {
      if (!one.ok && r.ok) [r.ok, r.result] = [false, one.result];
      else if (r.ok) r.result = one.result;
      r.output += one.output;
    };
    for (const { script, vals } of this._domHost?.take() ?? []) {
      add(this._call(() => this._withText(script, (sp, sn) => this._withText(vals.join("\0"), (vp, vn) => this.x.ztk_dom_event(sp, sn, vp, vn))), this.domComputeLimit));
    }
    // The events of web::, such as the messages of ztcl::websocket.
    for (const ev of this._web?.bridge.take() ?? []) {
      add(this._call(() => webEvent(this._web, (t, f) => this._withBytes(t, f), this.x, ev), this.domComputeLimit));
    }
    if (this.x.ztk_next_ms() === 0 || this._due) add(this._call(() => { this._due = false; this.x.ztk_frame(performance.now()); return 0; }));
    this._plan();
    return r;
  }

  // Runs the queue of DOM events from a timer of setTimeout.
  _kick() {
    if (this._kickTimer !== null || this._closed) return;
    this._kickTimer = setTimeout(() => {
      this._kickTimer = null;
      if (this._closed) return;
      const r = this.runEvents();
      this.onEvents?.(r);
    }, 0);
  }

  // Sets a timer for the next timer of the script (`after`), or for the
  // next frame that the module asks for.
  _plan() {
    if (this._closed) return;
    if (this._timer !== null) clearTimeout(this._timer);
    this._timer = null;
    const ms = this.x.ztk_next_ms();
    if (ms < 0) return;
    // The window does not show: a frame of an animation can wait.
    this._timer = setTimeout(() => {
      this._timer = null;
      if (this._closed) return;
      this._due = true;
      const r = this.runEvents();
      this.onEvents?.(r);
    }, Math.max(ms, 16));
  }

  /// Ends the timers and the listeners of `dom on`. Drop the Interp after
  /// this call.
  close() {
    this._closed = true;
    clearTimeout(this._timer);
    clearTimeout(this._kickTimer);
    this._domHost?.close();
    this._domHost = null;
  }
}
