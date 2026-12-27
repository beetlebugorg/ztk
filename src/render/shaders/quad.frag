// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// The fragment shader of the quad renderer. It has the formulas of
// src/render/renderer.zig, one function for each function there:
// roundedDistance, boxCoverage, shadowCoverage, and gradientT. The pixel
// center is gl_FragCoord.xy (scenePoint), which has the 0.5 already. The output color
// is premultiplied, so that a box with a fill and a border blends in one
// step. The blend is ONE and ONE_MINUS_SRC_ALPHA on the UNORM target. The
// result equals "source over" of the CPU renderer.
#version 450
#extension GL_EXT_samplerless_texture_functions : require

layout(location = 0) flat in vec4 f_rect;
layout(location = 2) flat in vec4 f_radii;
layout(location = 3) flat in vec4 f_border;
layout(location = 4) flat in vec4 f_fill;
layout(location = 5) flat in vec4 f_fill2;
layout(location = 6) flat in vec4 f_border_color;
layout(location = 7) flat in vec4 f_uv;
layout(location = 8) flat in vec4 f_params;
layout(location = 9) flat in uint f_kind;
layout(location = 10) flat in uint f_shape;
layout(location = 11) flat in vec4 f_inv;
layout(location = 12) flat in vec4 f_inv_e;
layout(location = 13) flat in vec4 f_node_clip;

layout(set = 0, binding = 0) uniform texture2D atlas;
layout(set = 0, binding = 1) uniform texture2D images;

layout(location = 0) out vec4 out_color;

// The size of the scene and the quarter turns of the framebuffer
// (src/render/vulkan.zig): a swapchain of Android has the transform of
// the display, and the vertex shader turns the quads clockwise.
layout(push_constant) uniform Push {
    vec2 target;
    uint rot;
} pc;

// The point of the scene of this fragment: gl_FragCoord with the turn
// taken back. The sides of the scene are whole pixels, so the centers
// keep their 0.5.
vec2 targetPoint() {
    vec2 f = gl_FragCoord.xy;
    if (pc.rot == 1u) return vec2(f.y, pc.target.y - f.x);
    if (pc.rot == 2u) return pc.target - f;
    if (pc.rot == 3u) return vec2(pc.target.x - f.y, f.x);
    return f;
}

// The point of the quad of this fragment: the point of the scene, or for
// a quad of a node with a map, that point taken back through the inverse
// map. A pixel outside the clip of the node gets nothing.
vec2 scenePoint() {
    vec2 f = targetPoint();
    if (f_inv_e.z < 0.5) return f;
    if (f.x < f_node_clip.x || f.y < f_node_clip.y || f.x >= f_node_clip.x + f_node_clip.z || f.y >= f_node_clip.y + f_node_clip.w) discard;
    return vec2(f_inv.x * f.x + f_inv.z * f.y, f_inv.y * f.x + f_inv.w * f.y) + f_inv_e.xy;
}

float clamp01(float x) {
    return clamp(x, 0.0, 1.0);
}

// roundedDistance: negative inside. The radii are top-left, top-right,
// bottom-right, and bottom-left.
float cornerLen(float mx, float my, uint shape) {
    // A smooth corner (corner-shape: smooth) is a superellipse of
    // degree 4 in place of the circle.
    if ((shape & 0xffffu) == 1u) { float a = mx * mx; float b = my * my; return sqrt(sqrt(a * a + b * b)); }
    return sqrt(mx * mx + my * my);
}

float roundedDistance(vec2 p, vec4 rect, vec4 radii, uint shape) {
    float hw = rect.z * 0.5;
    float hh = rect.w * 0.5;
    float cx = rect.x + hw;
    float cy = rect.y + hh;
    float dx = p.x - cx;
    float dy = p.y - cy;
    float limit = min(hw, hh);
    int idx = (dy < 0.0) ? ((dx < 0.0) ? 0 : 1) : ((dx < 0.0) ? 3 : 2);
    float r = min(radii[idx], limit);
    float qx = abs(dx) - hw + r;
    float qy = abs(dy) - hh + r;
    float mx = max(qx, 0.0);
    float my = max(qy, 0.0);
    // A stepped corner (corner-shape: step): cells of s device pixels, in or out by the circle at the center of the cell.
    if ((shape & 0xffu) == 2u && mx > 0.0 && my > 0.0) { float s = float((shape >> 8u) & 0xffu); float sx = (floor(mx / s) + 0.5) * s; float sy = (floor(my / s) + 0.5) * s; return (sx * sx + sy * sy <= r * r) ? -1.0 : 1.0; }
    return min(max(qx, qy), 0.0) + cornerLen(mx, my, shape) - r;
}

// boxCoverage: x is the fill coverage, y is the border coverage.
vec2 boxCoverage(vec2 p) {
    float outer = clamp01(0.5 - roundedDistance(p, f_rect, f_radii, f_shape));
    float bt = f_border[0];
    float br = f_border[1];
    float bb = f_border[2];
    float bl = f_border[3];
    if (bt == 0.0 && br == 0.0 && bb == 0.0 && bl == 0.0) return vec2(outer, 0.0);
    vec4 inner_rect = vec4(f_rect.x + bl, f_rect.y + bt, f_rect.z - bl - br, f_rect.w - bt - bb);
    if (inner_rect.z <= 0.0 || inner_rect.w <= 0.0) return vec2(0.0, outer);
    vec4 inner_radii = vec4(
        max(f_radii[0] - max(bt, bl), 0.0),
        max(f_radii[1] - max(bt, br), 0.0),
        max(f_radii[2] - max(bb, br), 0.0),
        max(f_radii[3] - max(bb, bl), 0.0));
    float inner = clamp01(0.5 - roundedDistance(p, inner_rect, inner_radii, f_shape));
    return vec2(inner, max(outer - inner, 0.0));
}

// shadowCoverage: a smooth step over the blur width.
// An inset shadow (f_params.x = 1): the padding box less the blurred hole
// (f_uv, f_fill2).
float shadowCoverage(vec2 p) {
    float blur = max(f_params.z, 1.0);
    if (f_params.x > 1.5) {
        // A band of a flare (corner-flare): from f_uv.z to f_uv.w away
        // from the center f_uv.xy; f_uv.w < 0 has no outer end.
        float d = length(p - f_uv.xy);
        float in1 = f_uv.w < 0.0 ? 1.0 : clamp01(f_uv.w - d + 0.5);
        return clamp01(d - f_uv.z + 0.5) * in1;
    }
    if (f_params.x > 0.5) {
        float mask = clamp01(0.5 - roundedDistance(p, f_rect, f_radii, f_shape));
        float u = clamp01(0.5 - roundedDistance(p, f_uv, f_fill2, f_shape) / blur);
        return mask * (1.0 - u * u * (3.0 - 2.0 * u));
    }
    float d = roundedDistance(p, f_rect, f_radii, f_shape);
    float t = clamp01(0.5 - d / blur);
    return t * t * (3.0 - 2.0 * t);
}

// gradientT: the position along the gradient line, 0 to 1.
float gradientT(vec2 p) {
    float dx = f_params.x;
    float dy = f_params.y;
    float len = abs(f_rect.z * dx) + abs(f_rect.w * dy);
    if (len <= 0.0) return 0.0;
    float cx = f_rect.x + f_rect.z * 0.5;
    float cy = f_rect.y + f_rect.w * 0.5;
    return clamp01(((p.x - cx) * dx + (p.y - cy) * dy) / len + 0.5);
}

// boxColor: the fill color of a box at p. A box with a window of the
// gradient line (f_uv: start, end, 1 for the last part, 1) has no fill
// outside the window.
vec4 boxColor(vec2 p) {
    float t = gradientT(p);
    if (!(f_uv.w > 0.0)) return mix(f_fill, f_fill2, t);
    if (t < f_uv.x || t > f_uv.y || (t == f_uv.y && !(f_uv.z > 0.0))) return vec4(0.0);
    return mix(f_fill, f_fill2, f_uv.y > f_uv.x ? (t - f_uv.x) / (f_uv.y - f_uv.x) : 0.0);
}

// The t of a ramp quad (kind 6) at p: `rampT` of src/render/raster/raster.zig.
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
    vec2 p = scenePoint();
    float opacity = f_params.w;
    if (f_kind == 0u) {
        vec2 c = boxCoverage(p);
        vec4 col = (f_fill == f_fill2 && !(f_uv.w > 0.0)) ? f_fill : boxColor(p);
        float fa = col.a * c.x * opacity;
        float ba = f_border_color.a * c.y * opacity;
        vec3 rgb = f_border_color.rgb * ba + col.rgb * fa * (1.0 - ba);
        float a = 1.0 - (1.0 - fa) * (1.0 - ba);
        out_color = vec4(rgb, a);
    } else if (f_kind == 1u) {
        float cov = shadowCoverage(p);
        float a = f_fill.a * cov * opacity;
        out_color = vec4(f_fill.rgb * a, a);
    } else if (f_kind == 2u) {
        ivec2 t = ivec2(f_uv.xy) + ivec2(floor(p)) - ivec2(f_rect.xy);
        float cov = texelFetch(atlas, t, 0).r;
        float a = f_fill.a * cov * opacity;
        out_color = vec4(f_fill.rgb * a, a);
    } else if (f_kind == 3u) {
        // The bilinear filter of the CPU renderer, on four texels of the image page;
        // with f_params.x 1, the one texel under the pixel (nearest).
        vec4 c;
        if (f_params.x > 0.5) {
            c = texelFetch(images, ivec2(clamp(floor(f_uv.xy + (p - f_rect.xy) * (f_uv.zw / f_rect.zw)), vec2(0.0), vec2(textureSize(images, 0)) - 1.0)), 0);
        } else {
            vec2 u = clamp(f_uv.xy + (p - f_rect.xy) * (f_uv.zw / f_rect.zw) - 0.5, vec2(0.0), vec2(textureSize(images, 0)) - 2.0);
            vec2 f = u - floor(u);
            ivec2 i = ivec2(floor(u));
            c = mix(mix(texelFetch(images, i, 0), texelFetch(images, i + ivec2(1, 0), 0), f.x),
                    mix(texelFetch(images, i + ivec2(0, 1), 0), texelFetch(images, i + ivec2(1, 1), 0), f.x), f.y);
        }
        float a = c.a * opacity;
        out_color = vec4(c.rgb * a, a);
    } else if (f_kind == 7u) {
        // An external image, bound in place of the image page: the bilinear
        // filter of kind 3, with the reads clamped to its last texel, as it
        // has no border (text/external.zig).
        vec2 last = vec2(textureSize(images, 0) - 1);
        vec2 u = clamp(f_uv.xy + (p - f_rect.xy) * (f_uv.zw / f_rect.zw) - 0.5, vec2(0.0), last);
        vec2 f = u - floor(u);
        ivec2 i = ivec2(floor(u));
        ivec2 j = min(i + 1, ivec2(last));
        vec4 c = mix(mix(texelFetch(images, i, 0), texelFetch(images, ivec2(j.x, i.y), 0), f.x),
                     mix(texelFetch(images, ivec2(i.x, j.y), 0), texelFetch(images, j, 0), f.x), f.y);
        float a = c.a * opacity;
        out_color = vec4(c.rgb * a, a);
    } else if (f_kind == 6u) {
        // A ramp: the shape of a box with no border, the colors of a row of the image page.
        float cov = boxCoverage(p).x;
        vec4 col = rampColor(rampT(p));
        float a = col.a * cov * opacity;
        out_color = vec4(col.rgb * a, a);
    } else {
        discard;
    }
}
