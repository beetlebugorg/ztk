// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// The fragment shader of the ramp pipeline (ramp.vert). Each pixel has full
// coverage, so the color is that of `quad.frag` for a ramp with coverage 1:
// `rampT` and `rampColor` are the functions of quad.frag.
#version 450
#extension GL_EXT_samplerless_texture_functions : require

layout(location = 0) flat in vec4 f_fill;
layout(location = 1) flat in vec4 f_fill2;
layout(location = 2) flat in vec4 f_border_color;
layout(location = 3) flat in vec4 f_uv;
layout(location = 4) flat in vec4 f_params;

layout(set = 0, binding = 1) uniform texture2D images;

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

// The t of a ramp quad (kind 5) at p: `rampT` of src/render/raster/raster.zig.
float rampT(vec2 p) {
    float x = f_fill.x * p.x + f_fill.z * p.y + f_fill2.x;
    float y = f_fill.y * p.x + f_fill.w * p.y + f_fill2.y;
    vec4 g = f_border_color;
    float raw;
    uint shape = uint(max(f_fill2.z, 0.0));
    if (shape == 0u) {
        float dx = g.z - g.x;
        float dy = g.w - g.y;
        float l2 = dx * dx + dy * dy;
        raw = l2 == 0.0 ? 0.0 : ((x - g.x) * dx + (y - g.y) * dy) / l2;
    } else if (shape == 1u) {
        if (!(g.z > 0.0)) {
            raw = 1.0;
        } else if (!(f_params.z > 0.0)) {
            raw = sqrt((x - g.x) * (x - g.x) + (y - g.y) * (y - g.y)) / g.z;
        } else {
            float qx = x - f_params.x;
            float qy = y - f_params.y;
            float fx = f_params.x - g.x;
            float fy = f_params.y - g.y;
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
        float ang = atan(y - g.y, x - g.x) * (180.0 / 3.14159265358979) - g.z;
        raw = mod(ang, 360.0) / 360.0;
    }
    if (isnan(raw) || isinf(raw)) return 0.0;
    uint spread = uint(max(f_fill2.w, 0.0));
    if (spread == 0u) return clamp01(raw);
    if (spread == 1u) return raw - floor(raw);
    float m = mod(raw, 2.0);
    return m > 1.0 ? 2.0 - m : m;
}

// The color of the ramp row of the image page at t: `rampColor`.
vec4 rampColor(float t) {
    float w = max(f_uv.z, 1.0);
    float pos = t * (w - 1.0);
    float i0 = floor(pos);
    float f = pos - i0;
    float i1 = min(i0 + 1.0, w - 1.0);
    vec4 a = texelFetch(images, ivec2(int(f_uv.x + i0), int(f_uv.y)), 0);
    vec4 b = texelFetch(images, ivec2(int(f_uv.x + i1), int(f_uv.y)), 0);
    return a + (b - a) * f;
}

void main() {
    vec4 col = rampColor(rampT(scenePoint()));
    float a = col.a * 1.0 * f_params.w;
    out_color = vec4(col.rgb * a, a);
}
