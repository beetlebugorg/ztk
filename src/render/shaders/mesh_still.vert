// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// The vertex shader of the meshes that stay in their buffer from frame to
// frame (`Still` of render/meshgpu.zig). A vertex has its position at the
// scale of its node and before the move of the node. The color, the clip,
// and the half width come from the quad, which is the instance, and the
// move from the node table. The outputs are those of mesh.vert.
#version 450

layout(location = 0) in vec2 a_pos;
layout(location = 1) in vec2 a_off;
layout(location = 2) in vec2 a_ext;
layout(location = 3) in float a_cov;
layout(location = 4) in vec4 a_clip;
layout(location = 5) in vec4 a_fill;
layout(location = 6) in vec4 a_params;
// The paint in the low 16 bits and the node in the high 16 (Quad.shape, Quad.node).
layout(location = 7) in uint a_shape;

struct Node {
    vec4 t;
    vec4 clip;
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

layout(location = 0) out vec2 f_off;
layout(location = 1) flat out float f_hw;
layout(location = 2) out float f_cov;
layout(location = 3) flat out vec4 f_color;
layout(location = 4) flat out vec4 f_clip;
layout(location = 5) out vec2 f_ext;
layout(location = 6) flat out uint f_quad;
layout(location = 7) flat out uint f_paint;

void main() {
    Node n = nodes[a_shape >> 16u];
    float k = n.t.z;
    // The clip as `Scene.resolve` gives it: a scaled one has its edges on
    // whole pixels, and the clip of the node cuts it.
    vec4 clip = a_clip;
    if (k != 1.0) {
        vec2 e0 = floor(clip.xy * k + 0.5);
        clip = vec4(e0, floor((clip.xy + clip.zw) * k + 0.5) - e0);
    }
    vec2 c0 = max(clip.xy + n.t.xy, n.clip.xy);
    vec2 c1 = min(clip.xy + clip.zw + n.t.xy, n.clip.xy + n.clip.zw);
    vec2 ndc = (a_pos + n.t.xy) / pc.target * 2.0 - 1.0;
    if (pc.rot == 1u) ndc = vec2(-ndc.y, ndc.x);
    else if (pc.rot == 2u) ndc = -ndc;
    else if (pc.rot == 3u) ndc = vec2(ndc.y, -ndc.x);
    gl_Position = vec4(ndc, 0.0, 1.0);
    float a = a_fill.w * a_params.w;
    f_off = a_off;
    f_hw = a_params.z * k;
    f_cov = a_cov;
    f_color = vec4(a_fill.rgb * a, a);
    f_clip = vec4(c0, max(c1 - c0, vec2(0.0)));
    f_ext = a_ext;
    f_quad = uint(gl_InstanceIndex);
    f_paint = a_shape & 0xffffu;
}
