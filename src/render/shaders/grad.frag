// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// The fragment shader of the gradient boxes (grad.vert). Each pixel has
// full coverage of the fill and none of a border, so the color is that of
// `quad.frag` for a box with c = (1, 0). `scenePoint`, `gradientT`, and
// `boxColor` are the functions of quad.frag, and the output is its
// expression with the border alpha 0, written the same way so that the
// bytes are the same.
#version 450

layout(location = 0) flat in vec4 f_rect;
layout(location = 1) flat in vec4 f_fill;
layout(location = 2) flat in vec4 f_fill2;
layout(location = 3) flat in vec4 f_uv;
layout(location = 4) flat in vec4 f_params;

layout(location = 0) out vec4 out_color;

layout(push_constant) uniform Push {
    vec2 target;
    uint rot;
} pc;

vec2 scenePoint() {
    vec2 f = gl_FragCoord.xy;
    if (pc.rot == 1u) return vec2(f.y, pc.target.y - f.x);
    if (pc.rot == 2u) return pc.target - f;
    if (pc.rot == 3u) return vec2(pc.target.x - f.y, f.x);
    return f;
}

float clamp01(float x) {
    return clamp(x, 0.0, 1.0);
}

float gradientT(vec2 p) {
    float dx = f_params.x;
    float dy = f_params.y;
    float len = abs(f_rect.z * dx) + abs(f_rect.w * dy);
    if (len <= 0.0) return 0.0;
    float cx = f_rect.x + f_rect.z * 0.5;
    float cy = f_rect.y + f_rect.w * 0.5;
    return clamp01(((p.x - cx) * dx + (p.y - cy) * dy) / len + 0.5);
}

vec4 boxColor(vec2 p) {
    float t = gradientT(p);
    if (!(f_uv.w > 0.0)) return mix(f_fill, f_fill2, t);
    if (t < f_uv.x || t > f_uv.y || (t == f_uv.y && !(f_uv.z > 0.0))) return vec4(0.0);
    return mix(f_fill, f_fill2, f_uv.y > f_uv.x ? (t - f_uv.x) / (f_uv.y - f_uv.x) : 0.0);
}

void main() {
    vec2 p = scenePoint();
    float opacity = f_params.w;
    vec4 col = boxColor(p);
    float fa = col.a * 1.0 * opacity;
    out_color = vec4(col.rgb * fa * (1.0 - 0.0), 1.0 - (1.0 - fa) * (1.0 - 0.0));
}
