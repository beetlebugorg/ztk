// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// The WebGPU renderer of the web build. It draws the scene of a frame in
// one render pass: the quads go into a storage buffer, and one instanced
// draw of a triangle strip with 4 vertices draws them. The vertex stage
// reads its quad by the instance index and covers the quad rectangle,
// with a margin for the anti-aliased edge and the shadow blur, cut to the
// clip. The fragment stage has the formulas of src/render/renderer.zig:
// roundedDistance, boxCoverage, shadowCoverage, and gradientT. It gives a
// premultiplied color, and the blend is ONE and ONE_MINUS_SRC_ALPHA on a
// UNORM target, so the result equals "source over" on the sRGB values of
// the CPU renderer. The glyph atlas is an r8unorm texture of 1024 by 1024
// texels.
//
// The canvas color space is sRGB. Where the display has the P3 gamut, the
// canvas is display-p3 and the vertex stage converts each sRGB color of
// the scene to P3: the sRGB curve to linear, the 3 by 3 matrix of the two
// primaries, and the curve back. The blend then works on P3 values.
//
// All canvases of a page share one GPUDevice. When the device is lost,
// each renderer asks for a new device, makes its pipeline again, sets the
// atlas version back so that the next draw uploads the atlas again, and
// calls its `restored` function, which draws the last scene again.
//
// The renderer calls its `failed` function when the GPU gives an error
// or when no new device comes after a loss. The page then renders with
// WebGL 2 (web/ztk.js). An error in the pipeline at the start makes
// createWebGPU reject before it gets the context of the canvas.

const QUAD_BYTES = 160;
// The bytes of a vertex of a mesh (src/render/meshgpu.zig, Vert).
const MESH_BYTES = 72;
const ATLAS = 1024;

// Fills a box of the target with one color and no blend: a render pass
// clears only a whole attachment, and damage clears a part (ztk#689).
const CLEAR_WGSL = /* wgsl */ `
@group(0) @binding(0) var<uniform> color: vec4f;
@vertex fn vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
  return vec4f(f32(i & 1u) * 4.0 - 1.0, f32(i >> 1u) * 4.0 - 1.0, 0.0, 1.0);
}
@fragment fn fs() -> @location(0) vec4f { return color; }
`;

const WGSL = /* wgsl */ `
struct Quad {
  rect: vec4f, clip: vec4f, radii: vec4f, border: vec4f,
  fill: vec4f, fill2: vec4f, border_color: vec4f, uv: vec4f, params: vec4f,
  kind: u32, shape: u32, pad1: u32, pad2: u32,
};
struct Uniforms { size: vec2f, p3: u32, pad: u32 };
@group(0) @binding(0) var<uniform> u: Uniforms;
@group(0) @binding(1) var<storage, read> quads: array<Quad>;
@group(0) @binding(2) var atlas: texture_2d<f32>;
@group(0) @binding(3) var images: texture_2d<f32>;

struct V {
  @builtin(position) pos: vec4f,
  @location(0) @interpolate(flat) idx: u32,
  @location(1) @interpolate(flat) fill: vec4f,
  @location(2) @interpolate(flat) fill2: vec4f,
  @location(3) @interpolate(flat) border_color: vec4f,
};

fn toLinear(c: f32) -> f32 {
  if (c <= 0.04045) { return c / 12.92; }
  return pow((c + 0.055) / 1.055, 2.4);
}
fn toCurve(c: f32) -> f32 {
  if (c <= 0.0031308) { return c * 12.92; }
  return 1.055 * pow(c, 1.0 / 2.4) - 0.055;
}
// An sRGB color to Display P3, with the alpha kept.
fn toP3(c: vec4f) -> vec4f {
  let l = vec3f(toLinear(c.r), toLinear(c.g), toLinear(c.b));
  let p = vec3f(
    0.8224621 * l.r + 0.1775380 * l.g,
    0.0331941 * l.r + 0.9668058 * l.g,
    0.0170827 * l.r + 0.0723974 * l.g + 0.9105199 * l.b);
  return vec4f(toCurve(p.r), toCurve(p.g), toCurve(p.b), c.a);
}

// The meshes of the drawing API (src/render/meshgpu.zig, Vert; the rule
// of src/render/shaders/mesh.frag). The color is premultiplied.
struct MIn {
  @location(0) pos: vec2f, @location(1) off: vec2f, @location(2) ext: vec2f,
  @location(3) hw: f32, @location(4) cov: f32, @location(5) color: vec4f, @location(6) clip: vec4f,
  @location(7) quad: u32, @location(8) paint: u32,
};
struct MV {
  @builtin(position) pos: vec4f,
  @location(0) off: vec2f, @location(1) ext: vec2f, @location(2) @interpolate(flat) hw: f32,
  @location(3) cov: f32, @location(4) @interpolate(flat) color: vec4f, @location(5) @interpolate(flat) clip: vec4f,
  @location(6) @interpolate(flat) quad: u32, @location(7) @interpolate(flat) paint: u32,
};
@vertex fn mvs(m: MIn) -> MV {
  var v: MV;
  let ndc = m.pos / u.size * 2.0 - 1.0;
  v.pos = vec4f(ndc.x, -ndc.y, 0.0, 1.0);
  v.off = m.off; v.ext = m.ext; v.hw = m.hw; v.cov = m.cov; v.clip = m.clip;
  v.quad = m.quad; v.paint = m.paint;
  v.color = m.color;
  if (u.p3 != 0u && m.color.a > 0.0) {
    let c = toP3(vec4f(m.color.rgb / m.color.a, m.color.a));
    v.color = vec4f(c.rgb * c.a, c.a);
  }
  return v;
}
@fragment fn mfs(v: MV) -> @location(0) vec4f {
  let p = v.pos.xy;
  if (p.x < v.clip.x || p.y < v.clip.y || p.x >= v.clip.x + v.clip.z || p.y >= v.clip.y + v.clip.w) { discard; }
  var cov = clamp(v.cov, 0.0, 1.0);
  if (v.hw > 0.0) {
    cov = min(clamp(v.hw + 0.5 - length(v.off), 0.0, 1.0), clamp(v.hw + 0.5 - length(v.ext), 0.0, 1.0));
  }
  if (cov <= 0.0) { discard; }
  if (v.paint == 0u) { return v.color * cov; }
  // A mesh with a paint (MeshPaint of src/render/raster/raster.zig): the
  // quads are flat, so the paint needs no move of a node.
  let q = quads[v.quad];
  var col: vec4f;
  if (v.paint == 1u) {
    // The fields of a ramp quad from those of the mesh.
    var r = q;
    r.fill = q.radii;
    r.fill2 = q.border;
    r.uv = vec4f(q.uv.y, q.uv.z, 256.0, 1.0);
    r.params = vec4f(q.params.x, q.params.y, q.uv.w, q.params.w);
    col = rampColor(r, rampT(r, p));
  } else {
    col = tileColor(q, p);
  }
  col *= q.fill;
  if (u.p3 != 0u) { col = toP3(col); }
  let a = col.a * q.params.w;
  return vec4f(col.rgb * a, a) * cov;
}

// The texel of the tile of a mesh at p: nearest, and repeated (tileColor
// of src/render/raster/raster.zig).
fn tileColor(q: Quad, p: vec2f) -> vec4f {
  let t = q.border_color;
  if (!(t.z >= 1.0) || !(t.w >= 1.0)) { return vec4f(0.0); }
  let uu = q.radii.x * p.x + q.radii.z * p.y + q.border.x;
  let vv = q.radii.y * p.x + q.radii.w * p.y + q.border.y;
  let iu = floor(uu) - floor(floor(uu) / t.z) * t.z;
  let iv = floor(vv) - floor(floor(vv) / t.w) * t.w;
  return textureLoad(images, vec2i(i32(t.x + iu), i32(t.y + iv)), 0);
}

@vertex fn vs(@builtin(vertex_index) vi: u32, @builtin(instance_index) ii: u32) -> V {
  let q = quads[ii];
  var pad = 0.0;
  if (q.kind == 0u || q.kind == 6u) { pad = 1.0; }
  if (q.kind == 1u) { pad = max(q.params.z, 1.0) + 1.0; }
  let lo = max(q.rect.xy - pad, q.clip.xy);
  let hi = max(min(q.rect.xy + q.rect.zw + pad, q.clip.xy + q.clip.zw), lo);
  let corner = vec2f(f32(vi & 1u), f32(vi >> 1u));
  let ndc = mix(lo, hi, corner) / u.size * 2.0 - 1.0;
  var v: V;
  v.pos = vec4f(ndc.x, -ndc.y, 0.0, 1.0);
  v.idx = ii;
  v.fill = q.fill;
  v.fill2 = q.fill2;
  v.border_color = q.border_color;
  if (u.p3 != 0u) {
    v.fill = toP3(q.fill);
    v.fill2 = toP3(q.fill2);
    v.border_color = toP3(q.border_color);
  }
  return v;
}

fn clamp01(x: f32) -> f32 { return clamp(x, 0.0, 1.0); }

fn cornerLen(mx: f32, my: f32, shape: u32) -> f32 {
  // A smooth corner (corner-shape: smooth) is a superellipse of
  // degree 4 in place of the circle.
  if ((shape & 0xffffu) == 1u) { let a = mx * mx; let b = my * my; return sqrt(sqrt(a * a + b * b)); }
  return sqrt(mx * mx + my * my);
}

fn roundedDistance(p: vec2f, rect: vec4f, radii: vec4f, shape: u32) -> f32 {
  let hw = rect.z * 0.5;
  let hh = rect.w * 0.5;
  let dx = p.x - (rect.x + hw);
  let dy = p.y - (rect.y + hh);
  let limit = min(hw, hh);
  var r = radii.z;
  if (dy < 0.0) {
    if (dx < 0.0) { r = radii.x; } else { r = radii.y; }
  } else if (dx < 0.0) {
    r = radii.w;
  }
  r = min(r, limit);
  let qx = abs(dx) - hw + r;
  let qy = abs(dy) - hh + r;
  let mx = max(qx, 0.0);
  let my = max(qy, 0.0);
  // A stepped corner (corner-shape: step): cells of s device pixels, in or out by the circle at the center of the cell.
  if ((shape & 0xffu) == 2u && mx > 0.0 && my > 0.0) {
    let s = f32((shape >> 8u) & 0xffu);
    let sx = (floor(mx / s) + 0.5) * s;
    let sy = (floor(my / s) + 0.5) * s;
    return select(1.0, -1.0, sx * sx + sy * sy <= r * r);
  }
  return min(max(qx, qy), 0.0) + cornerLen(mx, my, shape) - r;
}

fn boxCoverage(q: Quad, p: vec2f) -> vec2f {
  let outer = clamp01(0.5 - roundedDistance(p, q.rect, q.radii, q.shape));
  let bt = q.border.x;
  let br = q.border.y;
  let bb = q.border.z;
  let bl = q.border.w;
  if (bt == 0.0 && br == 0.0 && bb == 0.0 && bl == 0.0) { return vec2f(outer, 0.0); }
  let ir = vec4f(q.rect.x + bl, q.rect.y + bt, q.rect.z - bl - br, q.rect.w - bt - bb);
  if (ir.z <= 0.0 || ir.w <= 0.0) { return vec2f(0.0, outer); }
  let irad = vec4f(max(q.radii.x - max(bt, bl), 0.0), max(q.radii.y - max(bt, br), 0.0),
                   max(q.radii.z - max(bb, br), 0.0), max(q.radii.w - max(bb, bl), 0.0));
  let inner = clamp01(0.5 - roundedDistance(p, ir, irad, q.shape));
  return vec2f(inner, max(outer - inner, 0.0));
}

// shadowCoverage (src/render/shaders/quad.frag): params.x 2 is a band of
// a flare (center uv.xy, from uv.z to uv.w); 1 is an inset shadow, the
// padding box less the blurred hole (uv, radii fill2). q is the quad of
// the storage buffer, so fill2 has no conversion to display-p3.
fn shadowCoverage(q: Quad, p: vec2f) -> f32 {
  let blur = max(q.params.z, 1.0);
  if (q.params.x > 1.5) {
    let d = length(p - q.uv.xy);
    var in1 = 1.0;
    if (q.uv.w >= 0.0) { in1 = clamp01(q.uv.w - d + 0.5); }
    return clamp01(d - q.uv.z + 0.5) * in1;
  }
  if (q.params.x > 0.5) {
    let mask = clamp01(0.5 - roundedDistance(p, q.rect, q.radii, q.shape));
    let u = clamp01(0.5 - roundedDistance(p, q.uv, q.fill2, q.shape) / blur);
    return mask * (1.0 - u * u * (3.0 - 2.0 * u));
  }
  let d = roundedDistance(p, q.rect, q.radii, q.shape);
  let t = clamp01(0.5 - d / blur);
  return t * t * (3.0 - 2.0 * t);
}

fn gradientT(q: Quad, p: vec2f) -> f32 {
  let dx = q.params.x;
  let dy = q.params.y;
  let len = abs(q.rect.z * dx) + abs(q.rect.w * dy);
  if (len <= 0.0) { return 0.0; }
  return clamp01(((p.x - (q.rect.x + q.rect.z * 0.5)) * dx + (p.y - (q.rect.y + q.rect.w * 0.5)) * dy) / len + 0.5);
}

// rampT and rampColor: the t and the color of a ramp quad (kind 6), as in
// src/render/raster/raster.zig.
fn modf2(x: f32, y: f32) -> f32 { return x - y * floor(x / y); }

fn rampT(q: Quad, p: vec2f) -> f32 {
  let x = q.fill.x * p.x + q.fill.z * p.y + q.fill2.x;
  let y = q.fill.y * p.x + q.fill.w * p.y + q.fill2.y;
  let g = q.border_color;
  var raw = 0.0;
  let shape = u32(max(q.fill2.z, 0.0));
  if (shape == 0u) {
    let dx = g.z - g.x;
    let dy = g.w - g.y;
    let l2 = dx * dx + dy * dy;
    if (l2 != 0.0) { raw = ((x - g.x) * dx + (y - g.y) * dy) / l2; }
  } else if (shape == 1u) {
    if (!(g.z > 0.0)) {
      raw = 1.0;
    } else if (!(q.params.z > 0.0)) {
      raw = sqrt((x - g.x) * (x - g.x) + (y - g.y) * (y - g.y)) / g.z;
    } else {
      let qx = x - q.params.x;
      let qy = y - q.params.y;
      let fx = q.params.x - g.x;
      let fy = q.params.y - g.y;
      let a = qx * qx + qy * qy;
      if (a != 0.0) {
        let b = 2.0 * (fx * qx + fy * qy);
        let c = fx * fx + fy * fy - g.z * g.z;
        let disc = b * b - 4.0 * a * c;
        var s = -1.0;
        if (disc >= 0.0) { s = (-b + sqrt(disc)) / (2.0 * a); }
        raw = 1.0;
        if (s > 0.0) { raw = 1.0 / s; }
      }
    }
  } else {
    let ang = atan2(y - g.y, x - g.x) * (180.0 / 3.14159265358979) - g.z;
    raw = modf2(ang, 360.0) / 360.0;
  }
  if (!(abs(raw) <= 3.4e38)) { return 0.0; }
  let spread = u32(max(q.fill2.w, 0.0));
  if (spread == 0u) { return clamp01(raw); }
  if (spread == 1u) { return raw - floor(raw); }
  let m = modf2(raw, 2.0);
  if (m > 1.0) { return 2.0 - m; }
  return m;
}

fn rampColor(q: Quad, t: f32) -> vec4f {
  let w = max(q.uv.z, 1.0);
  let pos = t * (w - 1.0);
  let i0 = floor(pos);
  let f = pos - i0;
  let i1 = min(i0 + 1.0, w - 1.0);
  let a = textureLoad(images, vec2i(i32(q.uv.x + i0), i32(q.uv.y)), 0);
  let b = textureLoad(images, vec2i(i32(q.uv.x + i1), i32(q.uv.y)), 0);
  return a + (b - a) * f;
}

@fragment fn fs(v: V) -> @location(0) vec4f {
  let q = quads[v.idx];
  // The position has the pixel center (x + 0.5, y + 0.5), from the top left.
  let p = v.pos.xy;
  if (p.x < q.clip.x || p.y < q.clip.y || p.x >= q.clip.x + q.clip.z || p.y >= q.clip.y + q.clip.w) { discard; }
  let opacity = q.params.w;
  if (q.kind == 0u) {
    let c = boxCoverage(q, p);
    var col = v.fill;
    if (any(q.fill != q.fill2)) { col = mix(v.fill, v.fill2, gradientT(q, p)); }
    let fa = col.a * c.x * opacity;
    let ba = v.border_color.a * c.y * opacity;
    return vec4f(v.border_color.rgb * ba + col.rgb * fa * (1.0 - ba), 1.0 - (1.0 - fa) * (1.0 - ba));
  }
  if (q.kind == 1u) {
    let a = v.fill.a * shadowCoverage(q, p) * opacity;
    return vec4f(v.fill.rgb * a, a);
  }
  if (q.kind == 2u) {
    let t = vec2i(q.uv.xy) + vec2i(floor(p)) - vec2i(q.rect.xy);
    let a = v.fill.a * textureLoad(atlas, t, 0).r * opacity;
    return vec4f(v.fill.rgb * a, a);
  }
  if (q.kind == 3u) {
    // The bilinear filter of the CPU renderer, on four texels of the image page;
    // with params.x 1, the one texel under the pixel (nearest).
    var c: vec4f;
    if (q.params.x > 0.5) {
      c = textureLoad(images, vec2i(clamp(floor(q.uv.xy + (p - q.rect.xy) * (q.uv.zw / q.rect.zw)), vec2f(0.0), vec2f(textureDimensions(images)) - 1.0)), 0);
    } else {
      let uu = clamp(q.uv.xy + (p - q.rect.xy) * (q.uv.zw / q.rect.zw) - 0.5, vec2f(0.0), vec2f(textureDimensions(images)) - 2.0);
      let f = uu - floor(uu);
      let i = vec2i(floor(uu));
      c = mix(mix(textureLoad(images, i, 0), textureLoad(images, i + vec2i(1, 0), 0), f.x),
              mix(textureLoad(images, i + vec2i(0, 1), 0), textureLoad(images, i + vec2i(1, 1), 0), f.x), f.y);
    }
    if (u.p3 != 0u) { c = toP3(c); }
    let a = c.a * opacity;
    return vec4f(c.rgb * a, a);
  }
  if (q.kind == 6u) {
    // A ramp: the shape of a box with no border, the colors of a row of the image page.
    var col = rampColor(q, rampT(q, p));
    if (u.p3 != 0u) { col = toP3(col); }
    let a = col.a * boxCoverage(q, p).x * opacity;
    return vec4f(col.rgb * a, a);
  }
  discard;
  return vec4f(0.0);
}
`;

// One device for the page.
let devicePromise = null;
const lossListeners = new Set();

async function requestDevice() {
  if (!globalThis.navigator?.gpu) return null;
  // A browser that gives no answer in 3 seconds counts as one with no adapter.
  const late = new Promise((res) => setTimeout(() => res(null), 3000));
  const adapter = await Promise.race([navigator.gpu.requestAdapter(), late]);
  if (!adapter) return null;
  const device = await adapter.requestDevice();
  device.lost.then((info) => {
    devicePromise = null;
    for (const f of [...lossListeners]) f(info);
  });
  return device;
}

/// The shared device of the page, or null when the browser gives no adapter.
export function gpuDevice() {
  devicePromise ??= requestDevice().catch(() => null);
  return devicePromise;
}

/// True when the browser gives a WebGPU adapter and a device.
export async function webgpuAvailable() {
  return (await gpuDevice()) != null;
}

function srgbToP3(c) {
  const lin = (x) => (x <= 0.04045 ? x / 12.92 : ((x + 0.055) / 1.055) ** 2.4);
  const cur = (x) => (x <= 0.0031308 ? x * 12.92 : 1.055 * x ** (1 / 2.4) - 0.055);
  const [r, g, b] = [lin(c[0]), lin(c[1]), lin(c[2])];
  return [cur(0.8224621 * r + 0.177538 * g), cur(0.0331941 * r + 0.9668058 * g), cur(0.0170827 * r + 0.0723974 * g + 0.9105199 * b), c[3]];
}

/// Makes the WebGPU renderer for a canvas, or gives null when no adapter
/// exists. `ex` has the exports of ztk.wasm. `options.colorSpace` forces
/// "srgb" or "display-p3". `options.restored` runs after a device loss,
/// when the renderer can draw again. `options.failed(reason)` runs when
/// the renderer cannot draw.
export async function createWebGPU(canvas, ex, options = {}) {
  let device = await gpuDevice();
  if (!device) return null;
  const format = navigator.gpu.getPreferredCanvasFormat();
  const p3 = (options.colorSpace ?? (globalThis.matchMedia?.("(color-gamut: p3)").matches ? "display-p3" : "srgb")) === "display-p3";
  let pipeline, uniforms, atlasTex, imageTex, quadBuf, quadCap = 0, bindGroup = null;
  let meshPipeline, meshBuf, meshCap = 0, meshBindGroup = null;
  let atlasVersion = -1, configured = "", ready = false, closed = false;
  let restoring = null;
  // The frame, kept between draws: the texture of a WebGPU canvas is a new
  // one in each frame. `full` is true when the next draw draws all.
  let frameTex = null, clearPipeline, clearColor, clearGroup, full = true;

  // The texture of the image page with `rows` rows: the page grows
  // (`ztk_image_rows`).
  const makeImageTex = (rows) => device.createTexture({ size: [ATLAS, rows], format: "rgba8unorm", usage: GPUTextureUsage.TEXTURE_BINDING | GPUTextureUsage.COPY_DST });

  const build = () => {
    const module = device.createShaderModule({ code: WGSL });
    pipeline = device.createRenderPipeline({
      layout: "auto",
      vertex: { module, entryPoint: "vs" },
      fragment: {
        module, entryPoint: "fs",
        targets: [{ format, blend: {
          color: { srcFactor: "one", dstFactor: "one-minus-src-alpha", operation: "add" },
          alpha: { srcFactor: "one", dstFactor: "one-minus-src-alpha", operation: "add" },
        } }],
      },
      primitive: { topology: "triangle-strip" },
    });
    const blend = {
      color: { srcFactor: "one", dstFactor: "one-minus-src-alpha", operation: "add" },
      alpha: { srcFactor: "one", dstFactor: "one-minus-src-alpha", operation: "add" },
    };
    meshPipeline = device.createRenderPipeline({
      layout: "auto",
      vertex: { module, entryPoint: "mvs", buffers: [{ arrayStride: MESH_BYTES, attributes: [
        { shaderLocation: 0, offset: 0, format: "float32x2" },
        { shaderLocation: 1, offset: 8, format: "float32x2" },
        { shaderLocation: 2, offset: 16, format: "float32x2" },
        { shaderLocation: 3, offset: 24, format: "float32" },
        { shaderLocation: 4, offset: 28, format: "float32" },
        { shaderLocation: 5, offset: 32, format: "float32x4" },
        { shaderLocation: 6, offset: 48, format: "float32x4" },
        { shaderLocation: 7, offset: 64, format: "uint32" },
        { shaderLocation: 8, offset: 68, format: "uint32" },
      ] }] },
      fragment: { module, entryPoint: "mfs", targets: [{ format, blend }] },
      primitive: { topology: "triangle-list" },
    });
    const clearModule = device.createShaderModule({ code: CLEAR_WGSL });
    clearPipeline = device.createRenderPipeline({
      layout: "auto",
      vertex: { module: clearModule, entryPoint: "vs" },
      fragment: { module: clearModule, entryPoint: "fs", targets: [{ format }] },
      primitive: { topology: "triangle-list" },
    });
    clearColor = device.createBuffer({ size: 16, usage: GPUBufferUsage.UNIFORM | GPUBufferUsage.COPY_DST });
    clearGroup = device.createBindGroup({ layout: clearPipeline.getBindGroupLayout(0), entries: [{ binding: 0, resource: { buffer: clearColor } }] });
    meshCap = 0;
    meshBindGroup = null;
    uniforms = device.createBuffer({ size: 16, usage: GPUBufferUsage.UNIFORM | GPUBufferUsage.COPY_DST });
    atlasTex = device.createTexture({ size: [ATLAS, ATLAS], format: "r8unorm", usage: GPUTextureUsage.TEXTURE_BINDING | GPUTextureUsage.COPY_DST });
    imageTex = makeImageTex(ATLAS);
    quadCap = 0;
    bindGroup = null;
    atlasVersion = -1;
    configured = "";
    ready = true;
  };
  device.pushErrorScope("validation");
  device.pushErrorScope("internal");
  build();
  const errors = [await device.popErrorScope(), await device.popErrorScope()].filter(Boolean);
  if (errors.length > 0) throw new Error(`the pipeline gave an error: ${errors[0].message}`);
  const ctx = canvas.getContext("webgpu");
  if (!ctx) return null;
  const onError = (e) => { if (!closed) options.failed?.(`gave an error: ${e.error?.message}`); };
  let errorDevice = device;
  errorDevice.addEventListener("uncapturederror", onError);

  const configure = (w, h) => {
    const key = `${w}x${h}`;
    if (configured === key) return;
    configured = key;
    frameTex?.destroy();
    frameTex = device.createTexture({ size: [w, h], format, usage: GPUTextureUsage.RENDER_ATTACHMENT | GPUTextureUsage.COPY_SRC });
    full = true;
    ctx.configure({ device, format, usage: GPUTextureUsage.RENDER_ATTACHMENT | GPUTextureUsage.COPY_DST, alphaMode: options.transparent ? "premultiplied" : "opaque", colorSpace: p3 ? "display-p3" : "srgb" });
  };

  const onLoss = (info) => {
    if (closed) return;
    ready = false;
    restoring = (async () => {
      device = await gpuDevice();
      if (closed) return false;
      if (!device) {
        options.failed?.("lost its device");
        return false;
      }
      errorDevice.removeEventListener("uncapturederror", onError);
      errorDevice = device;
      errorDevice.addEventListener("uncapturederror", onError);
      build();
      options.restored?.();
      return true;
    })();
  };
  lossListeners.add(onLoss);

  // Copies the kept frame to the texture of the canvas.
  const present = (enc) => enc.copyTextureToTexture({ texture: frameTex }, { texture: ctx.getCurrentTexture() }, [frameTex.width, frameTex.height]);

  // `show` is true when the canvas must have the image after a draw with
  // no change also: a snapshot reads it in the same task.
  const draw = (n, _w, _h, show = false) => {
    if (!ready) return;
    const w = canvas.width, h = canvas.height;
    configure(w, h);
    const v = ex.ztk_atlas_version();
    if (v !== atlasVersion) {
      const p = ex.ztk_atlas();
      if (p) {
        device.queue.writeTexture({ texture: atlasTex }, new Uint8Array(ex.memory.buffer, p, ATLAS * ATLAS), { bytesPerRow: ATLAS }, [ATLAS, ATLAS]);
        const ip = ex.ztk_images ? ex.ztk_images() : 0;
        if (ip) {
          const rows = ex.ztk_image_rows ? ex.ztk_image_rows() : ATLAS;
          if (rows !== imageTex.height) {
            imageTex.destroy();
            imageTex = makeImageTex(rows);
            bindGroup = null;
            meshBindGroup = null;
          }
          device.queue.writeTexture({ texture: imageTex }, new Uint8Array(ex.memory.buffer, ip, ATLAS * rows * 4), { bytesPerRow: ATLAS * 4 }, [ATLAS, rows]);
        }
        atlasVersion = v;
      }
    }
    // The damage of the frame (ztk#689), as in the WebGL 2 renderer: a
    // frame draws only in its boxes, and one with no change draws nothing.
    // The call records each frame, also a full one.
    const d = ex.ztk_damage ? ex.ztk_damage(v) : -1;
    const nd = full ? -1 : d;
    full = false;
    if (nd === 0) {
      if (show) {
        const enc = device.createCommandEncoder();
        present(enc);
        device.queue.submit([enc.finish()]);
      }
      return;
    }
    const boxes = nd > 0 ? new Int32Array(ex.memory.buffer, ex.ztk_damage_rects(), nd * 4).slice() : null;
    if (n > quadCap) {
      quadBuf?.destroy();
      quadCap = Math.max(256, 2 ** Math.ceil(Math.log2(n)));
      quadBuf = device.createBuffer({ size: quadCap * QUAD_BYTES, usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_DST });
      bindGroup = null;
      meshBindGroup = null;
    }
    if (!quadBuf) {
      quadCap = 256;
      quadBuf = device.createBuffer({ size: quadCap * QUAD_BYTES, usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_DST });
    }
    bindGroup ??= device.createBindGroup({
      layout: pipeline.getBindGroupLayout(0),
      entries: [
        { binding: 0, resource: { buffer: uniforms } },
        { binding: 1, resource: { buffer: quadBuf } },
        { binding: 2, resource: atlasTex.createView() },
        { binding: 3, resource: imageTex.createView() },
      ],
    });
    const u = new ArrayBuffer(16);
    new Float32Array(u, 0, 2).set([w, h]);
    new Uint32Array(u, 8, 1)[0] = p3 ? 1 : 0;
    device.queue.writeBuffer(uniforms, 0, u);
    if (n > 0) {
      // The call can make the memory grow, so it comes before the buffer.
      const at = ex.ztk_quads();
      device.queue.writeBuffer(quadBuf, 0, ex.memory.buffer, at, n * QUAD_BYTES);
    }
    let c = Array.from(new Float32Array(ex.memory.buffer, ex.ztk_clear_color(), 4));
    // An opaque canvas clears with alpha 1. A transparent one clears
    // with the alpha of the toplevel, premultiplied as the canvas takes it.
    const clearOf = (v) => options.transparent ? { r: v[0] * v[3], g: v[1] * v[3], b: v[2] * v[3], a: v[3] } : { r: v[0], g: v[1], b: v[2], a: 1 };
    if (p3) c = srgbToP3(c);
    const enc = device.createCommandEncoder();
    const pass = enc.beginRenderPass({
      colorAttachments: [{ view: frameTex.createView(), loadOp: boxes ? "load" : "clear", storeOp: "store", clearValue: clearOf(c) }],
    });
    const runs = n > 0 && ex.ztk_mesh_runs ? ex.ztk_mesh_runs() : 0;
    if (runs > 0) {
      const count = ex.ztk_mesh_vert_count();
      if (count > meshCap) {
        meshBuf?.destroy();
        meshCap = Math.max(1024, 2 ** Math.ceil(Math.log2(count)));
        meshBuf = device.createBuffer({ size: meshCap * MESH_BYTES, usage: GPUBufferUsage.VERTEX | GPUBufferUsage.COPY_DST });
      }
      if (count > 0) device.queue.writeBuffer(meshBuf, 0, ex.memory.buffer, ex.ztk_mesh_verts(), count * MESH_BYTES);
      // The quads and the image page: a mesh with a paint reads both.
      meshBindGroup ??= device.createBindGroup({ layout: meshPipeline.getBindGroupLayout(0), entries: [
        { binding: 0, resource: { buffer: uniforms } },
        { binding: 1, resource: { buffer: quadBuf } },
        { binding: 3, resource: imageTex.createView() },
      ] });
    }
    // The quads in runs between the mesh quads, in paint order.
    const r = runs > 0 ? new Uint32Array(ex.memory.buffer, ex.ztk_mesh_run_ptr(), runs * 3).slice() : null;
    const paint = () => {
      if (n > 0 && runs === 0) {
        pass.setPipeline(pipeline);
        pass.setBindGroup(0, bindGroup);
        pass.draw(4, n);
      } else if (runs > 0) {
        let start = 0;
        const quadRun = (end) => {
          if (end <= start) return;
          pass.setPipeline(pipeline);
          pass.setBindGroup(0, bindGroup);
          pass.draw(4, end - start, 0, start);
        };
        for (let i = 0; i < runs; i++) {
          quadRun(r[i * 3]);
          if (r[i * 3 + 2] > 0) {
            pass.setPipeline(meshPipeline);
            pass.setBindGroup(0, meshBindGroup);
            pass.setVertexBuffer(0, meshBuf);
            pass.draw(r[i * 3 + 2], 1, r[i * 3 + 1], 0);
          }
          start = r[i * 3] + 1;
        }
        quadRun(n);
      }
    };
    if (boxes) {
      const k = clearOf(c);
      device.queue.writeBuffer(clearColor, 0, new Float32Array([k.r, k.g, k.b, k.a]));
      for (let i = 0; i < nd; i++) {
        const [x0, y0, x1, y1] = boxes.subarray(i * 4, i * 4 + 4);
        pass.setScissorRect(x0, y0, x1 - x0, y1 - y0);
        pass.setPipeline(clearPipeline);
        pass.setBindGroup(0, clearGroup);
        pass.draw(3);
        paint();
      }
    } else {
      paint();
    }
    pass.end();
    present(enc);
    device.queue.submit([enc.finish()]);
  };

  return {
    name: "webgpu",
    colorSpace: p3 ? "display-p3" : "srgb",
    draw,
    // The next draw draws all.
    forget() {
      full = true;
      ex.ztk_damage_forget?.();
    },
    /// Destroys the device, as a lost GPU does, and waits until the renderer draws again.
    async lose() {
      const lost = new Promise((res) => {
        const f = () => { lossListeners.delete(f); res(); };
        lossListeners.add(f);
      });
      device.destroy();
      await lost;
      return (await restoring) ?? false;
    },
    destroy() {
      closed = true;
      lossListeners.delete(onLoss);
      errorDevice.removeEventListener("uncapturederror", onError);
      try { ctx.unconfigure(); } catch (_) { /* the device can be lost */ }
      quadBuf?.destroy();
      meshBuf?.destroy();
      uniforms?.destroy();
      clearColor?.destroy();
      frameTex?.destroy();
      atlasTex?.destroy();
      imageTex?.destroy();
    },
  };
}
