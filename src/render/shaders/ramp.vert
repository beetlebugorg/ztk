// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// The vertex shader of the ramp pipeline (src/render/vulkan.zig, `isRampFast`):
// a ramp quad with square corners whose drawn area (its rectangle cut to
// its clip) has whole-pixel edges, so each pixel it covers has full
// coverage. The positions are those of `quad.vert` with no padding, and a
// node moves the matrix of the ramp back as `quad.vert` does.
#version 450

layout(location = 0) in vec4 a_rect;
layout(location = 1) in vec4 a_clip;
layout(location = 2) in vec4 a_fill;
layout(location = 3) in vec4 a_fill2;
layout(location = 4) in vec4 a_border_color;
layout(location = 5) in vec4 a_uv;
layout(location = 6) in vec4 a_params;
layout(location = 7) in uint a_shape; // the shape, and the node in the high 16 bits (quad.vert)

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

layout(push_constant) uniform Push {
    vec2 target;
    uint rot;
} pc;

layout(location = 0) flat out vec4 f_fill;
layout(location = 1) flat out vec4 f_fill2;
layout(location = 2) flat out vec4 f_border_color;
layout(location = 3) flat out vec4 f_uv;
layout(location = 4) flat out vec4 f_params;

void main() {
    uint a_node = a_shape >> 16u;
    vec4 rect_in = a_rect;
    vec4 clip_in = a_clip;
    f_fill2 = a_fill2;
    f_fill = a_fill;
    if (a_node != 0u) {
        Node n = nodes[a_node];
        // The scale of the node (n.t.z, `Node.s`), then its move.
        float k = n.t.z;
        rect_in = vec4(rect_in.xy * k + n.t.xy, rect_in.zw * k);
        // A scaled clip has its edges on whole pixels (`Scene.resolve`).
        if (k != 1.0) {
            vec2 e0 = floor(clip_in.xy * k + 0.5);
            clip_in = vec4(e0, floor((clip_in.xy + clip_in.zw) * k + 0.5) - e0);
        }
        vec2 c0 = max(clip_in.xy + n.t.xy, n.clip.xy);
        vec2 c1 = min(clip_in.xy + clip_in.zw + n.t.xy, n.clip.xy + n.clip.zw);
        clip_in = vec4(c0, max(c1 - c0, vec2(0.0)));
        vec2 t = n.t.xy;
        f_fill2.xy -= vec2(a_fill.x * t.x + a_fill.z * t.y, a_fill.y * t.x + a_fill.w * t.y) / k;
        f_fill = a_fill / k;
    }
    vec2 lo = max(rect_in.xy, clip_in.xy);
    vec2 hi = min(rect_in.xy + rect_in.zw, clip_in.xy + clip_in.zw);
    hi = max(hi, lo);
    vec2 corner = vec2(float(gl_VertexIndex & 1), float(gl_VertexIndex >> 1));
    vec2 pos = mix(lo, hi, corner);
    vec2 ndc = pos / pc.target * 2.0 - 1.0;
    if (pc.rot == 1u) ndc = vec2(-ndc.y, ndc.x);
    else if (pc.rot == 2u) ndc = -ndc;
    else if (pc.rot == 3u) ndc = vec2(ndc.y, -ndc.x);
    gl_Position = vec4(ndc, 0.0, 1.0);
    f_border_color = a_border_color;
    f_uv = a_uv;
    f_params = a_params;
}
