// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// The mesh shaders of the Direct3D 12 renderer, a port of mesh.vert and
// mesh.frag: the triangles of the mesh quads of the drawing API
// (render/meshgpu.zig). The vertices are a structured buffer of
// meshgpu.Vert at t0, three for each triangle, and base + SV_VertexID
// picks one. A stroke has the coverage clamp(hw + 0.5 - |offset|, 0, 1),
// and the same of its end offset (the far side of a square cap); a fill
// has the coverage of its vertices: 1 inside, down to 0 at the outer side
// of the band of an edge. The color is premultiplied, for the blend ONE
// and INV_SRC_ALPHA. The pixel shader discards a pixel outside the clip. Clip space
// has y up, so the vertex shader flips y, as quad.hlsl does.
//
// A mesh with a paint (MeshPaint of render/raster/raster.zig) reads its
// quad in the quads at t1, which the draw of a mesh binds in place of the
// atlas, and the image page at t2: a ramp (rampT and rampColor) or a tile
// (tileColor), times the fill color of the quad and its opacity. The
// quads are flat, so the paint needs no move of a node.

struct Vert {
    float2 pos;
    float2 off;
    float2 ext;
    float hw;
    float cov;
    float4 color;
    float4 clip;
    uint quad;
    uint paint;
};

struct Quad {
    float4 rect;
    float4 clip;
    float4 radii;
    float4 border;
    float4 fill;
    float4 fill2;
    float4 border_color;
    float4 uv;
    float4 params;
    uint kind;
    uint shape;
    uint2 pad;
};

cbuffer Push : register(b0) {
    float2 target;
    // The index of the first vertex of the draw.
    uint base;
};

StructuredBuffer<Vert> verts : register(t0);
StructuredBuffer<Quad> quads : register(t1);
// The RGBA image page of the atlas: 4 bytes for each texel, R first.
ByteAddressBuffer images : register(t2);

static const uint page_size = 1024;
static const float ramp_texels = 256.0;

float4 imageAt(int2 t) {
    uint word = images.Load((uint(t.y) * page_size + uint(t.x)) * 4u);
    return float4(float(word & 0xffu), float((word >> 8u) & 0xffu), float((word >> 16u) & 0xffu), float(word >> 24u)) / 255.0;
}

float modf2(float x, float y) { return x - y * floor(x / y); }

float rampT(Quad q, float2 p) {
    float x = q.radii.x * p.x + q.radii.z * p.y + q.border.x;
    float y = q.radii.y * p.x + q.radii.w * p.y + q.border.y;
    float4 g = q.border_color;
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
        float ang = atan2(y - g.y, x - g.x) * (180.0 / 3.14159265358979) - g.z;
        raw = modf2(ang, 360.0) / 360.0;
    }
    if (isnan(raw) || isinf(raw)) return 0.0;
    uint spread = uint(max(q.border.w, 0.0));
    if (spread == 0u) return saturate(raw);
    if (spread == 1u) return raw - floor(raw);
    float m = modf2(raw, 2.0);
    return m > 1.0 ? 2.0 - m : m;
}

float4 rampColor(Quad q, float t) {
    float pos = t * (ramp_texels - 1.0);
    float i0 = floor(pos);
    float f = pos - i0;
    float i1 = min(i0 + 1.0, ramp_texels - 1.0);
    float4 a = imageAt(int2(int(q.uv.y + i0), int(q.uv.z)));
    float4 b = imageAt(int2(int(q.uv.y + i1), int(q.uv.z)));
    return a + (b - a) * f;
}

float4 tileColor(Quad q, float2 p) {
    float4 t = q.border_color;
    if (!(t.z >= 1.0) || !(t.w >= 1.0)) return float4(0.0, 0.0, 0.0, 0.0);
    float u = q.radii.x * p.x + q.radii.z * p.y + q.border.x;
    float v = q.radii.y * p.x + q.radii.w * p.y + q.border.y;
    if (isnan(u) || isinf(u) || isnan(v) || isinf(v)) return float4(0.0, 0.0, 0.0, 0.0);
    return imageAt(int2(int(t.x + modf2(floor(u), t.z)), int(t.y + modf2(floor(v), t.w))));
}

struct VOut {
    float4 pos : SV_Position;
    float2 off : OFF;
    nointerpolation float hw : HW;
    float cov : COV;
    nointerpolation float4 color : COLOR;
    nointerpolation float4 clip : CLIP;
    float2 ext : EXT;
    nointerpolation uint quad : QUAD;
    nointerpolation uint paint : PAINT;
};

VOut vs_main(uint vid : SV_VertexID) {
    Vert v = verts[base + vid];
    float2 ndc = v.pos / target * 2.0 - 1.0;
    VOut o;
    o.pos = float4(ndc.x, -ndc.y, 0.0, 1.0);
    o.off = v.off;
    o.hw = v.hw;
    o.cov = v.cov;
    o.color = v.color;
    o.clip = v.clip;
    o.ext = v.ext;
    o.quad = v.quad;
    o.paint = v.paint;
    return o;
}

float4 ps_main(VOut i) : SV_Target {
    float2 p = i.pos.xy;
    if (p.x < i.clip.x || p.y < i.clip.y || p.x >= i.clip.x + i.clip.z || p.y >= i.clip.y + i.clip.w) discard;
    float cov = i.hw > 0.0
        ? min(saturate(i.hw + 0.5 - length(i.off)), saturate(i.hw + 0.5 - length(i.ext)))
        : saturate(i.cov);
    if (cov <= 0.0) discard;
    if (i.paint == 0u) return i.color * cov;
    Quad q = quads[i.quad];
    float4 c = (i.paint == 1u ? rampColor(q, rampT(q, p)) : tileColor(q, p)) * q.fill;
    float a = c.a * q.params.w;
    return float4(c.rgb * a, a) * cov;
}
