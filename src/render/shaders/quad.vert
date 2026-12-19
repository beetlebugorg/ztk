// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// The vertex shader of the quad renderer. Each instance is one Quad of
// the scene. gl_VertexIndex 0 to 3 gives the corners of a triangle strip.
// A box grows by one pixel for the anti-aliasing, a shadow by its blur
// plus one pixel, and a glyph has its exact rectangle. The quad is cut to
// its clip rectangle, so the fragment shader has no clip test. A quad of a node other than 0 moves by the translation of
// the node, and the clip of the node cuts its clip. A node with a map (CSS transform) maps the
// four corners; the fragment shader takes each pixel back through the inverse map (f_inv,
// f_inv_e) and drops the pixels outside the clip of the node (f_node_clip), which cuts after
// the map.
#version 450

layout(location = 0) in vec4 a_rect;
layout(location = 1) in vec4 a_clip;
layout(location = 2) in vec4 a_radii;
layout(location = 3) in vec4 a_border;
layout(location = 4) in vec4 a_fill;
layout(location = 5) in vec4 a_fill2;
layout(location = 6) in vec4 a_border_color;
layout(location = 7) in vec4 a_uv;
layout(location = 8) in vec4 a_params;
layout(location = 9) in uint a_kind;
// The corner shape in the low 16 bits and the node in the high 16 (Quad.shape, Quad.node).
layout(location = 10) in uint a_shape;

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

layout(location = 0) flat out vec4 f_rect;
layout(location = 2) flat out vec4 f_radii;
layout(location = 3) flat out vec4 f_border;
layout(location = 4) flat out vec4 f_fill;
layout(location = 5) flat out vec4 f_fill2;
layout(location = 6) flat out vec4 f_border_color;
layout(location = 7) flat out vec4 f_uv;
layout(location = 8) flat out vec4 f_params;
layout(location = 9) flat out uint f_kind;
layout(location = 10) flat out uint f_shape;
layout(location = 11) flat out vec4 f_inv;
layout(location = 12) flat out vec4 f_inv_e;
layout(location = 13) flat out vec4 f_node_clip;

void main() {
    vec4 rect_in = a_rect;
    vec4 clip_in = a_clip;
    vec4 radii = a_radii;
    vec4 border = a_border;
    vec4 fill = a_fill;
    vec4 fill2 = a_fill2;
    vec4 uv = a_uv;
    vec4 params = a_params;
    uint node = a_shape >> 16u;
    vec4 map_m = vec4(1.0, 0.0, 0.0, 1.0);
    vec4 map_e = vec4(0.0);
    vec4 node_clip = vec4(0.0);
    if (node != 0u) {
        // The scale of the node (n.t.z, `Node.s`), then its move: the
        // sizes of each kind as `Scene.resolve` scales them.
        Node n = nodes[node];
        float k = n.t.z;
        rect_in = vec4(rect_in.xy * k + n.t.xy, rect_in.zw * k);
        // A scaled clip has its edges on whole pixels (`Scene.resolve`).
        if (k != 1.0) {
            vec2 e0 = floor(clip_in.xy * k + 0.5);
            clip_in = vec4(e0, floor((clip_in.xy + clip_in.zw) * k + 0.5) - e0);
        }
        radii *= k;
        if (a_kind == 0u || a_kind == 4u) border *= k;
        if (a_kind == 1u) {
            params.z *= k;
            if (a_params.x > 1.5) {
                uv = vec4(a_uv.xy * k + n.t.xy, a_uv.z * k, a_uv.w < 0.0 ? a_uv.w : a_uv.w * k);
            } else if (a_params.x > 0.5) {
                uv = vec4(a_uv.xy * k + n.t.xy, a_uv.zw * k);
                fill2 *= k;
            }
        }
        // The matrix of a ramp takes a device point to the paint: a point
        // of the quad first moves back, then scales back.
        if (a_kind == 6u) {
            vec2 t = n.t.xy;
            fill2.xy -= vec2(a_fill.x * t.x + a_fill.z * t.y, a_fill.y * t.x + a_fill.w * t.y) / k;
            fill = a_fill / k;
        }
        // The clip of a node with a map cuts after the map (fragment shader).
        vec4 nc = n.e.z > 0.5 ? vec4(-1e9, -1e9, 2e9, 2e9) : n.clip;
        vec2 c0 = max(clip_in.xy + n.t.xy, nc.xy);
        vec2 c1 = min(clip_in.xy + clip_in.zw + n.t.xy, nc.xy + nc.zw);
        clip_in = vec4(c0, max(c1 - c0, vec2(0.0)));
        if (n.e.z > 0.5) {
            map_m = n.m;
            map_e = n.e;
            node_clip = n.clip;
        }
    }

    float pad = 0.0;
    if (a_kind == 0u || a_kind == 6u) pad = 1.0;
    if (a_kind == 1u) pad = max(params.z, 1.0) + 1.0;
    vec2 lo = rect_in.xy - pad;
    vec2 hi = rect_in.xy + rect_in.zw + pad;
    lo = max(lo, clip_in.xy);
    hi = min(hi, clip_in.xy + clip_in.zw);
    hi = max(hi, lo);
    vec2 corner = vec2(float(gl_VertexIndex & 1), float(gl_VertexIndex >> 1));
    vec2 pos = mix(lo, hi, corner);
    if (map_e.z > 0.5) pos = vec2(map_m.x * pos.x + map_m.z * pos.y, map_m.y * pos.x + map_m.w * pos.y) + map_e.xy;
    vec2 ndc = pos / pc.target * 2.0 - 1.0;
    // A quarter turn clockwise for each step of rot (the transform of a
    // swapchain of Android); with 0 the position is as before.
    if (pc.rot == 1u) ndc = vec2(-ndc.y, ndc.x);
    else if (pc.rot == 2u) ndc = -ndc;
    else if (pc.rot == 3u) ndc = vec2(ndc.y, -ndc.x);
    gl_Position = vec4(ndc, 0.0, 1.0);
    f_rect = rect_in;
    f_radii = radii;
    f_border = border;
    f_fill = fill;
    f_fill2 = fill2;
    f_border_color = a_border_color;
    f_uv = uv;
    f_params = params;
    f_kind = a_kind;
    f_shape = a_shape;
    // The inverse map, for the fragment shader.
    float det = map_m.x * map_m.w - map_m.y * map_m.z;
    vec4 inv = abs(det) > 1e-6 ? vec4(map_m.w, -map_m.y, -map_m.z, map_m.x) / det : vec4(1.0, 0.0, 0.0, 1.0);
    f_inv = inv;
    f_inv_e = vec4(-(inv.x * map_e.x + inv.z * map_e.y), -(inv.y * map_e.x + inv.w * map_e.y), map_e.z, 0.0);
    f_node_clip = node_clip;
}
