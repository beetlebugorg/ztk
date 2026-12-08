// SPDX-License-Identifier: BSD-2-Clause
// The fragment shader of the meshes of the drawing API (render/meshgpu.zig).
// A stroke has the coverage clamp(hw + 0.5 - |offset|, 0, 1), and the
// same of its end offset (the far side of a square cap); a fill has
// the coverage of its vertices: 1 inside, down to 0 at the outer side of
// the band of an edge. The color is premultiplied. A pixel outside the
// clip gets nothing.
#version 450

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

layout(location = 0) out vec4 out_color;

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
    out_color = f_color * cov;
}
