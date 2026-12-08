// SPDX-License-Identifier: BSD-2-Clause
// The vertex shader of the gradient boxes (src/render/vulkan.zig, `isGradient`):
// a box with square corners, no border, and a linear gradient, whose
// drawn area (its rectangle cut to its clip) has whole-pixel edges, so
// each pixel it covers has full coverage. The gradient line comes from
// the rectangle, which can be larger than the drawn area: an inside of a
// split box keeps the rectangle of the box. The positions are those of
// `quad.vert` with no padding.
#version 450

layout(location = 0) in vec4 a_rect;
layout(location = 1) in vec4 a_clip;
layout(location = 2) in vec4 a_fill;
layout(location = 3) in vec4 a_fill2;
layout(location = 4) in vec4 a_uv;
layout(location = 5) in vec4 a_params;
layout(location = 6) in uint a_shape; // the shape, and the node in the high 16 bits (quad.vert)

struct Node {
    vec4 t;
    vec4 clip;
};

layout(std430, set = 0, binding = 2) readonly buffer Nodes {
    Node nodes[];
};

layout(push_constant) uniform Push {
    vec2 target;
    uint rot;
} pc;

layout(location = 0) flat out vec4 f_rect;
layout(location = 1) flat out vec4 f_fill;
layout(location = 2) flat out vec4 f_fill2;
layout(location = 3) flat out vec4 f_uv;
layout(location = 4) flat out vec4 f_params;

void main() {
    uint a_node = a_shape >> 16u;
    vec4 rect_in = a_rect;
    vec4 clip_in = a_clip;
    if (a_node != 0u) {
        Node n = nodes[a_node];
        rect_in.xy += n.t.xy;
        vec2 c0 = max(clip_in.xy + n.t.xy, n.clip.xy);
        vec2 c1 = min(clip_in.xy + clip_in.zw + n.t.xy, n.clip.xy + n.clip.zw);
        clip_in = vec4(c0, max(c1 - c0, vec2(0.0)));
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
    f_rect = rect_in;
    f_fill = a_fill;
    f_fill2 = a_fill2;
    f_uv = a_uv;
    f_params = a_params;
}
