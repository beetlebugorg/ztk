// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// The fragment shader of the meshes of the drawing API (render/meshgpu.zig).
// A stroke has the coverage clamp(hw + 0.5 - |offset|, 0, 1), and the
// same of its end offset (the far side of a square cap); a fill has
// the coverage of its vertices: 1 inside, down to 0 at the outer side of
// the band of an edge. The color is premultiplied. A pixel outside the
// clip gets nothing.
//
// A mesh with a paint (`MeshPaint` of src/render/raster/raster.zig) reads
// its quad: a ramp of the image page (`rampT` and `rampColor`), or a tile
// of it (`tileColor`), times the fill color of the quad and its opacity.
#version 450
#extension GL_EXT_samplerless_texture_functions : require

layout(set = 0, binding = 1) uniform texture2D images;

struct Node {
    vec4 t;
    vec4 clip;
    // The map of a node (`scene.Node.m`, `Node.e`): a point p of the
    // quad, after the move, goes to (m.x p.x + m.z p.y, m.y p.x + m.w p.y)
    // + e.xy; e.z is 1 for a node with a map.
    vec4 m;
    vec4 e;
};

layout(std430, set = 0, binding = 2) readonly buffer Nodes {
    Node nodes[];
};

// render/raster/raster.zig, Quad: 160 bytes.
struct Quad {
    vec4 rect;
    vec4 clip;
    vec4 radii;
    vec4 border;
    vec4 fill;
    vec4 fill2;
    vec4 border_color;
    vec4 uv;
    vec4 params;
    uint kind;
    uint shape_node;
    uint mesh0;
    uint mesh1;
};

layout(std430, set = 0, binding = 3) readonly buffer Quads {
    Quad quads[];
};

layout(push_constant) uniform Push {
    vec2 target;
    uint rot;
} pc;

layout(location = 0) in vec2 f_off;
layout(location = 1) flat in float f_hw;
layout(location = 2) in float f_cov;
layout(location = 3) flat in vec4 f_color;
layout(location = 4) flat in vec4 f_clip;
layout(location = 5) in vec2 f_ext;
layout(location = 6) flat in uint f_quad;
layout(location = 7) flat in uint f_paint;

layout(location = 0) out vec4 out_color;

const float ramp_texels = 256.0;

// The t of a ramp mesh at p: `rampT` with the fields of `MeshPaint.ramp`.
float rampT(Quad q, vec2 p) {
    float x = q.radii.x * p.x + q.radii.z * p.y + q.border.x;
    float y = q.radii.y * p.x + q.radii.w * p.y + q.border.y;
    vec4 g = q.border_color;
    float raw;
    uint shape = uint(max(q.border.z, 0.0));
    if (shape == 0u) {
        float dx = g.z - g.x;
        float dy = g.w - g.y;
        float l2 = dx * dx + dy * dy;
        raw = l2 == 0.0 ? 0.0 : ((x - g.x) * dx + (y - g.y) * dy) / l2;
    } else if (shape == 1u) {
        if (!(g.z > 0.0)) {
            raw = 1.0;
        } else if (!(q.uv.w > 0.0)) {
            raw = sqrt((x - g.x) * (x - g.x) + (y - g.y) * (y - g.y)) / g.z;
        } else {
            float qx = x - q.params.x;
            float qy = y - q.params.y;
            float fx = q.params.x - g.x;
            float fy = q.params.y - g.y;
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
    uint spread = uint(max(q.border.w, 0.0));
    if (spread == 0u) return clamp(raw, 0.0, 1.0);
    if (spread == 1u) return raw - floor(raw);
    float m = mod(raw, 2.0);
    return m > 1.0 ? 2.0 - m : m;
}

vec4 rampColor(Quad q, float t) {
    float pos = t * (ramp_texels - 1.0);
    float i0 = floor(pos);
    float f = pos - i0;
    float i1 = min(i0 + 1.0, ramp_texels - 1.0);
    vec4 a = texelFetch(images, ivec2(int(q.uv.y + i0), int(q.uv.z)), 0);
    vec4 b = texelFetch(images, ivec2(int(q.uv.y + i1), int(q.uv.z)), 0);
    return a + (b - a) * f;
}

vec4 tileColor(Quad q, vec2 p) {
    vec4 t = q.border_color;
    if (!(t.z >= 1.0) || !(t.w >= 1.0)) return vec4(0.0);
    float u = q.radii.x * p.x + q.radii.z * p.y + q.border.x;
    float v = q.radii.y * p.x + q.radii.w * p.y + q.border.y;
    if (isnan(u) || isinf(u) || isnan(v) || isinf(v)) return vec4(0.0);
    float iu = mod(floor(u), t.z);
    float iv = mod(floor(v), t.w);
    return texelFetch(images, ivec2(int(t.x + iu), int(t.y + iv)), 0);
}

void main() {
    // The pixel in the coordinates of the scene, with the turn taken back.
    vec2 p = gl_FragCoord.xy;
    if (pc.rot == 1u) p = vec2(p.y, pc.target.y - p.x);
    else if (pc.rot == 2u) p = pc.target - p;
    else if (pc.rot == 3u) p = vec2(pc.target.x - p.y, p.x);
    if (p.x < f_clip.x || p.y < f_clip.y || p.x >= f_clip.x + f_clip.z || p.y >= f_clip.y + f_clip.w) discard;
    float cov = f_hw > 0.0
        ? min(clamp(f_hw + 0.5 - length(f_off), 0.0, 1.0), clamp(f_hw + 0.5 - length(f_ext), 0.0, 1.0))
        : clamp(f_cov, 0.0, 1.0);
    if (cov <= 0.0) discard;
    if (f_paint == 0u) {
        out_color = f_color * cov;
        return;
    }
    Quad q = quads[f_quad];
    // The paint is in the space of the quad before the move and the
    // scale of its node.
    uint node = q.shape_node >> 16u;
    vec2 at = node == 0u ? p : (p - nodes[node].t.xy) / nodes[node].t.z;
    vec4 c = f_paint == 1u ? rampColor(q, rampT(q, at)) : tileColor(q, at);
    c *= q.fill;
    float a = c.a * q.params.w;
    out_color = vec4(c.rgb * a, a) * cov;
}
