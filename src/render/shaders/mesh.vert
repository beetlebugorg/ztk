// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// The vertex shader of the meshes of the drawing API (render/meshgpu.zig):
// a position in device pixels to clip space, with the turn of the target
// as in quad.vert. The rest goes to the fragment shader.
#version 450

layout(location = 0) in vec2 a_pos;
layout(location = 1) in vec2 a_off;
layout(location = 2) in float a_hw;
layout(location = 3) in float a_cov;
layout(location = 4) in vec4 a_color;
layout(location = 5) in vec4 a_clip;
layout(location = 6) in vec2 a_ext;
layout(location = 7) in uint a_quad;
layout(location = 8) in uint a_paint;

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
    vec2 ndc = a_pos / pc.target * 2.0 - 1.0;
    if (pc.rot == 1u) ndc = vec2(-ndc.y, ndc.x);
    else if (pc.rot == 2u) ndc = -ndc;
    else if (pc.rot == 3u) ndc = vec2(ndc.y, -ndc.x);
    gl_Position = vec4(ndc, 0.0, 1.0);
    f_off = a_off;
    f_hw = a_hw;
    f_cov = a_cov;
    f_color = a_color;
    f_clip = a_clip;
    f_ext = a_ext;
    f_quad = a_quad;
    f_paint = a_paint;
}
