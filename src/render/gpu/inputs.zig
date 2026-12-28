//! The memory that a primitive reads, for a GPU that does not see the cache of
//! the ARM.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const prim = @import("raster").prim;

/// The bytes that the primitive P reads from its mask and its texture go to
/// memory, where the chip reads them. CLEAN(ADDRESS, LENGTH) does it.
pub fn clean(p: *const prim.Prim, comptime cleanRange: fn (addr: usize, len: usize) void) void {
    const w: usize = p.x1 -| p.x0;
    const h: usize = p.y1 -| p.y0;
    if (w == 0 or h == 0) return;
    switch (p.kind) {
        .fill, .rbox => {},
        .mask, .lcd, .erase => {
            // Row by row: a mask with sy 0 is one row.
            const row = (w - 1) * p.m_sx + 3;
            var y: usize = 0;
            while (y < h) : (y += 1) {
                cleanRange(@as(usize, @intCast(p.m_addr)) + y * p.m_sy, row + 1);
                if (p.m_sy == 0) break;
            }
        },
        .tex, .texmask, .bilin => {
            // Only the texels that it reads: the texture of a picture is
            // the image page of the atlas, with 4 MB.
            const t = p.texels();
            for (t.y0..t.y1 + 1) |y| cleanRange(@as(usize, @intCast(p.t_addr)) + y * p.t_stride + t.x0 * 4, (t.x1 - t.x0 + 1) * 4);
            if (p.kind == .texmask) {
                var y: usize = 0;
                while (y < h) : (y += 1) {
                    cleanRange(@as(usize, @intCast(p.m_addr)) + y * p.m_sy, (w - 1) * p.m_sx + 4);
                    if (p.m_sy == 0) break;
                }
            }
        },
    }
}
