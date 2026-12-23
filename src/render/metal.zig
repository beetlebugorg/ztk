//! The Metal renderer of macOS. It draws a scene with one instanced draw
//! call, with the design of the Vulkan renderer: each `Quad` is one
//! instance, read from a shared buffer by its instance index, and the
//! vertex function makes the four corners of a triangle strip. The
//! fragment function has the formulas of `renderer.zig`. The shaders are
//! Metal Shading Language source that `init` compiles with
//! `newLibraryWithSource:options:error:`, so the build needs no Metal
//! compiler. Metal has its clip space y axis upward, so the vertex
//! function flips y. The pixel position of the fragment has its origin at
//! the top left and the 0.5 of the pixel center, as in Vulkan. A draw
//! commits one command buffer and waits for it, so the CPU and the GPU
//! never share a buffer. The instance buffer grows by a factor of two. The
//! atlas page is one R8 texture that uploads again when the generation of
//! the atlas changes. An offscreen target is a private RGBA8 texture, and
//! `readPixels` copies it to a shared buffer. A window draws into the
//! drawable of a `CAMetalLayer`, a BGRA8 texture, with a second pipeline
//! of the same shaders, and presents it with the command buffer.
//!
//! A mesh quad of the drawing API (`Kind.mesh`) is a list of triangles
//! from `meshgpu.zig`, three vertices each, in a second shared buffer,
//! with the shaders of `shaders/mesh.vert` and `mesh.frag` of Vulkan. The
//! quads draw in runs of one kind, in paint order: the quads, the holes,
//! and the meshes, each run with its own pipeline.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../sys/objc.zig");
const scene_mod = @import("../scene.zig");
const renderer_mod = @import("renderer.zig");
const batch_mod = @import("batch.zig");
const Kind = scene_mod.Kind;
const Atlas = @import("../text/atlas.zig").Atlas;
const external = @import("../text/external.zig");

/// The texture of an external image. `serial` is the `Texture.serial` of a
/// texture of the program, or 0.
const ExtTexture = struct { id: u32, w: u32, h: u32, texture: Id, serial: u64 = 0 };
const Scene = scene_mod.Scene;
const Quad = scene_mod.Quad;
const meshgpu = @import("meshgpu.zig");
const Image = renderer_mod.Image;
const Id = objc.Id;
const Sel = objc.Sel;

pub const available = true;

extern fn MTLCreateSystemDefaultDevice() ?Id;

// The values of the Metal enumerations that the renderer uses.
const pixel_r8 = 10; // MTLPixelFormatR8Unorm
const pixel_rgba8 = 70; // MTLPixelFormatRGBA8Unorm
pub const pixel_bgra8 = 80; // MTLPixelFormatBGRA8Unorm
const blend_zero = 0; // MTLBlendFactorZero
const blend_one = 1; // MTLBlendFactorOne
const blend_one_minus_src_alpha = 5; // MTLBlendFactorOneMinusSourceAlpha
const usage_shader_read = 1; // MTLTextureUsageShaderRead
const usage_render_target = 4; // MTLTextureUsageRenderTarget
const storage_private = 2; // MTLStorageModePrivate
const resource_shared = 0; // MTLResourceStorageModeShared
const load_load = 1; // MTLLoadActionLoad
const load_clear = 2; // MTLLoadActionClear
const store_store = 1; // MTLStoreActionStore
const primitive_triangle = 3; // MTLPrimitiveTypeTriangle
const primitive_triangle_strip = 4; // MTLPrimitiveTypeTriangleStrip
const status_completed = 4; // MTLCommandBufferStatusCompleted

const ClearColor = extern struct { r: f64, g: f64, b: f64, a: f64 };
const ScissorRect = extern struct { x: usize, y: usize, width: usize, height: usize };
const Origin = extern struct { x: usize, y: usize, z: usize };
const Size = extern struct { w: usize, h: usize, d: usize };
const Region = extern struct { origin: Origin, size: Size };
const CGSize = extern struct { w: f64, h: f64 };

const atlas_size: usize = Atlas.page_size;

const shader_source =
    \\#include <metal_stdlib>
    \\using namespace metal;
    \\
    \\struct Quad {
    \\    float4 rect; float4 clip; float4 radii; float4 border;
    \\    float4 fill; float4 fill2; float4 border_color; float4 uv; float4 params;
    \\    uint kind; uint shape; uint pad1; uint pad2;
    \\};
    \\
    \\struct Out {
    \\    float4 pos [[position]];
    \\    uint index [[flat]];
    \\};
    \\
    \\vertex Out quad_vertex(uint vid [[vertex_id]], uint iid [[instance_id]],
    \\                       const device Quad *quads [[buffer(0)]],
    \\                       constant float2 &target [[buffer(1)]]) {
    \\    Quad q = quads[iid];
    \\    float pad = 0.0;
    \\    if (q.kind == 0u || q.kind == 6u) pad = 1.0;
    \\    if (q.kind == 1u) pad = max(q.params.z, 1.0) + 1.0;
    \\    float2 lo = q.rect.xy - pad;
    \\    float2 hi = q.rect.xy + q.rect.zw + pad;
    \\    lo = max(lo, q.clip.xy);
    \\    hi = min(hi, q.clip.xy + q.clip.zw);
    \\    hi = max(hi, lo);
    \\    float2 corner = float2(float(vid & 1u), float(vid >> 1u));
    \\    float2 p = mix(lo, hi, corner) / target * 2.0 - 1.0;
    \\    Out o;
    \\    o.pos = float4(p.x, -p.y, 0.0, 1.0);
    \\    o.index = iid;
    \\    return o;
    \\}
    \\
    \\static float clamp01(float x) { return clamp(x, 0.0, 1.0); }
    \\
    \\static float cornerLen(float mx, float my, uint shape) {
    \\    // A smooth corner (corner-shape: smooth) is a superellipse of
    \\    // degree 4 in place of the circle.
    \\    if ((shape & 0xffffu) == 1u) { float a = mx * mx; float b = my * my; return sqrt(sqrt(a * a + b * b)); }
    \\    return sqrt(mx * mx + my * my);
    \\}
    \\
    \\static float roundedDistance(float2 p, float4 rect, float4 radii, uint shape) {
    \\    float hw = rect.z * 0.5;
    \\    float hh = rect.w * 0.5;
    \\    float dx = p.x - (rect.x + hw);
    \\    float dy = p.y - (rect.y + hh);
    \\    float limit = min(hw, hh);
    \\    int idx = (dy < 0.0) ? ((dx < 0.0) ? 0 : 1) : ((dx < 0.0) ? 3 : 2);
    \\    float r = min(radii[idx], limit);
    \\    float qx = abs(dx) - hw + r;
    \\    float qy = abs(dy) - hh + r;
    \\    float mx = max(qx, 0.0);
    \\    float my = max(qy, 0.0);
    \\    // A stepped corner (corner-shape: step): cells of s device pixels, in or out by the circle at the center of the cell.
    \\    if ((shape & 0xffu) == 2u && mx > 0.0 && my > 0.0) { float s = float((shape >> 8u) & 0xffu); float sx = (floor(mx / s) + 0.5) * s; float sy = (floor(my / s) + 0.5) * s; return (sx * sx + sy * sy <= r * r) ? -1.0 : 1.0; }
    \\    return min(max(qx, qy), 0.0) + cornerLen(mx, my, shape) - r;
    \\}
    \\
    \\static float2 boxCoverage(float2 p, Quad q) {
    \\    float outer = clamp01(0.5 - roundedDistance(p, q.rect, q.radii, q.shape));
    \\    float bt = q.border[0], br = q.border[1], bb = q.border[2], bl = q.border[3];
    \\    if (bt == 0.0 && br == 0.0 && bb == 0.0 && bl == 0.0) return float2(outer, 0.0);
    \\    float4 ir = float4(q.rect.x + bl, q.rect.y + bt, q.rect.z - bl - br, q.rect.w - bt - bb);
    \\    if (ir.z <= 0.0 || ir.w <= 0.0) return float2(0.0, outer);
    \\    float4 irad = float4(max(q.radii[0] - max(bt, bl), 0.0), max(q.radii[1] - max(bt, br), 0.0),
    \\                         max(q.radii[2] - max(bb, br), 0.0), max(q.radii[3] - max(bb, bl), 0.0));
    \\    float inner = clamp01(0.5 - roundedDistance(p, ir, irad, q.shape));
    \\    return float2(inner, max(outer - inner, 0.0));
    \\}
    \\
    \\static float shadowCoverage(float2 p, Quad q) {
    \\    float blur = max(q.params.z, 1.0);
    \\    if (q.params.x > 1.5) {
    \\        float d = length(p - q.uv.xy);
    \\        float in1 = q.uv.w < 0.0 ? 1.0 : clamp01(q.uv.w - d + 0.5);
    \\        return clamp01(d - q.uv.z + 0.5) * in1;
    \\    }
    \\    if (q.params.x > 0.5) {
    \\        float mask = clamp01(0.5 - roundedDistance(p, q.rect, q.radii, q.shape));
    \\        float u = clamp01(0.5 - roundedDistance(p, q.uv, q.fill2, q.shape) / blur);
    \\        return mask * (1.0 - u * u * (3.0 - 2.0 * u));
    \\    }
    \\    float d = roundedDistance(p, q.rect, q.radii, q.shape);
    \\    float t = clamp01(0.5 - d / blur);
    \\    return t * t * (3.0 - 2.0 * t);
    \\}
    \\
    \\static float gradientT(float2 p, Quad q) {
    \\    float dx = q.params.x, dy = q.params.y;
    \\    float len = abs(q.rect.z * dx) + abs(q.rect.w * dy);
    \\    if (len <= 0.0) return 0.0;
    \\    float cx = q.rect.x + q.rect.z * 0.5;
    \\    float cy = q.rect.y + q.rect.w * 0.5;
    \\    return clamp01(((p.x - cx) * dx + (p.y - cy) * dy) / len + 0.5);
    \\}
    \\
    \\// boxColor: the fill color of a box at p, inside its window of the
    \\// gradient line (uv: start, end, 1 for the last part, 1).
    \\static float4 boxColor(float2 p, Quad q) {
    \\    float t = gradientT(p, q);
    \\    if (!(q.uv.w > 0.0)) return mix(q.fill, q.fill2, t);
    \\    if (t < q.uv.x || t > q.uv.y || (t == q.uv.y && !(q.uv.z > 0.0))) return float4(0.0);
    \\    return mix(q.fill, q.fill2, q.uv.y > q.uv.x ? (t - q.uv.x) / (q.uv.y - q.uv.x) : 0.0);
    \\}
    \\
    \\// rampT and rampColor: the t and the color of a ramp quad (kind 6), as
    \\// in src/render/raster/raster.zig.
    \\static float modf2(float x, float y) { return x - y * floor(x / y); }
    \\
    \\static float rampT(float2 p, Quad q) {
    \\    float x = q.fill.x * p.x + q.fill.z * p.y + q.fill2.x;
    \\    float y = q.fill.y * p.x + q.fill.w * p.y + q.fill2.y;
    \\    float4 g = q.border_color;
    \\    float raw;
    \\    uint shape = uint(max(q.fill2.z, 0.0));
    \\    if (shape == 0u) {
    \\        float dx = g.z - g.x, dy = g.w - g.y;
    \\        float l2 = dx * dx + dy * dy;
    \\        raw = l2 == 0.0 ? 0.0 : ((x - g.x) * dx + (y - g.y) * dy) / l2;
    \\    } else if (shape == 1u) {
    \\        if (!(g.z > 0.0)) {
    \\            raw = 1.0;
    \\        } else if (!(q.params.z > 0.0)) {
    \\            raw = sqrt((x - g.x) * (x - g.x) + (y - g.y) * (y - g.y)) / g.z;
    \\        } else {
    \\            float qx = x - q.params.x, qy = y - q.params.y;
    \\            float fx = q.params.x - g.x, fy = q.params.y - g.y;
    \\            float a = qx * qx + qy * qy;
    \\            if (a == 0.0) {
    \\                raw = 0.0;
    \\            } else {
    \\                float b = 2.0 * (fx * qx + fy * qy);
    \\                float c = fx * fx + fy * fy - g.z * g.z;
    \\                float disc = b * b - 4.0 * a * c;
    \\                float s = disc < 0.0 ? -1.0 : (-b + sqrt(disc)) / (2.0 * a);
    \\                raw = s <= 0.0 ? 1.0 : 1.0 / s;
    \\            }
    \\        }
    \\    } else {
    \\        float ang = atan2(y - g.y, x - g.x) * (180.0 / 3.14159265358979) - g.z;
    \\        raw = modf2(ang, 360.0) / 360.0;
    \\    }
    \\    if (isnan(raw) || isinf(raw)) return 0.0;
    \\    uint spread = uint(max(q.fill2.w, 0.0));
    \\    if (spread == 0u) return clamp01(raw);
    \\    if (spread == 1u) return raw - floor(raw);
    \\    float m = modf2(raw, 2.0);
    \\    return m > 1.0 ? 2.0 - m : m;
    \\}
    \\
    \\static float4 rampColor(float t, Quad q, texture2d<float, access::read> images) {
    \\    float w = max(q.uv.z, 1.0);
    \\    float pos = t * (w - 1.0);
    \\    float i0 = floor(pos);
    \\    float f = pos - i0;
    \\    float i1 = min(i0 + 1.0, w - 1.0);
    \\    float4 a = images.read(uint2(uint(q.uv.x + i0), uint(q.uv.y)));
    \\    float4 b = images.read(uint2(uint(q.uv.x + i1), uint(q.uv.y)));
    \\    return a + (b - a) * f;
    \\}
    \\
    \\fragment float4 quad_fragment(Out in [[stage_in]], const device Quad *quads [[buffer(0)]],
    \\                              texture2d<float, access::read> atlas [[texture(0)]],
    \\                              texture2d<float, access::read> images [[texture(1)]]) {
    \\    Quad q = quads[in.index];
    \\    float2 p = in.pos.xy;
    \\    if (p.x < q.clip.x || p.y < q.clip.y || p.x >= q.clip.x + q.clip.z || p.y >= q.clip.y + q.clip.w) discard_fragment();
    \\    float opacity = q.params.w;
    \\    if (q.kind == 0u) {
    \\        float2 c = boxCoverage(p, q);
    \\        float4 col = (all(q.fill == q.fill2) && !(q.uv.w > 0.0)) ? q.fill : boxColor(p, q);
    \\        float fa = col.a * c.x * opacity;
    \\        float ba = q.border_color.a * c.y * opacity;
    \\        float3 rgb = q.border_color.rgb * ba + col.rgb * fa * (1.0 - ba);
    \\        return float4(rgb, 1.0 - (1.0 - fa) * (1.0 - ba));
    \\    } else if (q.kind == 1u) {
    \\        float a = q.fill.a * shadowCoverage(p, q) * opacity;
    \\        return float4(q.fill.rgb * a, a);
    \\    } else if (q.kind == 2u) {
    \\        int2 t = int2(q.uv.xy) + int2(floor(p)) - int2(q.rect.xy);
    \\        float a = q.fill.a * atlas.read(uint2(t)).r * opacity;
    \\        return float4(q.fill.rgb * a, a);
    \\    } else if (q.kind == 4u) {
    \\        // A hole: the pipeline of holes erases by the alpha.
    \\        return float4(0.0, 0.0, 0.0, boxCoverage(p, q).x);
    \\    } else if (q.kind == 3u || q.kind == 7u) {
    \\        // The bilinear filter of the CPU renderer, on four texels of the image page,
    \\        // or of an external image (kind 7, bound in place of the page), which has
    \\        // no border: its reads clamp to its last texel.
    \\        float2 last = q.kind == 7u ? float2(images.get_width() - 1, images.get_height() - 1) : float2(1022.0);
    \\        float2 u = clamp(q.uv.xy + (p - q.rect.xy) * (q.uv.zw / q.rect.zw) - 0.5, 0.0, last);
    \\        float2 f = u - floor(u);
    \\        uint2 i = uint2(floor(u));
    \\        uint2 j = q.kind == 7u ? min(i + 1, uint2(last)) : i + 1;
    \\        float4 c = mix(mix(images.read(i), images.read(uint2(j.x, i.y)), f.x),
    \\                       mix(images.read(uint2(i.x, j.y)), images.read(j), f.x), f.y);
    \\        float a = c.a * opacity;
    \\        return float4(c.rgb * a, a);
    \\    } else if (q.kind == 6u) {
    \\        // A ramp: the shape of a box with no border, the colors of a row of the image page.
    \\        float4 col = rampColor(rampT(p, q), q, images);
    \\        float a = col.a * boxCoverage(p, q).x * opacity;
    \\        return float4(col.rgb * a, a);
    \\    }
    \\    discard_fragment();
    \\    return float4(0.0);
    \\}
    \\
    \\// The meshes of the drawing API (render/meshgpu.zig, shaders/mesh.vert
    \\// and mesh.frag of Vulkan).
    \\struct MeshVert {
    \\    float2 pos; float2 off; float2 ext; float hw; float cov;
    \\    // packed: meshgpu.Vert is 72 bytes, and a float4 would align the
    \\    // struct to 16 and make it 80.
    \\    packed_float4 color; packed_float4 clip; uint quad; uint paint;
    \\};
    \\
    \\struct MeshOut {
    \\    float4 pos [[position]];
    \\    float2 off;
    \\    float2 ext;
    \\    float cov;
    \\    float hw [[flat]];
    \\    float4 color [[flat]];
    \\    float4 clip [[flat]];
    \\    uint quad [[flat]];
    \\    uint paint [[flat]];
    \\};
    \\
    \\vertex MeshOut mesh_vertex(uint vid [[vertex_id]], const device MeshVert *verts [[buffer(2)]],
    \\                           constant float2 &target [[buffer(1)]]) {
    \\    MeshVert v = verts[vid];
    \\    float2 p = v.pos / target * 2.0 - 1.0;
    \\    MeshOut o;
    \\    o.pos = float4(p.x, -p.y, 0.0, 1.0);
    \\    o.off = v.off;
    \\    o.ext = v.ext;
    \\    o.cov = v.cov;
    \\    o.hw = v.hw;
    \\    o.color = v.color;
    \\    o.clip = v.clip;
    \\    o.quad = v.quad;
    \\    o.paint = v.paint;
    \\    return o;
    \\}
    \\
    \\// A mesh that stays in its buffer from frame to frame (meshgpu.Still):
    \\// the vertices are before the move of the node, which is in radii.xy of
    \\// the quad (meshgpu.Meshes.place). The quad has the rest.
    \\struct StillVert { packed_float2 pos; packed_float2 off; packed_float2 ext; float cov; };
    \\
    \\vertex MeshOut mesh_still_vertex(uint vid [[vertex_id]], uint iid [[instance_id]],
    \\                                 const device Quad *quads [[buffer(0)]],
    \\                                 constant float2 &target [[buffer(1)]],
    \\                                 const device StillVert *verts [[buffer(3)]]) {
    \\    StillVert v = verts[vid];
    \\    Quad q = quads[iid];
    \\    float2 p = (float2(v.pos) + q.radii.xy) / target * 2.0 - 1.0;
    \\    float a = q.fill.w * q.params.w;
    \\    MeshOut o;
    \\    o.pos = float4(p.x, -p.y, 0.0, 1.0);
    \\    o.off = float2(v.off);
    \\    o.ext = float2(v.ext);
    \\    o.cov = v.cov;
    \\    o.hw = q.params.z;
    \\    o.color = float4(q.fill.rgb * a, a);
    \\    o.clip = q.clip;
    \\    o.quad = iid;
    \\    o.paint = 0u;
    \\    return o;
    \\}
    \\
    \\// The texel of the tile of a mesh at p: nearest, and repeated
    \\// (tileColor of render/raster/raster.zig).
    \\static float4 tileColor(float2 p, Quad q, texture2d<float, access::read> images) {
    \\    float4 t = q.border_color;
    \\    if (!(t.z >= 1.0) || !(t.w >= 1.0)) return float4(0.0);
    \\    float u = q.radii.x * p.x + q.radii.z * p.y + q.border.x;
    \\    float v = q.radii.y * p.x + q.radii.w * p.y + q.border.y;
    \\    if (isnan(u) || isinf(u) || isnan(v) || isinf(v)) return float4(0.0);
    \\    return images.read(uint2(uint(t.x + modf2(floor(u), t.z)), uint(t.y + modf2(floor(v), t.w))));
    \\}
    \\
    \\fragment float4 mesh_fragment(MeshOut in [[stage_in]], const device Quad *quads [[buffer(0)]],
    \\                              texture2d<float, access::read> images [[texture(1)]]) {
    \\    float2 p = in.pos.xy;
    \\    if (p.x < in.clip.x || p.y < in.clip.y || p.x >= in.clip.x + in.clip.z || p.y >= in.clip.y + in.clip.w) discard_fragment();
    \\    float cov = in.hw > 0.0
    \\        ? min(clamp(in.hw + 0.5 - length(in.off), 0.0, 1.0), clamp(in.hw + 0.5 - length(in.ext), 0.0, 1.0))
    \\        : clamp(in.cov, 0.0, 1.0);
    \\    if (cov <= 0.0) discard_fragment();
    \\    if (in.paint == 0u) return in.color * cov;
    \\    // A mesh with a paint (MeshPaint of render/raster/raster.zig). The
    \\    // quads are flat, so the paint needs no move of a node.
    \\    Quad q = quads[in.quad];
    \\    float4 col;
    \\    if (in.paint == 1u) {
    \\        // The fields of a ramp quad from those of the mesh.
    \\        Quad r = q;
    \\        r.fill = q.radii;
    \\        r.fill2 = q.border;
    \\        r.uv = float4(q.uv.y, q.uv.z, 256.0, 1.0);
    \\        r.params = float4(q.params.x, q.params.y, q.uv.w, q.params.w);
    \\        col = rampColor(rampT(p, r), r, images);
    \\    } else {
    \\        col = tileColor(p, q, images);
    \\    }
    \\    col *= q.fill;
    \\    float a = col.a * q.params.w;
    \\    return float4(col.rgb * a, a) * cov;
    \\}
;

/// The functions of the cheap pipelines, compiled after `shader_source` in
/// a second library: they call its functions, so a pixel has the
/// arithmetic of `quad_fragment`. The vertex function covers the
/// rectangle cut to the clip, with no padding: a quad of these pipelines
/// has full coverage on each pixel of it (`Batch.pipelineOf`).
const fast_source =
    \\
    \\vertex Out fast_vertex(uint vid [[vertex_id]], uint iid [[instance_id]],
    \\                       const device Quad *quads [[buffer(0)]],
    \\                       constant float2 &target [[buffer(1)]]) {
    \\    Quad q = quads[iid];
    \\    float2 lo = max(q.rect.xy, q.clip.xy);
    \\    float2 hi = min(q.rect.xy + q.rect.zw, q.clip.xy + q.clip.zw);
    \\    hi = max(hi, lo);
    \\    float2 corner = float2(float(vid & 1u), float(vid >> 1u));
    \\    float2 p = mix(lo, hi, corner) / target * 2.0 - 1.0;
    \\    Out o;
    \\    o.pos = float4(p.x, -p.y, 0.0, 1.0);
    \\    o.index = iid;
    \\    return o;
    \\}
    \\
    \\fragment float4 solid_fragment(Out in [[stage_in]], const device Quad *quads [[buffer(0)]]) {
    \\    Quad q = quads[in.index];
    \\    float fa = q.fill.a * 1.0 * q.params.w;
    \\    return float4(q.fill.rgb * fa * (1.0 - 0.0), 1.0 - (1.0 - fa) * (1.0 - 0.0));
    \\}
    \\
    \\fragment float4 grad_fragment(Out in [[stage_in]], const device Quad *quads [[buffer(0)]]) {
    \\    Quad q = quads[in.index];
    \\    float4 col = (all(q.fill == q.fill2) && !(q.uv.w > 0.0)) ? q.fill : boxColor(in.pos.xy, q);
    \\    float fa = col.a * 1.0 * q.params.w;
    \\    return float4(col.rgb * fa * (1.0 - 0.0), 1.0 - (1.0 - fa) * (1.0 - 0.0));
    \\}
    \\
    \\fragment float4 ramp_fragment(Out in [[stage_in]], const device Quad *quads [[buffer(0)]],
    \\                              texture2d<float, access::read> images [[texture(1)]]) {
    \\    Quad q = quads[in.index];
    \\    float4 col = rampColor(rampT(in.pos.xy, q), q, images);
    \\    float a = col.a * 1.0 * q.params.w;
    \\    return float4(col.rgb * a, a);
    \\}
    \\
    \\// The clear of a box of the damage: the color as it is, with no blend.
    \\fragment float4 clear_fragment(Out in [[stage_in]], const device Quad *quads [[buffer(0)]]) {
    \\    return quads[in.index].fill;
    \\}
;

pub const Options = struct {};

pub const Target = struct {
    texture: Id,
    width: u32,
    height: u32,
    /// What the texture holds, for the damage of the next draw.
    history: renderer_mod.History = .{},
};

/// The pipelines of one pixel format. The cheap ones are null when their
/// library did not compile: every quad then draws with `main`.
const Pipes = struct {
    main: Id,
    /// The holes (Kind.hole): "destination out".
    hole: Id,
    /// The meshes of the drawing API (Kind.mesh).
    mesh: Id,
    /// Those that stay in their buffer (`meshgpu.Still`).
    still: Id,
    solid: ?Id = null,
    grad: ?Id = null,
    ramp: ?Id = null,
    /// No blend: the clear of a box of the damage.
    clear: ?Id = null,

    fn release(p: *const Pipes) void {
        objc.release(p.main);
        objc.release(p.hole);
        objc.release(p.mesh);
        objc.release(p.still);
        inline for (.{ p.solid, p.grad, p.ramp, p.clear }) |o| if (o) |x| objc.release(x);
    }

    /// The pipeline of the run of quads with pipeline K of `Batch.pipelineOf`.
    fn of(p: *const Pipes, k: u2) Id {
        return switch (k) {
            1 => p.solid.?,
            2 => p.grad.?,
            3 => p.ramp.?,
            0 => p.main,
        };
    }
};

pub const Metal = struct {
    /// The layer of the draw presents with its Core Animation transaction.
    with_txn: bool = false,
    gpa: std.mem.Allocator,
    device: Id,
    queue: Id,
    /// The pipelines for an RGBA8 target and for a BGRA8 drawable.
    rgba: Pipes,
    bgra: Pipes,
    /// The quads that a draw keeps (`Batch.build`).
    batch: batch_mod.Batch,
    /// Whether a draw takes the shortcuts: it leaves out hidden quads,
    /// splits boxes for the cheap pipelines, and draws only the damage of
    /// an offscreen target. The tests draw both ways.
    shortcuts: bool = true,
    /// The boxes of the last draw to an offscreen target, or null when it
    /// drew all.
    damage: ?renderer_mod.Damage = null,
    atlas_texture: Id,
    atlas_generation: ?u32 = null,
    /// The RGBA image page of the atlas.
    image_texture: Id,
    image_generation: ?u32 = null,
    /// A texture for each external image of the atlas (`text/external.zig`).
    exts: std.ArrayListUnmanaged(ExtTexture) = .empty,
    instances: ?Id = null,
    instances_size: usize = 0,
    mesh_buf: ?Id = null,
    mesh_buf_size: usize = 0,
    /// The meshes of the frame: with `still` in `still_buf`, else in `mesh_buf`.
    meshes: meshgpu.Meshes = .{},
    still_buf: ?Id = null,
    still_size: usize = 0,
    /// The lists of `Scene.flattenedForMeshes`, kept from frame to frame.
    flat: Scene.Flat = .{},
    readback: ?Id = null,
    readback_size: usize = 0,
    target: ?*Target = null,

    pub fn init(gpa: std.mem.Allocator, _: Options) !*Metal {
        const pool = objc.Pool.push();
        defer pool.pop();
        const device = MTLCreateSystemDefaultDevice() orelse return error.NoMetal;
        errdefer objc.release(device);
        const queue = call(Id, device, "newCommandQueue", .{});
        errdefer objc.release(queue);

        var err: ?Id = null;
        const src = objc.nsString(shader_source);
        defer objc.release(src);
        const lib = objc.call(fn (Id, Sel, Id, ?Id, *?Id) callconv(.c) ?Id, device, "newLibraryWithSource:options:error:", .{ src, null, &err }) orelse {
            if (err) |e| logError("Metal shader", e);
            return error.MetalFailed;
        };
        defer objc.release(lib);
        const vname = objc.nsString("quad_vertex");
        defer objc.release(vname);
        const fname = objc.nsString("quad_fragment");
        defer objc.release(fname);
        const vfn = call(Id, lib, "newFunctionWithName:", .{vname});
        defer objc.release(vfn);
        const ffn = call(Id, lib, "newFunctionWithName:", .{fname});
        defer objc.release(ffn);

        const mvname = objc.nsString("mesh_vertex");
        defer objc.release(mvname);
        const mfname = objc.nsString("mesh_fragment");
        defer objc.release(mfname);
        const svname = objc.nsString("mesh_still_vertex");
        defer objc.release(svname);
        const svfn = call(Id, lib, "newFunctionWithName:", .{svname});
        defer objc.release(svfn);
        const mvfn = call(Id, lib, "newFunctionWithName:", .{mvname});
        defer objc.release(mvfn);
        const mffn = call(Id, lib, "newFunctionWithName:", .{mfname});
        defer objc.release(mffn);

        var rgba: Pipes = .{ .main = try makePipeline(device, vfn, ffn, pixel_rgba8, .over), .hole = undefined, .mesh = undefined, .still = undefined };
        errdefer objc.release(rgba.main);
        rgba.hole = try makePipeline(device, vfn, ffn, pixel_rgba8, .hole);
        errdefer objc.release(rgba.hole);
        rgba.mesh = try makePipeline(device, mvfn, mffn, pixel_rgba8, .over);
        errdefer objc.release(rgba.mesh);
        rgba.still = try makePipeline(device, svfn, mffn, pixel_rgba8, .over);
        errdefer objc.release(rgba.still);
        var bgra: Pipes = .{ .main = try makePipeline(device, vfn, ffn, pixel_bgra8, .over), .hole = undefined, .mesh = undefined, .still = undefined };
        errdefer objc.release(bgra.main);
        bgra.hole = try makePipeline(device, vfn, ffn, pixel_bgra8, .hole);
        errdefer objc.release(bgra.hole);
        bgra.mesh = try makePipeline(device, mvfn, mffn, pixel_bgra8, .over);
        errdefer objc.release(bgra.mesh);
        bgra.still = try makePipeline(device, svfn, mffn, pixel_bgra8, .over);
        errdefer objc.release(bgra.still);
        addFast(device, &rgba, pixel_rgba8);
        addFast(device, &bgra, pixel_bgra8);

        const tdesc = objc.call(fn (objc.Class, Sel, usize, usize, usize, bool) callconv(.c) Id, objc.class("MTLTextureDescriptor").?, "texture2DDescriptorWithPixelFormat:width:height:mipmapped:", .{ pixel_r8, atlas_size, atlas_size, false });
        callVoid(tdesc, "setUsage:", .{@as(usize, usage_shader_read)});
        const atlas_texture = call(Id, device, "newTextureWithDescriptor:", .{tdesc});
        errdefer objc.release(atlas_texture);
        const idesc = objc.call(fn (objc.Class, Sel, usize, usize, usize, bool) callconv(.c) Id, objc.class("MTLTextureDescriptor").?, "texture2DDescriptorWithPixelFormat:width:height:mipmapped:", .{ pixel_rgba8, atlas_size, atlas_size, false });
        callVoid(idesc, "setUsage:", .{@as(usize, usage_shader_read)});
        const image_texture = call(Id, device, "newTextureWithDescriptor:", .{idesc});

        const m = try gpa.create(Metal);
        m.* = .{ .gpa = gpa, .device = device, .queue = queue, .rgba = rgba, .bgra = bgra, .batch = .init(gpa), .atlas_texture = atlas_texture, .image_texture = image_texture };
        return m;
    }

    /// Makes the cheap pipelines of P from the library of `fast_source`.
    /// A failure leaves them null, with a line on stderr.
    fn addFast(device: Id, p: *Pipes, format: usize) void {
        var err: ?Id = null;
        const src = objc.nsString(shader_source ++ fast_source);
        defer objc.release(src);
        const lib = objc.call(fn (Id, Sel, Id, ?Id, *?Id) callconv(.c) ?Id, device, "newLibraryWithSource:options:error:", .{ src, null, &err }) orelse {
            if (err) |e| logError("Metal shader of the cheap pipelines", e);
            return;
        };
        defer objc.release(lib);
        const names = [_][:0]const u8{ "fast_vertex", "solid_fragment", "grad_fragment", "ramp_fragment", "clear_fragment" };
        var fns: [names.len]Id = undefined;
        for (names, 0..) |name, i| {
            const s = objc.nsString(name);
            defer objc.release(s);
            fns[i] = call(?Id, lib, "newFunctionWithName:", .{s}) orelse {
                for (fns[0..i]) |f| objc.release(f);
                return;
            };
        }
        defer for (fns) |f| objc.release(f);
        const solid = makePipeline(device, fns[0], fns[1], format, .over) catch return;
        const grad = makePipeline(device, fns[0], fns[2], format, .over) catch {
            objc.release(solid);
            return;
        };
        const ramp = makePipeline(device, fns[0], fns[3], format, .over) catch {
            objc.release(solid);
            objc.release(grad);
            return;
        };
        const clear = makePipeline(device, fns[0], fns[4], format, .copy) catch {
            objc.release(solid);
            objc.release(grad);
            objc.release(ramp);
            return;
        };
        p.solid = solid;
        p.grad = grad;
        p.ramp = ramp;
        p.clear = clear;
    }

    pub fn deinit(m: *Metal) void {
        if (m.instances) |b| objc.release(b);
        if (m.mesh_buf) |b| objc.release(b);
        if (m.still_buf) |b| objc.release(b);
        m.meshes.deinit(m.gpa);
        m.flat.deinit(m.gpa);
        if (m.readback) |b| objc.release(b);
        objc.release(m.atlas_texture);
        objc.release(m.image_texture);
        for (m.exts.items) |e| objc.release(e.texture);
        m.exts.deinit(m.gpa);
        m.rgba.release();
        m.bgra.release();
        m.batch.deinit();
        objc.release(m.queue);
        objc.release(m.device);
        m.gpa.destroy(m);
    }

    /// The name of the GPU.
    pub fn deviceName(m: *const Metal) []const u8 {
        return objc.utf8(call(Id, m.device, "name", .{}));
    }

    pub fn createOffscreen(m: *Metal, width: u32, height: u32) !*Target {
        const desc = objc.call(fn (objc.Class, Sel, usize, usize, usize, bool) callconv(.c) Id, objc.class("MTLTextureDescriptor").?, "texture2DDescriptorWithPixelFormat:width:height:mipmapped:", .{ pixel_rgba8, width, height, false });
        callVoid(desc, "setUsage:", .{@as(usize, usage_render_target | usage_shader_read)});
        callVoid(desc, "setStorageMode:", .{@as(usize, storage_private)});
        const tex = objc.call(fn (Id, Sel, Id) callconv(.c) ?Id, m.device, "newTextureWithDescriptor:", .{desc}) orelse return error.MetalFailed;
        const t = try m.gpa.create(Target);
        t.* = .{ .texture = tex, .width = width, .height = height };
        return t;
    }

    pub fn destroyTarget(m: *Metal, t: *Target) void {
        if (m.target == t) m.target = null;
        t.history.deinit(m.gpa);
        objc.release(t.texture);
        m.gpa.destroy(t);
    }

    pub fn setTarget(m: *Metal, t: *Target) void {
        m.target = t;
    }

    fn syncAtlas(m: *Metal, atlas: *const Atlas) void {
        if (m.atlas_generation != atlas.generation) {
            const page = atlas.page();
            if (page.len == atlas_size * atlas_size) {
                const region = Region{ .origin = .{ .x = 0, .y = 0, .z = 0 }, .size = .{ .w = atlas_size, .h = atlas_size, .d = 1 } };
                objc.call(fn (Id, Sel, Region, usize, [*]const u8, usize) callconv(.c) void, m.atlas_texture, "replaceRegion:mipmapLevel:withBytes:bytesPerRow:", .{ region, 0, page.ptr, atlas_size });
            }
            m.atlas_generation = atlas.generation;
        }
        if (m.image_generation != atlas.images.generation) {
            const images = atlas.imagePage();
            if (images.len == atlas_size * atlas_size * 4) {
                const region = Region{ .origin = .{ .x = 0, .y = 0, .z = 0 }, .size = .{ .w = atlas_size, .h = atlas_size, .d = 1 } };
                objc.call(fn (Id, Sel, Region, usize, [*]const u8, usize) callconv(.c) void, m.image_texture, "replaceRegion:mipmapLevel:withBytes:bytesPerRow:", .{ region, 0, images.ptr, atlas_size * 4 });
            }
            m.image_generation = atlas.images.generation;
        }
    }

    fn extTexture(m: *const Metal, id: u32) ?Id {
        for (m.exts.items) |e| if (e.id == id) return e.texture;
        return null;
    }

    /// Makes the textures of the external images of `atlas` follow its
    /// images: a new image or a new size gets a new texture with all of its
    /// pixels, a change uploads only the part that changed, and the texture
    /// of an image that the atlas no longer has goes away. Call it before
    /// each draw, after the patches of the frame.
    pub fn syncExternals(m: *Metal, atlas: *Atlas) void {
        const ext = &atlas.ext;
        var k: usize = 0;
        while (k < m.exts.items.len) {
            const e = m.exts.items[k];
            const keep = for (ext.images.items) |im| {
                if (im.id == e.id and im.w == e.w and im.h == e.h and (im.tex != null) == (e.serial != 0)) break true;
            } else false;
            if (keep) {
                k += 1;
            } else {
                objc.release(e.texture);
                _ = m.exts.swapRemove(k);
            }
        }
        for (ext.images.items, 0..) |im, i| {
            if (im.tex) |tex| {
                if (ext.takeDirty(i) != null) m.showShared(im.id, tex) catch tex.refused.store(true, .release);
                continue;
            }
            const have = m.extTexture(im.id) != null;
            if (!have) {
                const desc = objc.call(fn (objc.Class, Sel, usize, usize, usize, bool) callconv(.c) Id, objc.class("MTLTextureDescriptor").?, "texture2DDescriptorWithPixelFormat:width:height:mipmapped:", .{ pixel_rgba8, im.w, im.h, false });
                callVoid(desc, "setUsage:", .{@as(usize, usage_shader_read)});
                const tex = objc.call(fn (Id, Sel, Id) callconv(.c) ?Id, m.device, "newTextureWithDescriptor:", .{desc}) orelse continue;
                m.exts.append(m.gpa, .{ .id = im.id, .w = im.w, .h = im.h, .texture = tex }) catch {
                    objc.release(tex);
                    continue;
                };
                _ = ext.takeDirty(i);
                uploadPart(tex, im, .{ 0, 0, im.w, im.h });
            } else if (ext.takeDirty(i)) |d| {
                uploadPart(m.extTexture(im.id).?, im, d);
            }
        }
    }

    /// Makes the `MTLTexture` of TEX the texture of image `id`, with no
    /// copy. The last draw has ended, so the GPU reads no old one.
    fn showShared(m: *Metal, id: u32, tex: *const external.Texture) !void {
        const h: Id = switch (tex.handle) {
            .metal => |h| @ptrCast(@alignCast(h)),
            else => return error.OtherApi,
        };
        // A texture works only on its own device.
        if (call(Id, h, "device", .{}) != m.device) return error.OtherDevice;
        for (m.exts.items) |*e| if (e.id == id) {
            if (e.serial == tex.serial) return;
            _ = call(Id, h, "retain", .{});
            objc.release(e.texture);
            e.texture = h;
            e.serial = tex.serial;
            return;
        };
        try m.exts.append(m.gpa, .{ .id = id, .w = tex.w, .h = tex.h, .texture = h, .serial = tex.serial });
        _ = call(Id, h, "retain", .{});
    }

    /// Copies the part D (x0, y0, x1, y1) of an external image to its texture.
    fn uploadPart(tex: Id, im: external.Image, d: [4]u32) void {
        const region = Region{ .origin = .{ .x = d[0], .y = d[1], .z = 0 }, .size = .{ .w = d[2] - d[0], .h = d[3] - d[1], .d = 1 } };
        const row = @as(usize, im.w) * 4;
        const at = @as(usize, d[1]) * row + @as(usize, d[0]) * 4;
        objc.call(fn (Id, Sel, Region, usize, [*]const u8, usize) callconv(.c) void, tex, "replaceRegion:mipmapLevel:withBytes:bytesPerRow:", .{ region, 0, im.pixels[at..].ptr, row });
    }

    /// A shared buffer of at least `need` bytes in `slot`, grown by a factor of two.
    fn ensureBuffer(m: *Metal, slot: *?Id, size: *usize, need: usize) !Id {
        if (slot.* == null or size.* < need) {
            var n: usize = @max(size.*, 64 * 1024);
            while (n < need) n *= 2;
            if (slot.*) |b| objc.release(b);
            slot.* = objc.call(fn (Id, Sel, usize, usize) callconv(.c) ?Id, m.device, "newBufferWithLength:options:", .{ n, resource_shared }) orelse return error.OutOfMemory;
            size.* = n;
        }
        return slot.*.?;
    }

    /// Draws a scene to the current target.
    pub fn draw(m: *Metal, scene: *const Scene, atlas: *const Atlas) !void {
        const t = m.target orelse return error.NoTarget;
        const pool = objc.Pool.push();
        defer pool.pop();
        try m.encode(t.texture, t.width, t.height, &m.rgba, null, scene, atlas, &t.history);
    }

    /// Draws a scene into the next drawable of a `CAMetalLayer` of the
    /// device of `m`, with the BGRA8 pixel format, and presents it. The
    /// drawable size of the layer becomes the size of the scene.
    pub fn drawLayer(m: *Metal, layer: Id, scene: *const Scene, atlas: *const Atlas) !void {
        const pool = objc.Pool.push();
        defer pool.pop();
        if (scene.width == 0 or scene.height == 0) return;
        const want = CGSize{ .w = @floatFromInt(scene.width), .h = @floatFromInt(scene.height) };
        const have = objc.call(fn (Id, Sel) callconv(.c) CGSize, layer, "drawableSize", .{});
        if (have.w != want.w or have.h != want.h) objc.call(fn (Id, Sel, CGSize) callconv(.c) void, layer, "setDrawableSize:", .{want});
        // During a live resize of a window the layer presents in the Core
        // Animation transaction of the new size (`presentsWithTransaction`).
        m.with_txn = objc.call(fn (Id, Sel) callconv(.c) bool, layer, "presentsWithTransaction", .{});
        // Null when no drawable is free within one second.
        const drawable = call(?Id, layer, "nextDrawable", .{}) orelse return error.NoDrawable;
        const tex = call(Id, drawable, "texture", .{});
        // A drawable does not keep its pixels from a frame to the next: it draws all.
        try m.encode(tex, scene.width, scene.height, &m.bgra, drawable, scene, atlas, null);
    }

    /// Draws a scene into TEXTURE with the pipelines P. With HISTORY (an
    /// offscreen target), a scene that differs from what the texture holds
    /// in a few places keeps the texture and draws only the damage: each
    /// box of it gets the clear color and every quad over it, with a
    /// scissor, so it has the bytes of a full draw.
    fn encode(m: *Metal, texture: Id, width: u32, height: u32, p: *const Pipes, drawable: ?Id, scene_in: *const Scene, atlas: *const Atlas, history: ?*renderer_mod.History) !void {
        // The shader reads no node table yet: apply the nodes on the CPU.
        // A mesh keeps its node (`meshgpu.Meshes.place`).
        const flat = try scene_in.flattenedForMeshes(m.gpa, &m.flat);
        const scene = &flat;
        // The history compares the quads with their nodes applied.
        var past_quads: Scene.Flat = .{};
        defer past_quads.deinit(m.gpa);
        const past = if (history != null) try scene_in.flattened(m.gpa, &past_quads) else flat;
        // A change of an external image changes the key too, so the next
        // draw draws all: the history of damage knows no texture of its own.
        const key = renderer_mod.History.atlasKey(atlas.epoch(), atlas.images.generation ^ (atlas.ext.generation *% 0x9E3779B1));
        var dmg: renderer_mod.Damage = .{};
        const whole = if (history) |h|
            !m.shortcuts or h.damage(&past, key, &dmg) or renderer_mod.History.mostly(&dmg, width, height)
        else
            true;
        if (history) |h| h.forget();
        m.damage = if (history != null and !whole) dmg else null;
        if (!whole and dmg.n == 0) {
            try history.?.remember(m.gpa, &past, key);
            return;
        }
        const fast = p.solid != null and (whole or p.clear != null);
        // Without the clear pipeline a damage cannot clear its boxes: draw all.
        const all = whole or !fast;
        try m.batch.build(scene, .{ .shortcuts = m.shortcuts, .damage = if (all) null else &dmg, .split = fast });
        const kept = m.batch.kept.items;
        const n = kept.len;
        // The vertices of the mesh quads that the batch kept, and where each one is.
        while (true) {
            const room: []meshgpu.Still.Vert = if (m.still_buf) |b| @as([*]meshgpu.Still.Vert, @ptrCast(@alignCast(call(*anyopaque, b, "contents", .{}))))[0 .. m.still_size / @sizeOf(meshgpu.Still.Vert)] else &.{};
            m.meshes.build(m.gpa, scene, kept, room) catch |e| switch (e) {
                error.OutOfMemory => return error.OutOfMemory,
                error.Full => {
                    if (m.meshes.grow(m.still_size)) |size| _ = m.ensureBuffer(&m.still_buf, &m.still_size, size) catch {
                        m.still_buf = null;
                        m.still_size = 0;
                        m.meshes.off = true;
                    };
                    continue;
                },
            };
            break;
        }
        m.meshes.place(scene, kept);
        // After the quads, one quad for each box of the damage: its clear.
        var boxes: [renderer_mod.Damage.capacity]renderer_mod.Rect = undefined;
        var nb: usize = 0;
        if (!all) for (dmg.items()) |r| {
            const x0 = @max(r[0], 0);
            const y0 = @max(r[1], 0);
            const x1 = @min(r[2], @as(i32, @intCast(width)));
            const y1 = @min(r[3], @as(i32, @intCast(height)));
            if (x1 <= x0 or y1 <= y0) continue;
            boxes[nb] = .{ x0, y0, x1, y1 };
            nb += 1;
        };
        const total = n + nb;
        const need = @max(total * @sizeOf(Quad), @sizeOf(Quad));
        const buf = try m.ensureBuffer(&m.instances, &m.instances_size, need);
        const dst: [*]Quad = @ptrCast(@alignCast(call(*anyopaque, buf, "contents", .{})));
        if (n > 0) @memcpy(dst[0..n], kept);
        for (boxes[0..nb], 0..) |r, i| {
            const fr: [4]f32 = .{ @floatFromInt(r[0]), @floatFromInt(r[1]), @floatFromInt(r[2] - r[0]), @floatFromInt(r[3] - r[1]) };
            var cq = std.mem.zeroes(Quad);
            cq.rect = fr;
            cq.clip = fr;
            cq.fill = scene.clear;
            cq.fill2 = scene.clear;
            cq.params = .{ 0, 0, 0, 1 };
            dst[n + i] = cq;
        }
        m.syncAtlas(atlas);

        const mesh_need = m.meshes.verts.items.len * @sizeOf(meshgpu.Vert);
        const mesh_buf: ?Id = if (mesh_need == 0) null else blk: {
            const b = try m.ensureBuffer(&m.mesh_buf, &m.mesh_buf_size, mesh_need);
            const mdst: [*]u8 = @ptrCast(call(*anyopaque, b, "contents", .{}));
            @memcpy(mdst[0..mesh_need], std.mem.sliceAsBytes(m.meshes.verts.items));
            break :blk b;
        };

        const pass = objc.call(fn (objc.Class, Sel) callconv(.c) Id, objc.class("MTLRenderPassDescriptor").?, "renderPassDescriptor", .{});
        const atts = call(Id, pass, "colorAttachments", .{});
        const att = objc.call(fn (Id, Sel, usize) callconv(.c) Id, atts, "objectAtIndexedSubscript:", .{0});
        callVoid(att, "setTexture:", .{texture});
        callVoid(att, "setLoadAction:", .{@as(usize, if (all) load_clear else load_load)});
        callVoid(att, "setStoreAction:", .{@as(usize, store_store)});
        const cc = scene.clear;
        objc.call(fn (Id, Sel, ClearColor) callconv(.c) void, att, "setClearColor:", .{ClearColor{ .r = cc[0], .g = cc[1], .b = cc[2], .a = cc[3] }});

        const cmd = call(Id, m.queue, "commandBuffer", .{});
        const enc = call(Id, cmd, "renderCommandEncoderWithDescriptor:", .{pass});
        if (total > 0) {
            objc.call(fn (Id, Sel, Id, usize, usize) callconv(.c) void, enc, "setVertexBuffer:offset:atIndex:", .{ buf, 0, 0 });
            objc.call(fn (Id, Sel, Id, usize, usize) callconv(.c) void, enc, "setFragmentBuffer:offset:atIndex:", .{ buf, 0, 0 });
            const size = [2]f32{ @floatFromInt(width), @floatFromInt(height) };
            objc.call(fn (Id, Sel, *const anyopaque, usize, usize) callconv(.c) void, enc, "setVertexBytes:length:atIndex:", .{ &size, @sizeOf([2]f32), 1 });
            objc.call(fn (Id, Sel, Id, usize) callconv(.c) void, enc, "setFragmentTexture:atIndex:", .{ m.atlas_texture, 0 });
            objc.call(fn (Id, Sel, Id, usize) callconv(.c) void, enc, "setFragmentTexture:atIndex:", .{ m.image_texture, 1 });
            if (mesh_buf) |b| objc.call(fn (Id, Sel, Id, usize, usize) callconv(.c) void, enc, "setVertexBuffer:offset:atIndex:", .{ b, 0, 2 });
            if (m.still_buf) |b| objc.call(fn (Id, Sel, Id, usize, usize) callconv(.c) void, enc, "setVertexBuffer:offset:atIndex:", .{ b, 0, 3 });
            if (all) {
                m.encodeRuns(enc, p, kept, fast);
            } else for (boxes[0..nb], 0..) |r, i| {
                objc.call(fn (Id, Sel, ScissorRect) callconv(.c) void, enc, "setScissorRect:", .{ScissorRect{ .x = @intCast(r[0]), .y = @intCast(r[1]), .width = @intCast(r[2] - r[0]), .height = @intCast(r[3] - r[1]) }});
                callVoid(enc, "setRenderPipelineState:", .{p.clear.?});
                objc.call(fn (Id, Sel, usize, usize, usize, usize, usize) callconv(.c) void, enc, "drawPrimitives:vertexStart:vertexCount:instanceCount:baseInstance:", .{ primitive_triangle_strip, 0, 4, 1, n + i });
                m.encodeRuns(enc, p, kept, fast);
            }
        }
        callVoid(enc, "endEncoding", .{});
        if (drawable) |d| {
            if (m.with_txn) {
                // A layer that presents with the transaction: the frame is
                // done on the GPU first, then the drawable goes into the
                // transaction of the thread, with the new size of the window.
                try commitAndWait(cmd);
                callVoid(d, "present", .{});
            } else {
                callVoid(cmd, "presentDrawable:", .{d});
                try commitAndWait(cmd);
            }
        } else try commitAndWait(cmd);
        if (history) |h| try h.remember(m.gpa, &past, key);
    }

    /// One draw for each run of QUADS of one pipeline: a hole erases with
    /// its own blend, a mesh is triangles of its own vertices, and with
    /// FAST the cheap pipelines draw the quads of `Batch.pipelineOf`.
    fn encodeRuns(m: *const Metal, enc: Id, p: *const Pipes, quads: []const Quad, fast: bool) void {
        var start: usize = 0;
        var run: usize = 0;
        while (start < quads.len) {
            if (quads[start].kind == @backingInt(Kind.ext)) {
                // An external image: one draw with its texture in place of the
                // image page. An image with no texture draws nothing.
                if (m.extTexture(quads[start].mesh[0])) |tex| {
                    callVoid(enc, "setRenderPipelineState:", .{p.main});
                    objc.call(fn (Id, Sel, Id, usize) callconv(.c) void, enc, "setFragmentTexture:atIndex:", .{ tex, 1 });
                    objc.call(fn (Id, Sel, usize, usize, usize, usize, usize) callconv(.c) void, enc, "drawPrimitives:vertexStart:vertexCount:instanceCount:baseInstance:", .{ primitive_triangle_strip, 0, 4, 1, start });
                    objc.call(fn (Id, Sel, Id, usize) callconv(.c) void, enc, "setFragmentTexture:atIndex:", .{ m.image_texture, 1 });
                }
                start += 1;
                continue;
            }
            const pipe = pipeOf(p, &quads[start], fast);
            var end = start + 1;
            while (end < quads.len and quads[end].kind != @backingInt(Kind.ext) and pipeOf(p, &quads[end], fast) == pipe) end += 1;
            callVoid(enc, "setRenderPipelineState:", .{pipe});
            if (pipe == p.mesh) {
                const runs = m.meshes.runs.items;
                var still = false;
                while (run < runs.len and runs[run].quad < end) {
                    const r = runs[run];
                    if (r.still != still) {
                        still = r.still;
                        callVoid(enc, "setRenderPipelineState:", .{if (still) p.still else p.mesh});
                    }
                    if (still) {
                        // One instance: its quad has the color, the clip, and the move.
                        run += 1;
                        if (r.count > 0) objc.call(fn (Id, Sel, usize, usize, usize, usize, usize) callconv(.c) void, enc, "drawPrimitives:vertexStart:vertexCount:instanceCount:baseInstance:", .{ primitive_triangle, r.first, r.count, 1, r.quad });
                        continue;
                    }
                    // The vertices of the others follow each other.
                    const first = r.first;
                    var count: usize = 0;
                    while (run < runs.len and runs[run].quad < end and !runs[run].still) : (run += 1) count += runs[run].count;
                    if (count > 0) objc.call(fn (Id, Sel, usize, usize, usize) callconv(.c) void, enc, "drawPrimitives:vertexStart:vertexCount:", .{ primitive_triangle, first, count });
                }
            } else objc.call(fn (Id, Sel, usize, usize, usize, usize, usize) callconv(.c) void, enc, "drawPrimitives:vertexStart:vertexCount:instanceCount:baseInstance:", .{ primitive_triangle_strip, 0, 4, end - start, start });
            start = end;
        }
    }

    fn pipeOf(p: *const Pipes, q: *const Quad, fast: bool) Id {
        if (q.kind == @backingInt(Kind.hole)) return p.hole;
        if (q.kind == @backingInt(Kind.mesh)) return p.mesh;
        return if (fast) p.of(batch_mod.Batch.pipelineOf(q)) else p.main;
    }

    /// Copies the pixels of an offscreen target to an image of the same size.
    pub fn readPixels(m: *Metal, t: *Target, out: *Image) !void {
        const pool = objc.Pool.push();
        defer pool.pop();
        const row: usize = @as(usize, t.width) * 4;
        const bytes = row * t.height;
        const buf = try m.ensureBuffer(&m.readback, &m.readback_size, bytes);
        const cmd = call(Id, m.queue, "commandBuffer", .{});
        const blit = call(Id, cmd, "blitCommandEncoder", .{});
        objc.call(fn (Id, Sel, Id, usize, usize, Origin, Size, Id, usize, usize, usize) callconv(.c) void, blit, "copyFromTexture:sourceSlice:sourceLevel:sourceOrigin:sourceSize:toBuffer:destinationOffset:destinationBytesPerRow:destinationBytesPerImage:", .{
            t.texture, 0, 0, Origin{ .x = 0, .y = 0, .z = 0 }, Size{ .w = t.width, .h = t.height, .d = 1 }, buf, 0, row, bytes,
        });
        callVoid(blit, "endEncoding", .{});
        try commitAndWait(cmd);
        const src: [*]const u8 = @ptrCast(call(*anyopaque, buf, "contents", .{}));
        @memcpy(out.pixels[0..bytes], src[0..bytes]);
        out.width = t.width;
        out.height = t.height;
    }

    // ---- The Renderer interface ----

    fn rDeinit(ptr: *anyopaque) void {
        const m: *Metal = @ptrCast(@alignCast(ptr));
        m.deinit();
    }

    fn rDraw(ptr: *anyopaque, scene: *const Scene, atlas: *const Atlas) anyerror!void {
        const m: *Metal = @ptrCast(@alignCast(ptr));
        return m.draw(scene, atlas);
    }

    const vtable: renderer_mod.Renderer.VTable = .{ .deinit = rDeinit, .draw = rDraw };

    pub fn renderer(m: *Metal) renderer_mod.Renderer {
        return .{ .ptr = m, .vtable = &vtable };
    }
};

/// The blend of a pipeline: premultiplied "source over", "destination
/// out" for a hole, or none.
const Blend = enum { over, hole, copy };

fn makePipeline(device: Id, vfn: Id, ffn: Id, format: usize, blend: Blend) !Id {
    const desc = objc.new(objc.class("MTLRenderPipelineDescriptor").?);
    defer objc.release(desc);
    callVoid(desc, "setVertexFunction:", .{vfn});
    callVoid(desc, "setFragmentFunction:", .{ffn});
    const attachments = call(Id, desc, "colorAttachments", .{});
    const color = objc.call(fn (Id, Sel, usize) callconv(.c) Id, attachments, "objectAtIndexedSubscript:", .{0});
    callVoid(color, "setPixelFormat:", .{format});
    callVoid(color, "setBlendingEnabled:", .{blend != .copy});
    // Premultiplied "source over", as in the Vulkan renderer.
    // A hole: "destination out", the source adds nothing.
    const src: usize = if (blend == .hole) blend_zero else blend_one;
    callVoid(color, "setSourceRGBBlendFactor:", .{src});
    callVoid(color, "setDestinationRGBBlendFactor:", .{@as(usize, blend_one_minus_src_alpha)});
    callVoid(color, "setSourceAlphaBlendFactor:", .{src});
    callVoid(color, "setDestinationAlphaBlendFactor:", .{@as(usize, blend_one_minus_src_alpha)});
    var err: ?Id = null;
    return objc.call(fn (Id, Sel, Id, *?Id) callconv(.c) ?Id, device, "newRenderPipelineStateWithDescriptor:error:", .{ desc, &err }) orelse {
        if (err) |e| logError("Metal pipeline", e);
        return error.MetalFailed;
    };
}

fn call(comptime Ret: type, target: Id, selector: [*:0]const u8, args: anytype) Ret {
    const Args = @TypeOf(args);
    const fields = @typeInfo(Args).@"struct".field_types;
    return switch (fields.len) {
        0 => objc.call(fn (Id, Sel) callconv(.c) Ret, target, selector, args),
        1 => objc.call(fn (Id, Sel, fields[0]) callconv(.c) Ret, target, selector, args),
        else => @compileError("call has at most one argument; use objc.call for more"),
    };
}

fn callVoid(target: Id, selector: [*:0]const u8, args: anytype) void {
    call(void, target, selector, args);
}

fn commitAndWait(cmd: Id) !void {
    callVoid(cmd, "commit", .{});
    callVoid(cmd, "waitUntilCompleted", .{});
    const status = call(usize, cmd, "status", .{});
    if (status != status_completed) {
        if (call(?Id, cmd, "error", .{})) |e| logError("Metal command buffer", e);
        return error.MetalFailed;
    }
}

fn logError(what: []const u8, err: Id) void {
    const desc = call(Id, err, "localizedDescription", .{});
    std.log.err("{s}: {s}", .{ what, objc.utf8(desc) });
}
