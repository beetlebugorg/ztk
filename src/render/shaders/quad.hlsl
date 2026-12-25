// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
// The quad shaders of the Direct3D 12 renderer, a port of quad.vert and
// quad.frag. The quads are a structured buffer, and SV_InstanceID picks
// one. The vertex shader makes the four corners of a triangle strip from
// SV_VertexID, with the padding and the clip of quad.vert. The pixel
// shader reads the quad again by its index and has the formulas of
// src/render/renderer.zig. The atlas page is a byte buffer of
// page_size x page_size bytes, read 4 bytes at a time. The output color
// is premultiplied, for the blend ONE and INV_SRC_ALPHA on a UNORM
// target, as in quad.frag. Clip space has y up, so the vertex shader
// flips y. SV_Position in the pixel shader has y down and the 0.5 of the
// pixel center.

struct Quad {
    float4 rect;
    float4 clip;
    float4 radii;
    float4 border;
    float4 fill;
    float4 fill2;
    float4 border_color;
    float4 uv;
    float4 params;
    uint kind;
    uint shape;
    uint2 pad;
};

cbuffer Push : register(b0) {
    float2 target;
    // The index of the first quad of the draw: SV_InstanceID starts at 0
    // in each draw, with no StartInstanceLocation.
    uint base;
    // The size in texels of the external image of a draw of one quad of
    // kind 7, whose texels are at t2 in place of the image page.
    uint ext_w;
    uint ext_h;
    // The rows of the image page, which grows with its images.
    uint image_rows;
};

StructuredBuffer<Quad> quads : register(t0);
ByteAddressBuffer atlas : register(t1);
// The RGBA image page of the atlas: 4 bytes for each texel, R first.
ByteAddressBuffer images : register(t2);

static const uint page_size = 1024;

struct VOut {
    float4 pos : SV_Position;
    nointerpolation uint index : INDEX;
};

VOut vs_main(uint vid : SV_VertexID, uint iid : SV_InstanceID) {
    Quad q = quads[base + iid];
    float pad = 0.0;
    if (q.kind == 0u || q.kind == 6u) pad = 1.0;
    if (q.kind == 1u) pad = max(q.params.z, 1.0) + 1.0;
    float2 lo = q.rect.xy - pad;
    float2 hi = q.rect.xy + q.rect.zw + pad;
    lo = max(lo, q.clip.xy);
    hi = min(hi, q.clip.xy + q.clip.zw);
    hi = max(hi, lo);
    float2 corner = float2(float(vid & 1u), float(vid >> 1));
    float2 p = lerp(lo, hi, corner);
    float2 ndc = p / target * 2.0 - 1.0;
    VOut o;
    o.pos = float4(ndc.x, -ndc.y, 0.0, 1.0);
    o.index = base + iid;
    return o;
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

float roundedDistance(float2 p, float4 rect, float4 radii, uint shape) {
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
float2 boxCoverage(Quad q, float2 p) {
    float outer = clamp01(0.5 - roundedDistance(p, q.rect, q.radii, q.shape));
    float bt = q.border[0];
    float br = q.border[1];
    float bb = q.border[2];
    float bl = q.border[3];
    if (bt == 0.0 && br == 0.0 && bb == 0.0 && bl == 0.0) return float2(outer, 0.0);
    float4 inner_rect = float4(q.rect.x + bl, q.rect.y + bt, q.rect.z - bl - br, q.rect.w - bt - bb);
    if (inner_rect.z <= 0.0 || inner_rect.w <= 0.0) return float2(0.0, outer);
    float4 inner_radii = float4(
        max(q.radii[0] - max(bt, bl), 0.0),
        max(q.radii[1] - max(bt, br), 0.0),
        max(q.radii[2] - max(bb, br), 0.0),
        max(q.radii[3] - max(bb, bl), 0.0));
    float inner = clamp01(0.5 - roundedDistance(p, inner_rect, inner_radii, q.shape));
    return float2(inner, max(outer - inner, 0.0));
}

// shadowCoverage: a smooth step over the blur width.
float shadowCoverage(Quad q, float2 p) {
    float blur = max(q.params.z, 1.0);
    if (q.params.x > 1.5) {
        // A band of a flare (corner-flare): from q.uv.z to q.uv.w away
        // from the center q.uv.xy; q.uv.w < 0 has no outer end.
        float d = length(p - q.uv.xy);
        float in1 = q.uv.w < 0.0 ? 1.0 : clamp01(q.uv.w - d + 0.5);
        return clamp01(d - q.uv.z + 0.5) * in1;
    }
    if (q.params.x > 0.5) {
        float mask = clamp01(0.5 - roundedDistance(p, q.rect, q.radii, q.shape));
        float u = clamp01(0.5 - roundedDistance(p, q.uv, q.fill2, q.shape) / blur);
        return mask * (1.0 - u * u * (3.0 - 2.0 * u));
    }
    float d = roundedDistance(p, q.rect, q.radii, q.shape);
    float t = clamp01(0.5 - d / blur);
    return t * t * (3.0 - 2.0 * t);
}

// gradientT: the position along the gradient line, 0 to 1.
float gradientT(Quad q, float2 p) {
    float dx = q.params.x;
    float dy = q.params.y;
    float len = abs(q.rect.z * dx) + abs(q.rect.w * dy);
    if (len <= 0.0) return 0.0;
    float cx = q.rect.x + q.rect.z * 0.5;
    float cy = q.rect.y + q.rect.w * 0.5;
    return clamp01(((p.x - cx) * dx + (p.y - cy) * dy) / len + 0.5);
}

// The coverage byte of the atlas at a texel, 0 to 1.
float atlasAt(int2 t) {
    uint at = uint(t.y) * page_size + uint(t.x);
    uint word = atlas.Load(at & ~3u);
    return float((word >> ((at & 3u) * 8u)) & 0xffu) / 255.0;
}

// The texel of the image page at `t`, straight RGBA from 0 to 1.
float4 imageAt(int2 t) {
    uint word = images.Load((uint(t.y) * page_size + uint(t.x)) * 4u);
    return float4(float(word & 0xffu), float((word >> 8u) & 0xffu), float((word >> 16u) & 0xffu), float(word >> 24u)) / 255.0;
}

// The texel of the external image at `t` (kind 7): rows of `ext_w`
// texels in the buffer of the image page.
float4 extAt(int2 t) {
    uint word = images.Load((uint(t.y) * ext_w + uint(t.x)) * 4u);
    return float4(float(word & 0xffu), float((word >> 8u) & 0xffu), float((word >> 16u) & 0xffu), float(word >> 24u)) / 255.0;
}

// boxColor: the fill color of a box at p. A box with a window of the
// gradient line (uv: start, end, 1 for the last part, 1) has no fill
// outside the window.
float4 boxColor(Quad q, float2 p) {
    float t = gradientT(q, p);
    if (!(q.uv.w > 0.0)) return lerp(q.fill, q.fill2, t);
    if (t < q.uv.x || t > q.uv.y || (t == q.uv.y && !(q.uv.z > 0.0))) return float4(0.0, 0.0, 0.0, 0.0);
    return lerp(q.fill, q.fill2, q.uv.y > q.uv.x ? (t - q.uv.x) / (q.uv.y - q.uv.x) : 0.0);
}

// rampT and rampColor: the t and the color of a ramp quad (kind 6), as in
// src/render/raster/raster.zig.
float modf2(float x, float y) {
    return x - y * floor(x / y);
}

float rampT(Quad q, float2 p) {
    float x = q.fill.x * p.x + q.fill.z * p.y + q.fill2.x;
    float y = q.fill.y * p.x + q.fill.w * p.y + q.fill2.y;
    float4 g = q.border_color;
    float raw;
    uint shape = uint(max(q.fill2.z, 0.0));
    if (shape == 0u) {
        float dx = g.z - g.x;
        float dy = g.w - g.y;
        float l2 = dx * dx + dy * dy;
        raw = l2 == 0.0 ? 0.0 : ((x - g.x) * dx + (y - g.y) * dy) / l2;
    } else if (shape == 1u) {
        if (!(g.z > 0.0)) {
            raw = 1.0;
        } else if (!(q.params.z > 0.0)) {
            raw = sqrt((x - g.x) * (x - g.x) + (y - g.y) * (y - g.y)) / g.z;
        } else {
            float qx = x - q.params.x;
            float qy = y - q.params.y;
            float fx = q.params.x - g.x;
            float fy = q.params.y - g.y;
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
        float ang = atan2(y - g.y, x - g.x) * (180.0 / 3.14159265358979) - g.z;
        raw = modf2(ang, 360.0) / 360.0;
    }
    if (isnan(raw) || isinf(raw)) return 0.0;
    uint spread = uint(max(q.fill2.w, 0.0));
    if (spread == 0u) return clamp01(raw);
    if (spread == 1u) return raw - floor(raw);
    float m = modf2(raw, 2.0);
    return m > 1.0 ? 2.0 - m : m;
}

float4 rampColor(Quad q, float t) {
    float w = max(q.uv.z, 1.0);
    float pos = t * (w - 1.0);
    float i0 = floor(pos);
    float f = pos - i0;
    float i1 = min(i0 + 1.0, w - 1.0);
    float4 a = imageAt(int2(int(q.uv.x + i0), int(q.uv.y)));
    float4 b = imageAt(int2(int(q.uv.x + i1), int(q.uv.y)));
    return a + (b - a) * f;
}

float4 ps_main(VOut i) : SV_Target {
    Quad q = quads[i.index];
    float2 p = i.pos.xy;
    if (p.x < q.clip.x || p.y < q.clip.y || p.x >= q.clip.x + q.clip.z || p.y >= q.clip.y + q.clip.w) discard;
    float opacity = q.params.w;
    float4 o = float4(0.0, 0.0, 0.0, 0.0);
    if (q.kind == 0u) {
        float2 c = boxCoverage(q, p);
        float4 col = (all(q.fill == q.fill2) && !(q.uv.w > 0.0)) ? q.fill : boxColor(q, p);
        float fa = col.a * c.x * opacity;
        float ba = q.border_color.a * c.y * opacity;
        float3 rgb = q.border_color.rgb * ba + col.rgb * fa * (1.0 - ba);
        float a = 1.0 - (1.0 - fa) * (1.0 - ba);
        o = float4(rgb, a);
    } else if (q.kind == 1u) {
        float cov = shadowCoverage(q, p);
        float a = q.fill.a * cov * opacity;
        o = float4(q.fill.rgb * a, a);
    } else if (q.kind == 2u) {
        int2 t = int2(q.uv.xy) + int2(floor(p)) - int2(q.rect.xy);
        float cov = atlasAt(t);
        float a = q.fill.a * cov * opacity;
        o = float4(q.fill.rgb * a, a);
    } else if (q.kind == 4u) {
        // A hole (`backdrop` of a sheet): the pipeline of holes erases by
        // the alpha, so the backdrop of the system shows.
        o = float4(0.0, 0.0, 0.0, boxCoverage(q, p).x);
    } else if (q.kind == 3u) {
        float4 c;
        if (q.params.x > 0.5) {
            // Nearest (params.x 1): the one texel under the center of the
            // pixel, inside the image.
            float2 u = q.uv.xy + (p - q.rect.xy) * (q.uv.zw / q.rect.zw);
            int2 t = clamp(int2(floor(u)), int2(q.uv.xy), int2(q.uv.xy + q.uv.zw) - 1);
            c = imageAt(t);
        } else {
            // The bilinear filter of the CPU renderer, on four texels of the image page.
            float2 u = clamp(q.uv.xy + (p - q.rect.xy) * (q.uv.zw / q.rect.zw) - 0.5, 0.0, float2(float(page_size), float(image_rows)) - 2.0);
            float2 f = u - floor(u);
            int2 t = int2(floor(u));
            c = lerp(lerp(imageAt(t), imageAt(t + int2(1, 0)), f.x),
                     lerp(imageAt(t + int2(0, 1)), imageAt(t + int2(1, 1)), f.x), f.y);
        }
        float a = c.a * opacity;
        o = float4(c.rgb * a, a);
    } else if (q.kind == 7u) {
        // An external image (text/external.zig): the bilinear filter of
        // kind 3. The image has no border, so its reads clamp to its last
        // texel.
        float2 last = float2(float(ext_w), float(ext_h)) - 1.0;
        float2 u = clamp(q.uv.xy + (p - q.rect.xy) * (q.uv.zw / q.rect.zw) - 0.5, 0.0, last);
        float2 f = u - floor(u);
        int2 t0 = int2(floor(u));
        int2 t1 = min(t0 + 1, int2(last));
        float4 c = lerp(lerp(extAt(t0), extAt(int2(t1.x, t0.y)), f.x),
                        lerp(extAt(int2(t0.x, t1.y)), extAt(t1), f.x), f.y);
        float a = c.a * opacity;
        o = float4(c.rgb * a, a);
    } else if (q.kind == 6u) {
        // A ramp: the shape of a box with no border, the colors of a row of the image page.
        float4 col = rampColor(q, rampT(q, p));
        float a = col.a * boxCoverage(q, p).x * opacity;
        o = float4(col.rgb * a, a);
    } else {
        discard;
    }
    return o;
}

// The cheap pipelines (`Batch.pipelineOf`): each pixel of a quad of these
// has full coverage, so the vertex shader covers the rectangle cut to the
// clip, with no padding, and the pixel shaders are those of ps_main for a
// coverage of 1, written the same way.
VOut vs_fast(uint vid : SV_VertexID, uint iid : SV_InstanceID) {
    Quad q = quads[base + iid];
    float2 lo = max(q.rect.xy, q.clip.xy);
    float2 hi = min(q.rect.xy + q.rect.zw, q.clip.xy + q.clip.zw);
    hi = max(hi, lo);
    float2 corner = float2(float(vid & 1u), float(vid >> 1));
    float2 p = lerp(lo, hi, corner);
    float2 ndc = p / target * 2.0 - 1.0;
    VOut o;
    o.pos = float4(ndc.x, -ndc.y, 0.0, 1.0);
    o.index = base + iid;
    return o;
}

float4 ps_solid(VOut i) : SV_Target {
    Quad q = quads[i.index];
    float fa = q.fill.a * 1.0 * q.params.w;
    return float4(q.fill.rgb * fa * (1.0 - 0.0), 1.0 - (1.0 - fa) * (1.0 - 0.0));
}

float4 ps_grad(VOut i) : SV_Target {
    Quad q = quads[i.index];
    float4 col = (all(q.fill == q.fill2) && !(q.uv.w > 0.0)) ? q.fill : boxColor(q, i.pos.xy);
    float fa = col.a * 1.0 * q.params.w;
    return float4(col.rgb * fa * (1.0 - 0.0), 1.0 - (1.0 - fa) * (1.0 - 0.0));
}

float4 ps_ramp(VOut i) : SV_Target {
    Quad q = quads[i.index];
    float4 col = rampColor(q, rampT(q, i.pos.xy));
    float a = col.a * 1.0 * q.params.w;
    return float4(col.rgb * a, a);
}
