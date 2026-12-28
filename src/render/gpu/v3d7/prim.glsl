// The primitives of the raster spec for the V3D 7.1 of a Raspberry Pi 5.
// They follow `refRun` of raster/prim.zig, byte for byte. `u` holds the
// words of `prim.uniforms`, and `m` is all memory: its address is 0, so an
// index is an address of the chip divided by 4.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
precision highp float;
precision highp int;
layout(location = 0) inout uvec4 d;
layout(std430, binding = 0) readonly buffer M { uint m[]; };
uniform uint u[26];

uint byteAt(uint a) { return (m[a >> 2u] >> ((a & 3u) * 8u)) & 255u; }
uvec4 bytes(uint w) { return uvec4(w & 255u, (w >> 8u) & 255u, (w >> 16u) & 255u, w >> 24u); }
uint div255(uint x) { x += 128u; return (x + (x >> 8u)) >> 8u; }
uvec4 div255(uvec4 x) { x += 128u; return (x + (x >> 8u)) >> 8u; }
uint mul8(uint a, uint b) { return div255(a * b); }
uvec2 pos() { return uvec2(gl_FragCoord.xy); }
// The color C with the weight W over the pixel. AF is 1 for a target with alpha.
void blend(uvec3 c, uint w, uint af) {
    uvec4 r = div255(uvec4(c, 255u) * w + d * (255u - w));
    d = uvec4(r.rgb, af != 0u ? r.a : 255u);
}

#if defined(FILL)
void main() { blend(uvec3(u[0], u[1], u[2]), u[3], u[8]); }
#elif defined(MASK)
void main() {
    uvec2 q = pos() - uvec2(u[12], u[13]);
    blend(uvec3(u[0], u[1], u[2]), mul8(byteAt(u[9] + q.x * u[10] + q.y * u[11]), u[3]), u[8]);
}
#elif defined(LCD)
void main() {
    uvec2 q = pos() - uvec2(u[12], u[13]);
    uint at = u[9] + q.x * u[10] + q.y * u[11];
    uvec3 k = uvec3(byteAt(at), byteAt(at + 1u), byteAt(at + 2u));
    if (u[8] != 0u) k = uvec3(div255((k.x + k.y + k.z) * 85u));
    uvec4 w = div255(uvec4(k, k.x) * u[3]);
    uvec4 r = div255(uvec4(u[0], u[1], u[2], 255u) * w + d * (255u - w));
    d = uvec4(r.rgb, u[8] != 0u ? r.a : 255u);
}
#elif defined(ERASE)
void main() {
    uvec2 q = pos() - uvec2(u[4], u[5]);
    d = div255(d * (255u - mul8(byteAt(u[1] + q.x * u[2] + q.y * u[3]), u[0])));
}
#elif defined(TEX) || defined(TEXMASK) || defined(BILIN)
int stepTimes(uint mag, uint neg, uint n) { int p = int(mag * n); return neg != 0u ? -p : p; }
void main() {
    uvec2 q = pos() - uvec2(u[6], u[7]);
    int x = int(u[12]) + stepTimes(u[14], u[15], q.x) + stepTimes(u[16], u[17], q.y);
    int y = int(u[13]) + stepTimes(u[18], u[19], q.x) + stepTimes(u[20], u[21], q.y);
#if defined(BILIN)
    int cu = clamp(x, 0, max(int(u[9] + u[22]) - 2, 0) << 16);
    int cv = clamp(y, 0, max(int(u[10] + u[22]) - 2, 0) << 16);
    uint x0 = uint(cu >> 16), y0 = uint(cv >> 16);
    uint fx = uint(cu >> 8) & 255u, fy = uint(cv >> 8) & 255u;
    uint x1 = min(x0 + 1u, u[9] - 1u) * 4u, y1 = min(y0 + 1u, u[10] - 1u) * u[11];
    uint r0 = u[8] + y0 * u[11], r1 = u[8] + y1;
    uvec4 a = bytes(m[(r0 + x0 * 4u) >> 2u]), b = bytes(m[(r0 + x1) >> 2u]);
    uvec4 e = bytes(m[(r1 + x0 * 4u) >> 2u]), f = bytes(m[(r1 + x1) >> 2u]);
    uvec4 c = ((a * (256u - fx) + b * fx) * (256u - fy) + (e * (256u - fx) + f * fx) * fy + 32768u) >> 16u;
#else
    uint tu = uint(clamp(x >> 16, 0, int(u[9]) - 1)), tv = uint(clamp(y >> 16, 0, int(u[10]) - 1));
    uvec4 c = bytes(m[(u[8] + tv * u[11] + tu * 4u) >> 2u]);
#endif
#if defined(TEXMASK)
    c.a = mul8(c.a, byteAt(u[23] + q.x * u[24] + q.y * u[25]));
#endif
    blend(c.rgb, mul8(c.a, u[0]), u[5]);
}
#elif defined(COPY)
void main() {
    uvec2 q = pos();
    d = uvec4(bytes(m[(u[0] + q.y * u[1] + q.x * 4u) >> 2u]).rgb, 255u);
}
#elif defined(RBOX)
int root(int n) {
    int r = min(int(sqrt(float(n))) + 1, 46340);
    if (r * r > n) r--;
    if (r * r > n) r--;
    return r;
}
uint cover(ivec2 p, ivec2 a, ivec2 b, int r) {
    ivec2 e = max(a + r - p, p - b + r);
    ivec2 o = min(max(e, 0), r + 256);
    int sd = (min(e.x, e.y) > 0 ? root(o.x * o.x + o.y * o.y) : max(e.x, e.y)) - r;
    return (uint(clamp(128 - sd, 0, 256)) * 255u + 128u) >> 8u;
}
void main() {
    ivec2 p = ivec2(pos() << 8u) + 128;
    ivec2 a = ivec2(int(u[13]), int(u[14])), b = ivec2(int(u[15]), int(u[16]));
    int w = int(u[18]);
    uint co = cover(p, a, b, int(u[17]));
    uint ci = cover(p, a + w, b - w, int(u[19]));
    blend(uvec3(u[0], u[1], u[2]), mul8(ci, u[3]), u[12]);
    blend(uvec3(u[4], u[5], u[6]), mul8(co - min(co, ci), u[7]), u[12]);
}
#endif
