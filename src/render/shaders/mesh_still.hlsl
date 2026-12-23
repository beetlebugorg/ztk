// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// The vertex shader of the meshes that stay in their buffer from frame to
// frame (Still of render/meshgpu.zig), for the pixel shader of mesh.hlsl.
// A vertex at t0 has its position at the scale of its node and before the
// move of the node. The quad at t1 has the rest: the color, the clip, the
// half width, and the move in radii.xy (Meshes.place of meshgpu.zig).

struct Vert {
    float2 pos;
    float2 off;
    float2 ext;
    float cov;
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
    // The index of the first vertex of the draw, and its quad.
    uint base;
    uint quad;
};

StructuredBuffer<Vert> verts : register(t0);
StructuredBuffer<Quad> quads : register(t1);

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
    Quad q = quads[quad];
    float2 ndc = (v.pos + q.radii.xy) / target * 2.0 - 1.0;
    float a = q.fill.w * q.params.w;
    VOut o;
    o.pos = float4(ndc.x, -ndc.y, 0.0, 1.0);
    o.off = v.off;
    o.hw = q.params.z;
    o.cov = v.cov;
    o.color = float4(q.fill.rgb * a, a);
    o.clip = q.clip;
    o.ext = v.ext;
    o.quad = quad;
    o.paint = 0u;
    return o;
}
