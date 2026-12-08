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

struct Vert {
    float2 pos;
    float2 off;
    float2 ext;
    float hw;
    float cov;
    float4 color;
    float4 clip;
};

cbuffer Push : register(b0) {
    float2 target;
    // The index of the first vertex of the draw.
    uint base;
};

StructuredBuffer<Vert> verts : register(t0);

struct VOut {
    float4 pos : SV_Position;
    float2 off : OFF;
    nointerpolation float hw : HW;
    float cov : COV;
    nointerpolation float4 color : COLOR;
    nointerpolation float4 clip : CLIP;
    float2 ext : EXT;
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
    return o;
}

float4 ps_main(VOut i) : SV_Target {
    float2 p = i.pos.xy;
    if (p.x < i.clip.x || p.y < i.clip.y || p.x >= i.clip.x + i.clip.z || p.y >= i.clip.y + i.clip.w) discard;
    float cov = i.hw > 0.0
        ? min(saturate(i.hw + 0.5 - length(i.off)), saturate(i.hw + 0.5 - length(i.ext)))
        : saturate(i.cov);
    if (cov <= 0.0) discard;
    return i.color * cov;
}
